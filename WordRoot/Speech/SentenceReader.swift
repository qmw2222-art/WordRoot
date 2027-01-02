import Foundation
import os

/// Owns the speech model. Everything happens on one background queue, one sentence at a time. The model takes up
/// to 400 MB, so it is loaded for the first sentence and let go once nothing has been asked of it for a while.
final class SentenceReader: @unchecked Sendable {
    /// The speed of the recordings.
    private static let speed: Float = 0.93
    private static let idleSeconds = 30.0
    private static let log = Logger(subsystem: "local.wordroot.ios", category: "sentence-voice")

    private let queue = DispatchQueue(label: "wordroot.sentence-voice", qos: .userInitiated)
    private let store: SentenceStore
    // Both are touched on `queue` only.
    private var engine: KokoroEngine?
    private var idle: DispatchWorkItem?

    init(store: SentenceStore) { self.store = store }

    /// The sentence as an audio file, or nil when the phone could not make it.
    func read(_ reading: SentenceSounds.Reading) async -> Data? {
        await withCheckedContinuation { answer in
            queue.async { answer.resume(returning: self.make(reading)) }
        }
    }

    func release() {
        queue.async { self.letGo() }
    }

    private func letGo() {
        idle?.cancel()
        idle = nil
        engine = nil
    }

    private func make(_ reading: SentenceSounds.Reading) -> Data? {
        idle?.cancel()
        defer {
            let item = DispatchWorkItem { [weak self] in self?.letGo() }
            idle = item
            queue.asyncAfter(deadline: .now() + Self.idleSeconds, execute: item)
        }
        do {
            let model = try engine ?? Self.load()
            engine = model
            let raw = try model.samples(forTokens: reading.tokens, style: reading.style, speed: Self.speed)
            let samples = raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            guard let finished = SentenceLevel.finished(samples) else {
                Self.log.error("the model returned no speech")
                return nil
            }
            return try store.keep(finished, of: reading)
        } catch {
            Self.log.error("a sentence was not made: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func load() throws -> KokoroEngine {
        guard let model = Bundle.main.url(forResource: "SentenceVoice", withExtension: "onnx") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try KokoroEngine(modelAt: model.path)
    }
}
