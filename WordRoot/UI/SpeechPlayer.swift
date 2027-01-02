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

@MainActor
@Observable
final class SpeechPlayer: NSObject, AVAudioPlayerDelegate {
    /// What is played for one line: a recording, or a sentence the phone makes, with Heart's recording in reserve.
    private enum Clip {
        case recorded(Data)
        case made(SentenceSounds.Reading, reserve: Data?)
    }
    private struct Segment {
        enum Sound {
            case ready(AVAudioPlayer)
            case made(SentenceSounds.Reading, reserve: Data?)
        }
        let sound: Sound
        let pauseBefore: TimeInterval
        let rate: Float
    }

    /// While a sentence plays, this many after it are made. Making one takes about half as long as playing it.
    private static let sentencesAhead = 2

    @ObservationIgnored private let recordings = LessonAudio()
    @ObservationIgnored private let sentences = SentenceQueue()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var remaining: ArraySlice<Segment> = []
    @ObservationIgnored private var making: Task<Void, Never>?
    @ObservationIgnored private var makingAhead: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var usesPlaybackSession = false
    private(set) var activeID: String?
    private(set) var speakingID: String?
    /// The player that waits for a sentence this phone is making.
    private(set) var preparingID: String?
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

    /// The voices the bundled library offers, Heart first.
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
        guard let english = english(text, pronunciation) else { return false }
        LessonPlaybackTrace.note("route \(id) \(english.source)")
        return start(id: id, clips: [english.clip])
    }

    /// The chosen voice's recording. Without one, the phone makes a sentence in that voice, and Heart reads a word.
    private func english(_ text: String, _ pronunciation: String?) -> (clip: Clip, source: String)? {
        let voice = englishVoice
        if let own = recordings.recording(text, pronunciation: pronunciation, voice: voice) { return (.recorded(own), voice.rawValue) }
        guard voice != .standard else { return nil }
        let heart = recordings.recording(text, pronunciation: pronunciation)
        if pronunciation == nil, let reading = sentences.reading(of: text, in: voice) {
            return (.made(reading, reserve: heart), voice.rawValue + " made")
        }
        return heart.map { (.recorded($0), EnglishVoice.standard.rawValue) }
    }

    /// Makes the first of these sentences before they are played, so that the sound then starts at once.
    /// Does nothing for recordings. Ends early when the task is cancelled, as it is when its view goes away.
    func prepare(_ texts: [String]) async {
        let voice = englishVoice
        guard voice != .standard else { return }
        for text in texts.prefix(Self.sentencesAhead) where recordings.recording(text, voice: voice) == nil {
            guard !Task.isCancelled, let reading = sentences.reading(of: text, in: voice) else { continue }
            _ = await sentences.sound(of: reading, need: .likely)
        }
    }

    @discardableResult
    func togglePart(id: String, wordID: String, index: Int) -> Bool {
        if activeID == id { stop(id: id); return true }
        guard let clip = recordings.wordPart(wordID: wordID, index: index),
              start(id: id, clips: [.recorded(clip.whole), .recorded(clip.excerpt)], pauses: [0, 0.14])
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
        var clips: [Clip] = []
        var mandarin: Set<Int> = []
        for (index, line) in lines.enumerated() {
            let clip: Clip?
            switch line {
            case .mandarin(let text):
                clip = recordings.mandarin(text).map { .recorded($0) }
                mandarin.insert(index)
            case let .wordPart(wordID, position):
                clip = (recordings.wordPart(wordID: wordID, index: position)?.excerpt).map { .recorded($0) }
            case let .english(text, ipa, _):
                let english = english(text, ipa)
                clip = english?.clip
                if let english { LessonPlaybackTrace.note("route \(id) \(index) \(english.source)") }
            }
            guard let clip else { return false }
            clips.append(clip)
        }
        return start(id: id, clips: clips, pauses: lines.map(\.pauseBefore), recordedSpeed: mandarin)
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
    private func start(id: String, clips: [Clip], pauses: [TimeInterval] = [], recordedSpeed: Set<Int> = []) -> Bool {
        if let activeID { stop(id: activeID) }
        do {
            let sounds = try clips.map { clip -> Segment.Sound in
                switch clip {
                case .recorded(let data): .ready(try AVAudioPlayer(data: data))
                case let .made(reading, reserve): .made(reading, reserve: reserve)
                }
            }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            try session.setActive(true)
            usesPlaybackSession = true
            let rate = englishRate
            remaining = sounds.enumerated().map { index, sound in
                Segment(sound: sound, pauseBefore: pauses.isEmpty ? 0 : pauses[index], rate: recordedSpeed.contains(index) ? 1 : rate)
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
        switch next.sound {
        case .ready(let player): return play(player, in: next)
        case let .made(reading, reserve):
            if let made = sentences.made(reading) {
                if let player = try? AVAudioPlayer(data: made) { return play(player, in: next) }
                sentences.discard(reading)
            }
            wait(for: reading, reserve: reserve, in: next)
            return true
        }
    }

    /// Plays the segment once the phone has made it, or Heart's recording when it could not.
    private func wait(for reading: SentenceSounds.Reading, reserve: Data?, in segment: Segment) {
        player = nil
        speakingID = nil
        preparingID = activeID
        if let id = activeID { LessonPlaybackTrace.note("making \(id) \(recordedIndex)") }
        making = Task { [weak self, sentences] in
            let made = await sentences.sound(of: reading, need: .now)
            guard let self, !Task.isCancelled, let id = activeID else { return }
            making = nil
            preparingID = nil
            if let made, let player = try? AVAudioPlayer(data: made) {
                _ = play(player, in: segment)
            } else if let reserve, let player = try? AVAudioPlayer(data: reserve) {
                LessonPlaybackTrace.note("reserve \(id) \(recordedIndex)")
                _ = play(player, in: segment)
            } else { stop(id: id) }
        }
    }

    /// Called once a sentence plays and not before: otherwise a later one could be made while the learner waits for this one.
    private func makeAhead() {
        let coming = remaining.lazy.compactMap { segment -> SentenceSounds.Reading? in
            if case .made(let reading, _) = segment.sound { reading } else { nil }
        }.prefix(Self.sentencesAhead)
        makingAhead?.cancel()
        makingAhead = coming.isEmpty ? nil : Task { [coming = Array(coming), sentences] in
            for reading in coming where !Task.isCancelled { _ = await sentences.sound(of: reading, need: .next) }
        }
    }

    private func play(_ player: AVAudioPlayer, in segment: Segment) -> Bool {
        self.player = player
        player.volume = Self.runVolume
        player.enableRate = segment.rate != 1
        player.rate = segment.rate
        if recordedIndex == 0, let id = activeID {
            LessonPlaybackTrace.note("output-gain \(id) \(player.volume)")
        }
        player.delegate = self
        let started = segment.pauseBefore > 0
            ? player.play(atTime: player.deviceCurrentTime + segment.pauseBefore)
            : player.play()
        guard started else {
            if let activeID { stop(id: activeID) }
            return false
        }
        #if DEBUG
        if LessonPlaybackTrace.isEnabled, let id = activeID, let bytes = player.data {
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            LessonPlaybackTrace.note("played \(id) \(recordedIndex) \(digest)")
        }
        #endif
        segmentIndex = recordedIndex
        if let id = activeID { LessonPlaybackTrace.note("start \(id) \(recordedIndex)") }
        recordedIndex += 1
        speakingID = activeID
        makeAhead()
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
        making?.cancel()
        making = nil
        makingAhead?.cancel()
        makingAhead = nil
        preparingID = nil
        highlightedPart = nil
        activeID = nil
        speakingID = nil
        segmentIndex = nil
    }
}
