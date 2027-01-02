import Foundation

/// A check at the end of a level: words of the level, grammar gaps, a talk to hear and a passage to read.
/// It checks what this course teaches at B1 and at B2. It is not an official CEFR exam.
struct LevelTest: Decodable, Identifiable {
    /// A sentence with one gap, written ____, and three ways to fill it.
    struct Gap: Decodable, Hashable {
        /// The grammar lesson to go over again when the gap is missed.
        let lesson: Int
        let text: String
        let translation: String
        let options: [String]
        let answer: Int
    }

    /// A talk that is heard and never shown, with questions about it.
    struct Listening: Decodable {
        /// What the learner is listening to, such as "朋友留言".
        let kind: String
        let sentences: [ReadingPassage.Sentence]
        let questions: [ListeningDialogue.Question]
    }

    struct Reading: Decodable {
        let title: String
        let titleTranslation: String
        let sentences: [ReadingPassage.Sentence]
        let questions: [ListeningDialogue.Question]
    }

    /// "B1" or "B2".
    let level: String
    let grammar: [Gap]
    let listening: Listening
    let reading: Reading

    var id: String { level }
}

/// The level tests. The words of a test are drawn from the level's lessons when it is taken;
/// the file holds what had to be written: the gaps, the talk and the passage, none of which is in a lesson.
struct LevelTestCourse {
    /// A result is kept in the study journal under 60001 (B1) or 60002 (B2), clear of the stage tests (days 0 to 100).
    static let journalOffset = 60000
    static let numbers = ["B1": 1, "B2": 2]
    /// The kind of a level test's result in the study journal.
    static let kind = "level"
    static let gapMark = "____"

    static let bundled = load(from: .main)

    let tests: [LevelTest]

    subscript(level: String) -> LevelTest? { tests.first { $0.level == level } }

    static func journalDay(of test: LevelTest) -> Int { journalOffset + (numbers[test.level] ?? 0) }

    /// The level of a result kept under this day, or nil when the day is not a level test's.
    static func level(ofJournalDay day: Int) -> String? {
        numbers.first { journalOffset + $0.value == day }?.key
    }

    /// A missing or damaged file leaves the level tests out. The rest of the course still works.
    static func load(from bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "level-tests", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let tests = try? JSONDecoder().decode([LevelTest].self, from: data),
              !tests.isEmpty,
              Set(tests.map(\.level)).count == tests.count,
              tests.allSatisfy({ test in
                  let asked = test.listening.questions + test.reading.questions
                  return numbers[test.level] != nil
                      && !test.grammar.isEmpty
                      && test.grammar.allSatisfy { $0.text.components(separatedBy: gapMark).count == 2 && $0.options.indices.contains($0.answer) }
                      && !test.listening.sentences.isEmpty && !test.listening.questions.isEmpty
                      && !test.reading.sentences.isEmpty && !test.reading.questions.isEmpty
                      && asked.allSatisfy { $0.options.indices.contains($0.answer) }
              }) else { return nil }
        return Self(tests: tests)
    }
}

/// How a level test went, part by part, and whether it reaches the mark.
struct LevelScore {
    struct Part: Identifiable {
        let name: String
        let correct: Int
        let total: Int

        var id: String { name }
        var share: Double { total == 0 ? 1 : Double(correct) / Double(total) }
    }

    /// The mark: at least this share of all questions, and at least half of every part.
    static let passingShare = 0.7

    let parts: [Part]

    init(_ result: StudyJournal.TestResult) {
        parts = [
            Part(name: "词汇", correct: result.wordsCorrect, total: result.wordsTotal),
            Part(name: "语法", correct: result.sentencesCorrect, total: result.sentencesTotal),
            Part(name: "听力", correct: result.listeningCorrect ?? 0, total: result.listeningTotal ?? 0),
            Part(name: "阅读", correct: result.readingCorrect ?? 0, total: result.readingTotal ?? 0)
        ].filter { $0.total > 0 }
    }

    var correct: Int { parts.reduce(0) { $0 + $1.correct } }
    var total: Int { parts.reduce(0) { $0 + $1.total } }

    var passed: Bool {
        total > 0 && Double(correct) >= Double(total) * Self.passingShare && parts.allSatisfy { $0.correct * 2 >= $0.total }
    }

    /// The parts to go over again before the next try, the weakest first. A test that reaches the mark has none.
    var weak: [Part] { passed ? [] : parts.filter { $0.share < Self.passingShare }.sorted { $0.share < $1.share } }

    /// One line for a list: "答对 27 / 38 · 达标".
    var summary: String { "答对 \(correct) / \(total) · \(passed ? "达标" : "还没达标")" }
}
