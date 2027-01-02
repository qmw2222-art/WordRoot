import AVFoundation
import CryptoKit
import Foundation

/// The sentences this phone has made, kept so that none is made twice. They live in Caches: the system may take
/// the space back, backups leave them out, and the oldest make room once there are more than `capacity` bytes.
struct SentenceStore {
    /// Change it when the model or the way a sentence is finished changes: the earlier files are then left unused.
    private static let edition = "kokoro-1.0-int8-1"
    /// About four thousand sentences.
    private static let capacity = 100_000_000
    private static let bitRate = 64_000

    private let folder: URL

    init(folder: URL = Self.standardFolder) { self.folder = folder }

    /// A UI test starts with nothing made.
    private static let standardFolder: URL = {
        #if DEBUG
        if let run = ProcessInfo.processInfo.environment["WORDROOT_UI_TEST_RUN"], UUID(uuidString: run) != nil {
            return URL.temporaryDirectory.appendingPathComponent("wordroot-sentences-" + run, isDirectory: true)
        }
        #endif
        return URL.cachesDirectory.appendingPathComponent("Sentences", isDirectory: true)
    }()

    func sound(of reading: SentenceSounds.Reading) -> Data? {
        let file = url(of: reading)
        guard let data = try? Data(contentsOf: file) else { return nil }
        // The date says which files were last heard, so the ones in use are the last to go.
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
        return data
    }

    func discard(_ reading: SentenceSounds.Reading) {
        try? FileManager.default.removeItem(at: url(of: reading))
    }

    /// Compresses the samples, keeps them and returns the file's bytes.
    func keep(_ samples: [Float], of reading: SentenceSounds.Reading) throws -> Data {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let partial = folder.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: partial) }
        try Self.encode(samples, to: partial)
        let data = try Data(contentsOf: partial)
        let file = url(of: reading)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: partial, to: file)
        makeRoom()
        return data
    }

    private static func encode(_ samples: [Float], to file: URL) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(SentenceLevel.rate),
                                         channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
        channel.update(from: samples, count: samples.count)
        buffer.frameLength = AVAudioFrameCount(samples.count)
        // The file is complete once `output` is released, at the end of this function.
        let output = try AVAudioFile(forWriting: file, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SentenceLevel.rate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: bitRate
        ])
        try output.write(from: buffer)
    }

    private func makeRoom() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        let kept = files.compactMap { file -> (file: URL, size: Int, date: Date)? in
            guard let values = try? file.resourceValues(forKeys: keys), let size = values.fileSize,
                  let date = values.contentModificationDate else { return nil }
            return (file, size, date)
        }
        var excess = kept.reduce(0) { $0 + $1.size } - Self.capacity
        for old in kept.sorted(by: { $0.date < $1.date }) where excess > 0 {
            try? FileManager.default.removeItem(at: old.file)
            excess -= old.size
        }
    }

    private func url(of reading: SentenceSounds.Reading) -> URL {
        var hash = SHA256()
        hash.update(data: Data(Self.edition.utf8))
        hash.update(data: reading.style)
        hash.update(data: reading.tokens)
        let name = hash.finalize().map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".m4a")
    }
}
