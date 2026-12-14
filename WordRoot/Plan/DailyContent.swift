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

        func accepts(_ attempt: String) -> Bool {
            let said = SpokenText.normalized(attempt)
            return !said.isEmpty && ([answer] + (accept ?? [])).contains { SpokenText.normalized($0) == said }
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
    private static let expansions = [
        "i'm": "i am", "it's": "it is", "that's": "that is", "what's": "what is", "where's": "where is",
        "he's": "he is", "she's": "she is", "you're": "you are", "we're": "we are", "they're": "they are",
        "don't": "do not", "doesn't": "does not", "didn't": "did not", "can't": "cannot", "isn't": "is not",
        "aren't": "are not", "wasn't": "was not", "weren't": "were not", "won't": "will not", "i'd": "i would",
        "i'll": "i will", "let's": "let us", "there's": "there is", "i've": "i have", "can not": "cannot"
    ]

    /// Lowercased words with contractions spelled out, so "I'm" and "I am" compare equal.
    static func words(_ text: String) -> [String] {
        var lowered = text.lowercased().replacingOccurrences(of: "’", with: "'")
        for (short, long) in expansions { lowered = lowered.replacingOccurrences(of: short, with: long) }
        return lowered.split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }

    static func normalized(_ text: String) -> String { words(text).joined(separator: " ") }

    /// The share of the target's words heard in order in what was said.
    static func coverage(of target: String, in said: String) -> Double {
        let wanted = words(target), heard = words(said)
        guard !wanted.isEmpty else { return 0 }
        var next = heard.startIndex, matched = 0
        for word in wanted {
            if let found = heard[next...].firstIndex(of: word) {
                matched += 1
                next = heard.index(after: found)
            }
        }
        return Double(matched) / Double(wanted.count)
    }
}
