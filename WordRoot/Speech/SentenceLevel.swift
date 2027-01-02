import Foundation

/// Gives a sentence made on the phone the level, the ends and the pauses of the recorded ones.
/// The same steps and numbers as Tools/render_lesson_audio.py, which made the recordings.
enum SentenceLevel {
    static let rate = 24_000
    private static let loudness: Float = 0.095
    private static let ceiling: Float = 0.86
    /// This much of a sentence, a hard vowel onset, may be bent at the ceiling instead of turning all of it down.
    private static let pulseSeconds = 0.002
    private static let padBefore = 0.04, padAfter = 0.13
    private static let frame = 2048, hop = 512
    private static let silenceRatio: Float = 0.001  // 60 dB below the loudest frame
    private static let quietest: Float = 0.03, shortest = 0.10

    /// nil when the model returned nothing that can be heard as speech.
    static func finished(_ raw: [Float]) -> [Float]? {
        let speech = trimmed(raw)
        let peak = speech.reduce(0) { max($0, abs($1)) }
        guard speech.allSatisfy(\.isFinite), peak >= quietest, Double(speech.count) >= Double(rate) * shortest else { return nil }
        let level = loudness / max(rms(speech), 0.001)
        let levelled = level <= ceiling / peak ? speech.map { $0 * level } : heldAtCeiling(speech, level: level)
        return [Float](repeating: 0, count: Int(Double(rate) * padBefore)) + levelled
            + [Float](repeating: 0, count: Int(Double(rate) * padAfter))
    }

    private static func rms(_ signal: [Float]) -> Float {
        guard !signal.isEmpty else { return 0 }
        return Float((signal.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(signal.count)).squareRoot())
    }

    /// Without the model's silence before and after the speech.
    private static func trimmed(_ signal: [Float]) -> [Float] {
        var energy = [0.0]
        energy.reserveCapacity(signal.count + 1)
        for sample in signal { energy.append(energy[energy.count - 1] + Double(sample) * Double(sample)) }
        // Frames are centred on every `hop` samples, with silence outside the signal.
        let frames = (0...signal.count / hop).map { index -> Float in
            let centre = index * hop
            let sum = energy[min(signal.count, centre + frame / 2)] - energy[max(0, centre - frame / 2)]
            return Float((sum / Double(frame)).squareRoot())
        }
        let floor = (frames.max() ?? 0) * silenceRatio
        guard let first = frames.firstIndex(where: { $0 > floor }), let last = frames.lastIndex(where: { $0 > floor })
        else { return [] }
        return Array(signal[min(signal.count, first * hop)..<min(signal.count, (last + 1) * hop)])
    }

    private static func heldAtCeiling(_ signal: [Float], level: Float) -> [Float] {
        let spare = max(1, Int(Double(rate) * pulseSeconds))
        let magnitudes = signal.map(abs).sorted()
        let body = magnitudes.count > spare + 1 ? magnitudes[magnitudes.count - spare - 1] : magnitudes.last ?? 0
        let gain = min(level, ceiling / max(body, 1e-6))
        let knee = ceiling * 0.8, room = ceiling - knee
        return signal.map { sample in
            let scaled = sample * gain
            guard abs(scaled) > knee else { return scaled }
            return (scaled < 0 ? -1 : 1) * (knee + room * tanh((abs(scaled) - knee) / room))
        }
    }
}
