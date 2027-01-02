import Foundation
import SQLite3

/// The sounds of every lesson sentence and the style of every voice that reads them on the phone.
/// Tools/pack_sentence_sounds.py makes the file. A sentence that is not in it cannot be read this way.
final class SentenceSounds {
    /// What the model needs for one sentence in one voice.
    struct Reading: Equatable {
        /// 64-bit token numbers with the model's padding token at both ends.
        let tokens: Data
        let style: Data
    }

    private static let styleBytes = 256 * MemoryLayout<Float>.size
    private static let padding: Int64 = 0
    private let database: OpaquePointer?

    init(bundle: Bundle = .main) {
        var connection: OpaquePointer?
        if let file = bundle.url(forResource: "SentenceSounds", withExtension: "sqlite"),
           sqlite3_open_v2(file.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
            database = connection
        } else {
            sqlite3_close(connection)
            database = nil
        }
    }

    deinit { sqlite3_close(database) }

    func reading(of text: String, in voice: EnglishVoice) -> Reading? {
        guard let sounds = blob("SELECT sounds FROM sentences WHERE text = ?", text.precomposedStringWithCanonicalMapping),
              // A voice has one style for each length of a text.
              let style = blob("SELECT substr(rows, 1 + \(sounds.count * Self.styleBytes), \(Self.styleBytes)) FROM styles WHERE voice = ?",
                               voice.rawValue), style.count == Self.styleBytes else { return nil }
        let tokens = [Self.padding] + sounds.map(Int64.init) + [Self.padding]
        return Reading(tokens: tokens.withUnsafeBytes { Data($0) }, style: style)
    }

    private func blob(_ sql: String, _ key: String) -> Data? {
        var statement: OpaquePointer?
        guard let database, sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard key.withCString({ sqlite3_bind_text(statement, 1, $0, -1, transient) }) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
    }
}
