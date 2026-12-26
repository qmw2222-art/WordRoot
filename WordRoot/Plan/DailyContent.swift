import Foundation

/// One sentence pattern a day: eight sentences to hear and four to produce.
struct SentencePattern: Decodable, Identifiable {
    struct Example: Decodable, Hashable {
        let text: String
        let translation: String
    }

    struct Drill: Decodable, Hashable {
        let prompt: String
        let answer: String
        let accept: [String]?

        /// What was said may hold "I'd" or "she's", which can each be spelled out two ways; it is right when
        /// one of them is an answer. The answers are written so that their first spelling is the one meant.
        func accepts(_ attempt: String) -> Bool {
            let said = Set(SpokenText.readings(attempt).map { $0.joined(separator: " ") })
            return said != [""] && ([answer] + (accept ?? [])).contains { said.contains(SpokenText.normalized($0)) }
        }
    }

    let day: Int
    let pattern: String
    let meaning: String
    let explain: String
    let examples: [Example]
    let drills: [Drill]
    var id: Int { day }
}

/// A short two-person exchange with two questions about its gist.
struct ListeningDialogue: Decodable, Identifiable {
    struct Line: Decodable, Hashable {
        let speaker: String
        let text: String
        let translation: String
    }

    struct Question: Decodable, Hashable {
        let question: String
        let options: [String]
        let answer: Int
    }

    let day: Int
    let title: String
    let scene: String
    let lines: [Line]
    let questions: [Question]
    var id: Int { day }
}

struct DailyContent {
    let patterns: [Int: SentencePattern]
    let dialogues: [Int: ListeningDialogue]

    static let bundled = load(from: .main)

    /// A missing or damaged file leaves that part of the day out. The word lessons still work.
    static func load(from bundle: Bundle) -> Self {
        func decode<T: Decodable>(_ name: String) -> [T] {
            guard let url = bundle.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let items = try? JSONDecoder().decode([T].self, from: data) else { return [] }
            return items
        }
        let patterns: [SentencePattern] = decode("patterns")
        let dialogues: [ListeningDialogue] = decode("listening")
        return Self(
            patterns: Dictionary(patterns.filter { $0.examples.count >= 2 && !$0.drills.isEmpty }.map { ($0.day, $0) },
                                 uniquingKeysWith: { first, _ in first }),
            dialogues: Dictionary(dialogues.filter { $0.lines.count >= 2 && $0.questions.allSatisfy { $0.options.indices.contains($0.answer) } }
                .map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        )
    }
}

enum SpokenText {
    /// Contractions that do not follow the endings below.
    private static let irregular = ["can't": ["cannot"], "won't": ["will", "not"], "shan't": ["shall", "not"], "let's": ["let", "us"]]
    /// Endings with one way to spell them out.
    private static let endings = [("n't", "not"), ("'ve", "have"), ("'ll", "will"), ("'re", "are"), ("'m", "am")]
    /// After these words 's is "is" or "has". After any other word it marks an owner and stays as it is.
    private static let subjects: Set<String> = ["he", "she", "it", "that", "there", "here", "what", "where", "who", "when", "how", "why"]
    /// A sentence with many "I'd" and "she's" would double its readings again and again; past this the first spelling stands.
    private static let maxReadings = 16

    /// The ways to spell out one lowercased word, the usual one first. Most words have one way.
    private static func spellings(of word: String) -> [[String]] {
        if let whole = irregular[word] { return [whole] }
        for (ending, full) in endings where word.hasSuffix(ending) && word.count > ending.count {
            return [[String(word.dropLast(ending.count)), full]]
        }
        let stem = String(word.dropLast(2))
        if word.hasSuffix("'d"), !stem.isEmpty { return [[stem, "would"], [stem, "had"]] }
        if word.hasSuffix("'s"), subjects.contains(stem) { return [[stem, "is"], [stem, "has"]] }
        return [[word]]
    }

    /// Every way to read a sentence once its contractions are spelled out, in lowercased words. "I'm" is
    /// "I am"; "I'd" is "I would" or "I had", and "she's" is "she is" or "she has", so a sentence with one
    /// of those has two readings. The first reading takes "would" and "is".
    static func readings(_ text: String) -> [[String]] {
        let lowered = text.lowercased().replacingOccurrences(of: "’", with: "'")
        var readings: [[String]] = [[]]
        for word in lowered.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'") }) {
            let all = spellings(of: String(word))
            let used = readings.count * all.count > maxReadings ? [all[0]] : all
            readings = used.flatMap { spelling in readings.map { $0 + spelling } }
        }
        return readings.map { words in
            // "can not" is "cannot".
            words.reduce(into: [String]()) { joined, word in
                if word == "not", joined.last == "can" { joined[joined.count - 1] = "cannot" } else { joined.append(word) }
            }
        }
    }

    /// Lowercased words with contractions spelled out, so "I'm" and "I am" compare equal.
    static func words(_ text: String) -> [String] { readings(text)[0] }

    static func normalized(_ text: String) -> String { words(text).joined(separator: " ") }

    /// The share of the target's words heard in order in what was said, in the reading of it that fits best.
    static func coverage(of target: String, in said: String) -> Double {
        let wanted = words(target)
        guard !wanted.isEmpty else { return 0 }
        return readings(said).map { heard in
            var next = heard.startIndex, matched = 0
            for word in wanted {
                if let found = heard[next...].firstIndex(of: word) {
                    matched += 1
                    next = heard.index(after: found)
                }
            }
            return Double(matched) / Double(wanted.count)
        }.max() ?? 0
    }
}
