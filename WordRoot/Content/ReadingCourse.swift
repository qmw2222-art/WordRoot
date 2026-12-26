import Foundation

/// A short passage to read, three questions about it, and a topic to talk about afterwards.
struct ReadingPassage: Decodable, Identifiable {
    struct Sentence: Decodable, Hashable {
        let text: String
        let translation: String
    }

    struct Topic: Decodable {
        /// What to talk about, in Chinese.
        let prompt: String
        /// English openings that help the learner start.
        let hints: [String]
        let sample: [Sentence]
    }

    let number: Int
    /// "B1" or "B2": the words the passage is written with.
    let level: String
    let title: String
    let titleTranslation: String
    let paragraphs: [[Sentence]]
    let questions: [ListeningDialogue.Question]
    let topic: Topic

    var id: Int { number }
    var sentences: [Sentence] { paragraphs.flatMap { $0 } }
}

/// The reading passages that follow the B1 and the B2 words.
struct ReadingCourse {
    /// Passage N keeps its log in the study journal under 40000 + N, clear of the days and the grammar lessons.
    static let journalOffset = 40000

    static let bundled = load(from: .main)

    let passages: [ReadingPassage]

    subscript(number: Int) -> ReadingPassage? {
        passages.indices.contains(number - 1) ? passages[number - 1] : nil
    }

    /// The levels in the order of the file.
    var levels: [String] {
        passages.reduce(into: [String]()) { levels, passage in
            if levels.last != passage.level { levels.append(passage.level) }
        }
    }

    func passages(of level: String) -> [ReadingPassage] { passages.filter { $0.level == level } }

    static func journalDay(of passage: ReadingPassage) -> Int { journalOffset + passage.number }

    /// A missing or damaged file leaves the passages out. The rest of the course still works.
    static func load(from bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "reading", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let passages = try? JSONDecoder().decode([ReadingPassage].self, from: data),
              !passages.isEmpty,
              passages.map(\.number) == Array(1 ... passages.count),
              passages.allSatisfy({ passage in
                  !passage.sentences.isEmpty && !passage.paragraphs.contains(where: \.isEmpty)
                      && !passage.questions.isEmpty
                      && passage.questions.allSatisfy { $0.options.indices.contains($0.answer) }
                      && !passage.topic.sample.isEmpty
              }) else { return nil }
        let course = Self(passages: passages)
        // The passages of a level stand together, so the list can show one section a level.
        guard Set(course.levels).count == course.levels.count else { return nil }
        return course
    }
}
