import AVFoundation
import Observation
import Speech

/// Listens to one spoken English sentence and reports the words it heard.
/// It tells the learner whether the target words came out. It does not grade pronunciation.
@MainActor
@Observable
final class SpeechChecker {
    enum State: Equatable {
        case idle
        case listening
        case unavailable(String)
    }

    static let passingCoverage = 0.8
    private static let silenceLimit: TimeInterval = 1.6
    private static let hardLimit: TimeInterval = 12

    private(set) var state: State = .idle
    private(set) var transcript = ""
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var onFinish: ((String) -> Void)?

    var isListening: Bool { state == .listening }

    /// Starts listening. `finished` receives what was heard, which may be empty.
    func listen(finished: @escaping (String) -> Void) async {
        guard state != .listening else { return }
        guard let recognizer, recognizer.isAvailable else {
            state = .unavailable("这台设备现在不能识别英语语音，可以改用打字。")
            return
        }
        guard await Self.permitted() else {
            state = .unavailable("需要在系统设置里允许麦克风和语音识别，也可以改用打字。")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            engine.prepare()
            try engine.start()
            self.request = request
            transcript = ""
            onFinish = finished
            state = .listening
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let heard = result?.bestTranscription.formattedString
                let ended = result?.isFinal == true || error != nil
                Task { @MainActor [weak self] in
                    guard let self, self.state == .listening else { return }
                    if let heard {
                        self.transcript = heard
                        self.restartTimeout(after: Self.silenceLimit)
                    }
                    if ended { self.stop() }
                }
            }
            restartTimeout(after: Self.hardLimit)
        } catch {
            teardown()
            state = .unavailable("麦克风暂时用不了，可以改用打字。")
        }
    }

    /// Ends the turn and hands back what was heard so far.
    func stop() {
        guard state == .listening else { return }
        let heard = transcript
        let finished = onFinish
        teardown()
        state = .idle
        finished?(heard)
    }

    private func restartTimeout(after seconds: TimeInterval) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private func teardown() {
        timeout?.cancel()
        timeout = nil
        onFinish = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func permitted() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}
