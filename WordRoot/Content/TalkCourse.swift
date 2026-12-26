import Foundation

/// A short talk to listen to, three questions about it, and something to write afterwards.
struct ListeningTalk: Decodable, Identifiable {
    struct Writing: Decodable {
        /// What to write, in Chinese.
        let prompt: String
        /// English openings that help the learner start.
        let hints: [String]
        let sample: [ReadingPassage.Sentence]
    }

    let number: Int
    /// "B1" or "B2": the words the talk is written with.
    let level: String
    let title: String
    let titleTranslation: String
    /// What the learner is listening to, such as "电话留言".
    let kind: String
    let sentences: [ReadingPassage.Sentence]
    let questions: [ListeningDialogue.Question]
    let writing: Writing

    var id: Int { number }
}

/// The listening talks that follow the B1 and the B2 words.
struct TalkCourse {
    /// Talk N keeps its log in the study journal under 50000 + N, clear of the days, the grammar lessons and the passages.
    static let journalOffset = 50000

    static let bundled = load(from: .main)

    let talks: [ListeningTalk]

    subscript(number: Int) -> ListeningTalk? {
        talks.indices.contains(number - 1) ? talks[number - 1] : nil
    }

    /// The levels in the order of the file.
    var levels: [String] {
        talks.reduce(into: [String]()) { levels, talk in
            if levels.last != talk.level { levels.append(talk.level) }
        }
    }

    func talks(of level: String) -> [ListeningTalk] { talks.filter { $0.level == level } }

    static func journalDay(of talk: ListeningTalk) -> Int { journalOffset + talk.number }

    /// A missing or damaged file leaves the talks out. The rest of the course still works.
    static func load(from bundle: Bundle) -> Self? {
        guard let url = bundle.url(forResource: "talks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let talks = try? JSONDecoder().decode([ListeningTalk].self, from: data),
              !talks.isEmpty,
              talks.map(\.number) == Array(1 ... talks.count),
              talks.allSatisfy({ talk in
                  !talk.sentences.isEmpty && !talk.questions.isEmpty
                      && talk.questions.allSatisfy { $0.options.indices.contains($0.answer) }
                      && !talk.writing.sample.isEmpty
              }) else { return nil }
        let course = Self(talks: talks)
        // The talks of a level stand together, so the list can show one section a level.
        guard Set(course.levels).count == course.levels.count else { return nil }
        return course
    }
}
