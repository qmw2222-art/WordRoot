import Foundation
import SwiftData

/// One lesson of the second stage: eleven or twelve common words and a dialogue that uses them.
struct Stage2Lesson: Decodable, Identifiable {
    let lesson: Int
    let title: String
    /// The part the lesson belongs to, such as "B1 词汇". The A1–A2 lessons the stage began with carry none.
    let part: String?
    let wordIDs: [String]
    let dialogue: ListeningDialogue

    var id: Int { lesson }
    var recordID: Int { Stage2Course.recordOffset + lesson }

    func words(in lexicon: Lexicon) -> [Word] { wordIDs.compactMap { lexicon.stage2Words[$0] } }
}

/// The common words the 100-day course leaves out, grouped by everyday scene.
/// The A1–A2 words come first. The B1 and B2 words follow as further parts of the same list of lessons.
struct Stage2Course {
    /// Learning records of the 100-day course end at 6100. Lesson N of this stage is stored as 20000 + N.
    static let recordOffset = 20000
    static let records = 20001...20999
    /// No lesson has ever held more cards than this. A lesson that lost a word may have a stored step this high.
    static let largestLesson = 12

    let lessons: [Stage2Lesson]

    /// Lessons that follow one another under the same part name.
    struct Part: Identifiable {
        let title: String
        let lessons: [Stage2Lesson]

        var id: String { title }
        /// "B1 词汇" is listed as "B1" where room is short.
        var shortTitle: String { title.split(separator: " ").first.map(String.init) ?? title }
    }

    static let firstPartTitle = "A1–A2 常用词"

    var parts: [Part] {
        var parts: [Part] = []
        for lesson in lessons {
            let title = lesson.part ?? Self.firstPartTitle
            if let last = parts.last, last.title == title {
                parts[parts.count - 1] = Part(title: title, lessons: last.lessons + [lesson])
            } else {
                parts.append(Part(title: title, lessons: [lesson]))
            }
        }
        return parts
    }

    subscript(number: Int) -> Stage2Lesson? {
        lessons.indices.contains(number - 1) ? lessons[number - 1] : nil
    }

    func lesson(forRecord record: Int) -> Stage2Lesson? {
        Self.records.contains(record) ? self[record - Self.recordOffset] : nil
    }

    /// Records written before a word was renamed or merged take the current word, and a step past the last card is pulled back.
    func adoptRenamedWords(in context: ModelContext) throws {
        let range = Self.records
        let rows = try context.fetch(FetchDescriptor<CourseDayRecord>(
            predicate: #Predicate { $0.day >= range.lowerBound && $0.day <= range.upperBound }))
        for row in rows {
            guard let lesson = lesson(forRecord: row.day) else { continue }
            if let ids = row.studiedIDs {
                let covered = Set(ids.map(WordSense.canonical))
                let current = lesson.wordIDs.filter(covered.contains)
                if current != ids { row.studiedIDs = current }
            }
            if row.step > lesson.wordIDs.count { row.step = lesson.wordIDs.count }
        }
    }

    /// Nil when the stage is missing or damaged: its entry is hidden and the 100-day course is unaffected.
    static let bundled: Self? = (try? Lexicon.bundled.get()).flatMap { load(from: .main, lexicon: $0) }

    static func load(from bundle: Bundle, lexicon: Lexicon) -> Self? {
        guard let url = bundle.url(forResource: "stage2-course", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let lessons = try? JSONDecoder().decode([Stage2Lesson].self, from: data) else { return nil }
        let taught = lessons.flatMap(\.wordIDs)
        guard !lessons.isEmpty, lessons.count <= records.count,
              lessons.map(\.lesson) == Array(1...lessons.count),
              Set(taught).count == taught.count, taught.allSatisfy({ lexicon.stage2Words[$0] != nil }),
              lessons.allSatisfy({ lesson in
                  !lesson.title.isEmpty && !lesson.wordIDs.isEmpty && lesson.dialogue.lines.count >= 2
                      && !lesson.dialogue.questions.isEmpty
                      && lesson.dialogue.questions.allSatisfy { $0.options.indices.contains($0.answer) }
              }) else { return nil }
        let course = Self(lessons: lessons)
        // A part name that came back after another part would be listed twice.
        guard Set(course.parts.map(\.title)).count == course.parts.count else { return nil }
        return course
    }
}
