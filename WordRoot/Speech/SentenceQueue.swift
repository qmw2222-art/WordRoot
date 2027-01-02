import Foundation
import UIKit

/// Decides which sentence the phone makes next: first what the learner waits for, then what follows it in a
/// passage, then the sentence of the card on screen. Making one costs about six joules, so nothing else is made.
@MainActor
final class SentenceQueue {
    enum Need: Int, Comparable {
        /// The card is on screen and may be played.
        case likely
        /// It follows the sentence that is being played.
        case next
        /// The learner has pressed play.
        case now

        static func < (left: Need, right: Need) -> Bool { left.rawValue < right.rawValue }
    }

    private struct Job {
        let reading: SentenceSounds.Reading
        var askers: [UUID: (need: Need, answer: CheckedContinuation<Data?, Never>)]
        /// As urgent as the most urgent of those who still wait for it.
        var need: Need { askers.values.map(\.need).max() ?? .likely }
    }

    /// No more cards than this are prepared ahead. What a fourth one asks for is made when it is played.
    private static let likelyLimit = 3
    /// After a memory warning only what is played is made for this long.
    private static let restSeconds = 60.0

    private let sounds: SentenceSounds
    private let store: SentenceStore
    private let reader: SentenceReader
    private var waiting: [Job] = []
    private var working: Job?
    /// Until then nothing is made ahead, so that the model stays out of memory.
    private var restUntil = Date.distantPast

    init(sounds: SentenceSounds = SentenceSounds(), store: SentenceStore = SentenceStore()) {
        self.sounds = sounds
        self.store = store
        reader = SentenceReader(store: store)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(leftScreen), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(cameBack), name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(memoryIsShort), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    /// nil when this sentence cannot be made on the phone.
    func reading(of text: String, in voice: EnglishVoice) -> SentenceSounds.Reading? {
        sounds.reading(of: text, in: voice)
    }

    /// The sentence when it has been made before.
    func made(_ reading: SentenceSounds.Reading) -> Data? { store.sound(of: reading) }

    /// Forgets a file that cannot be played, so that the sentence is made again.
    func discard(_ reading: SentenceSounds.Reading) { store.discard(reading) }

    /// Waits until the sentence is made. nil when it was not: it failed, the caller was cancelled, or nobody has
    /// asked to hear it yet and the phone should rather rest.
    func sound(of reading: SentenceSounds.Reading, need: Need) async -> Data? {
        if let made = made(reading) { return made }
        if need < .now, Date.now < restUntil { return nil }
        if need == .likely, !mayPrepare(reading) { return nil }
        let ticket = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                if Task.isCancelled { answer.resume(returning: nil) } else { add(reading, need, ticket, answer) }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(ticket) }
        }
    }

    /// A hot phone, or one that is saving its battery, makes only what is played.
    private func mayPrepare(_ reading: SentenceSounds.Reading) -> Bool {
        let phone = ProcessInfo.processInfo
        guard !phone.isLowPowerModeEnabled, phone.thermalState == .nominal || phone.thermalState == .fair else { return false }
        return waiting.contains { $0.reading == reading } || waiting.filter { $0.need == .likely }.count < Self.likelyLimit
    }

    private func add(_ reading: SentenceSounds.Reading, _ need: Need, _ ticket: UUID,
                     _ answer: CheckedContinuation<Data?, Never>) {
        if working?.reading == reading {
            working?.askers[ticket] = (need, answer)
        } else if let index = waiting.firstIndex(where: { $0.reading == reading }) {
            waiting[index].askers[ticket] = (need, answer)
        } else {
            waiting.append(Job(reading: reading, askers: [ticket: (need, answer)]))
        }
        startNext()
    }

    private func startNext() {
        guard working == nil, let need = waiting.map(\.need).max(),
              let index = waiting.firstIndex(where: { $0.need == need }) else { return }
        let job = waiting.remove(at: index)
        working = job
        Task {
            let sound = await reader.read(job.reading)
            let askers = working?.askers ?? [:]
            working = nil
            for asker in askers.values { asker.answer.resume(returning: sound) }
            startNext()
        }
    }

    /// A sentence nobody waits for any more is not made. One that is half made is finished and kept.
    private func cancel(_ ticket: UUID) {
        if let asker = working?.askers.removeValue(forKey: ticket) { asker.answer.resume(returning: nil) }
        for index in waiting.indices {
            if let asker = waiting[index].askers.removeValue(forKey: ticket) { asker.answer.resume(returning: nil) }
        }
        waiting.removeAll { $0.askers.isEmpty }
    }

    @objc private func leftScreen() { rest(until: .distantFuture) }
    @objc private func cameBack() { restUntil = .distantPast }
    @objc private func memoryIsShort() { rest(until: max(restUntil, .now + Self.restSeconds)) }

    /// Lets go of the model, and of everything that would load it again at once without being heard.
    private func rest(until end: Date) {
        restUntil = end
        let dropped = waiting.filter { $0.need < .now }
        waiting.removeAll { $0.need < .now }
        for asker in dropped.flatMap(\.askers.values) { asker.answer.resume(returning: nil) }
        reader.release()
    }
}
