import Foundation

/// The grammar points of the B1 and B2 levels: one a lesson, with sentences to hear and sentences to say.
/// A lesson has the shape of a daily sentence pattern, so it is studied in the same view.
struct GrammarCourse {
    /// The lessons of one level. Lessons are numbered through the levels: B2 goes on where B1 ends.
    struct Level: Identifiable {
        let title: String
        let lessons: [SentencePattern]
        var id: String { title }
    }

    /// Journal days of the 100-day course end at 100. Grammar lesson N keeps its log under 30000 + N.
    static let journalOffset = 30000

    static let bundled = load(from: .main)

    let levels: [Level]
    let lessons: [SentencePattern]

    init(levels: [Level]) {
        self.levels = levels
        lessons = levels.flatMap(\.lessons)
    }

    /// The level a lesson belongs to, such as "B1".
    func level(of lesson: SentencePattern) -> String {
        levels.first { $0.lessons.contains { $0.day == lesson.day } }?.title ?? ""
    }

    subscript(number: Int) -> SentencePattern? {
        lessons.indices.contains(number - 1) ? lessons[number - 1] : nil
    }

    static func number(of lesson: SentencePattern) -> Int { lesson.day - journalOffset }

    /// A missing or damaged file ends the course at the level before it. With no B1 file there are no
    /// grammar lessons, and the rest of the course still works.
    static func load(from bundle: Bundle) -> Self? {
        var levels: [Level] = []
        var count = 0
        for title in ["B1", "B2"] {
            guard let url = bundle.url(forResource: "grammar-" + title.lowercased(), withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let lessons = try? JSONDecoder().decode([SentencePattern].self, from: data),
                  !lessons.isEmpty,
                  lessons.map(\.day) == Array(journalOffset + count + 1 ... journalOffset + count + lessons.count),
                  lessons.allSatisfy({ $0.examples.count >= 2 && !$0.drills.isEmpty }) else { break }
            levels.append(Level(title: title, lessons: lessons))
            count += lessons.count
        }
        return levels.isEmpty ? nil : Self(levels: levels)
    }
}
