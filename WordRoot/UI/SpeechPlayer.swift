import AVFoundation
import CryptoKit
import Observation

/// How fast English recordings play. The library itself runs at about 190 words a minute.
enum SpeechPace: Int, CaseIterable, Identifiable {
    case slowest = 70, slower = 80, slow = 90, recorded = 100

    static let storageKey = "wordroot.speechPace"
    static let standard = SpeechPace.slower

    var id: Int { rawValue }
    var rate: Float { Float(rawValue) / 100 }
    var label: String {
        switch self {
        case .slowest: "很慢"
        case .slower: "较慢"
        case .slow: "稍慢"
        case .recorded: "原速"
        }
    }
}

/// The English voices the lesson library is recorded in. Heart is the one every lesson was first made with.
enum EnglishVoice: String, CaseIterable, Identifiable {
    case heart = "af_heart", bella = "af_bella", michael = "am_michael"

    static let storageKey = "wordroot.lessonVoice"
    static let standard = EnglishVoice.heart
    /// Every voice in the library has this sentence. The settings page plays it.
    static let sample = "Hello. It’s nice to meet you. How are you today?"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .heart: "Heart · 美式女声"
        case .bella: "Bella · 美式女声"
        case .michael: "Michael · 美式男声"
        }
    }
}

@MainActor
@Observable
final class SpeechPlayer: NSObject, AVAudioPlayerDelegate {
    @ObservationIgnored private let recordings = LessonAudio()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var remaining: ArraySlice<(player: AVAudioPlayer, pauseBefore: TimeInterval, rate: Float)> = []
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var usesPlaybackSession = false
    private(set) var activeID: String?
    private(set) var speakingID: String?
    private(set) var highlightedPart: Int?
    @ObservationIgnored private var partTiming: Task<Void, Never>?
    private(set) var segmentIndex: Int?
    private(set) var lastCompletedID: String?
    @ObservationIgnored private var recordedIndex = 0
    // Isolated UI tests advance the real player without making sound in the room.
    private static let runVolume: Float = {
        #if DEBUG
        if let run = ProcessInfo.processInfo.environment["WORDROOT_UI_TEST_RUN"],
           UUID(uuidString: run) != nil { return ProcessInfo.processInfo.environment["WORDROOT_TEST_AUDIBLE"] == "1" ? 1 : 0 }
        #endif
        return 1
    }()

    #if DEBUG
    // A UI test cannot plug headphones in or pull them out. "unplug:5" asks for the system's notice
    // of a lost output five seconds into a recording, "plug:5" for its notice of a new one.
    private static let testRouteChange: (reason: AVAudioSession.RouteChangeReason, delay: Double)? = {
        let environment = ProcessInfo.processInfo.environment
        guard let run = environment["WORDROOT_UI_TEST_RUN"], UUID(uuidString: run) != nil,
              let parts = environment["WORDROOT_TEST_ROUTE"]?.split(separator: ":"), parts.count == 2,
              let delay = Double(parts[1]) else { return nil }
        switch parts[0] {
        case "unplug": return (.oldDeviceUnavailable, delay)
        case "plug": return (.newDeviceAvailable, delay)
        default: return nil
        }
    }()
    @ObservationIgnored private var testRouteNotice: Task<Void, Never>?
    #endif

    static let auditionID = "settings.voice.audition"

    /// Listening practice picks its own speed. nil follows the learner's setting.
    @ObservationIgnored var rateOverride: Float?

    private var englishRate: Float {
        rateOverride ?? (SpeechPace(rawValue: defaults.integer(forKey: SpeechPace.storageKey)) ?? .standard).rate
    }

    /// The voices the bundled library holds, Heart first.
    var voices: [EnglishVoice] { recordings.voices }

    private var englishVoice: EnglishVoice {
        EnglishVoice(rawValue: defaults.string(forKey: EnglishVoice.storageKey) ?? "") ?? .standard
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        UserDefaults.standard.removeObject(forKey: "wordroot.englishVoice")
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged(_:)),
                                               name: AVAudioSession.routeChangeNotification, object: nil)
    }

    @discardableResult
    func toggle(id: String, text: String, pronunciation: String? = nil) -> Bool {
        if activeID == id { stop(id: id); return true }
        guard let clip = recordings.recording(text, pronunciation: pronunciation, voice: englishVoice) else { return false }
        LessonPlaybackTrace.note("route \(id) \(clip.source)")
        return startRecordings(id: id, data: [clip.bytes])
    }

    @discardableResult
    func togglePart(id: String, wordID: String, index: Int) -> Bool {
        if activeID == id { stop(id: id); return true }
        guard let clip = recordings.wordPart(wordID: wordID, index: index),
              startRecordings(id: id, data: [clip.whole, clip.excerpt], pauses: [0, 0.14])
        else { return false }
        partTiming?.cancel()
        partTiming = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.activeID == id, self.segmentIndex == 0, let player = self.player else { return }
                let ms = Int((player.currentTime * 1000).rounded())
                let inside = (clip.startMS..<clip.endMS).contains(ms)
                if inside, self.highlightedPart != index {
                    self.highlightedPart = index
                    LessonPlaybackTrace.note("context-window \(id) \(wordID) \(index) \(clip.startMS) \(clip.endMS) \(ms)")
                } else if !inside, self.highlightedPart != nil {
                    self.highlightedPart = nil
                }
                if ms >= clip.endMS { return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        return true
    }

    @discardableResult
    func toggle(id: String, dialogue: [String]) -> Bool {
        toggleGuide(id: id, lines: dialogue.enumerated().map { index, text in
            .english(text, pauseBefore: index == 0 ? 0 : 0.25)
        })
    }

    @discardableResult
    func toggleGuide(id: String, lines: [GuideSpeech]) -> Bool {
        if activeID == id { stop(id: id); return true }
        guard !lines.isEmpty else { return false }
        var clips: [Data] = []
        var mandarin: Set<Int> = []
        for (index, line) in lines.enumerated() {
            let clip: Data?
            switch line {
            case .mandarin(let text):
                clip = recordings.mandarin(text)
                mandarin.insert(index)
            case let .wordPart(wordID, position):
                clip = recordings.wordPart(wordID: wordID, index: position)?.excerpt
            case let .english(text, ipa, _):
                let english = recordings.recording(text, pronunciation: ipa, voice: englishVoice)
                clip = english?.bytes
                if let english { LessonPlaybackTrace.note("route \(id) \(index) \(english.source)") }
            }
            guard let clip else { return false }
            clips.append(clip)
        }
        return startRecordings(id: id, data: clips, pauses: lines.map(\.pauseBefore), recordedSpeed: mandarin)
    }

    func stop(id: String) {
        guard activeID == id else { return }
        player?.stop()
        remaining = []
        player = nil
        clearPlayback()
        releaseSession()
    }

    /// English clips follow the learner's pace. `recordedSpeed` lists the clips, such as Mandarin coaching, that do not.
    private func startRecordings(id: String, data: [Data], pauses: [TimeInterval] = [],
                                 recordedSpeed: Set<Int> = []) -> Bool {
        if let activeID { stop(id: activeID) }
        do {
            let players = try data.map { try AVAudioPlayer(data: $0) }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            try session.setActive(true)
            usesPlaybackSession = true
            let rate = englishRate
            remaining = players.enumerated().map { index, player in
                (player, pauses.isEmpty ? 0 : pauses[index], recordedSpeed.contains(index) ? 1 : rate)
            }[...]
            lastCompletedID = nil
            activeID = id
            recordedIndex = 0
            #if DEBUG
            if let change = Self.testRouteChange {
                testRouteNotice = Task {
                    try? await Task.sleep(for: .seconds(change.delay))
                    guard !Task.isCancelled else { return }
                    NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
                        AVAudioSessionRouteChangeReasonKey: change.reason.rawValue])
                }
            }
            #endif
            return playNext()
        } catch {
            releaseSession()
            return false
        }
    }

    private func playNext() -> Bool {
        guard let next = remaining.popFirst() else {
            player = nil
            clearPlayback()
            releaseSession()
            return true
        }
        player = next.player
        next.player.volume = Self.runVolume
        next.player.enableRate = next.rate != 1
        next.player.rate = next.rate
        if recordedIndex == 0, let id = activeID {
            LessonPlaybackTrace.note("output-gain \(id) \(next.player.volume)")
        }
        next.player.delegate = self
        let started = next.pauseBefore > 0
            ? next.player.play(atTime: next.player.deviceCurrentTime + next.pauseBefore)
            : next.player.play()
        guard started else {
            if let activeID { stop(id: activeID) }
            return false
        }
        #if DEBUG
        if LessonPlaybackTrace.isEnabled, let id = activeID, let bytes = next.player.data {
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            LessonPlaybackTrace.note("played \(id) \(recordedIndex) \(digest)")
        }
        #endif
        segmentIndex = recordedIndex
        if let id = activeID { LessonPlaybackTrace.note("start \(id) \(recordedIndex)") }
        recordedIndex += 1
        speakingID = activeID
        return true
    }

    private func releaseSession() {
        guard usesPlaybackSession else { return }
        usesPlaybackSession = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    @objc nonisolated private func interrupted(_ notification: Notification) {
        guard notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ==
                AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor [weak self] in
            if let self, let activeID { stop(id: activeID) }
        }
    }

    /// Headphones that are pulled out or switched off must not hand the lesson to the phone's loudspeaker.
    @objc nonisolated private func routeChanged(_ notification: Notification) {
        guard notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ==
                AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        Task { @MainActor [weak self] in
            guard let self, let activeID else { return }
            LessonPlaybackTrace.note("route-lost \(activeID)")
            stop(id: activeID)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ finished: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(finished)
        Task { @MainActor [weak self] in
            guard let self, let player, ObjectIdentifier(player) == identity, let activeID else { return }
            if flag {
                if self.remaining.isEmpty { self.lastCompletedID = activeID }
                if let segmentIndex { LessonPlaybackTrace.note("finish \(activeID) \(segmentIndex)") }
                _ = playNext()
            } else { stop(id: activeID) }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ failed: AVAudioPlayer, error: Error?) {
        let identity = ObjectIdentifier(failed)
        Task { @MainActor [weak self] in
            guard let self, let player, ObjectIdentifier(player) == identity, let activeID else { return }
            stop(id: activeID)
        }
    }

    private func clearPlayback() {
        #if DEBUG
        testRouteNotice?.cancel()
        testRouteNotice = nil
        #endif
        partTiming?.cancel()
        partTiming = nil
        highlightedPart = nil
        activeID = nil
        speakingID = nil
        segmentIndex = nil
    }
}
