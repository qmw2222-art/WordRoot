import SwiftUI

struct DelayedRecallEntry: Codable, Equatable {
    var completedAt: Date?
    var result: String?
    var answer: String?
}

struct DelayedRecallJournal: Codable {
    var entries: [String: DelayedRecallEntry] = [:]

    static let storageKey = "wordroot.delayedRecall.v1"

    static func decode(_ data: Data) -> Self {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func dueStage(completedAt: Date, now: Date, calendar: Calendar = .current) -> Int? {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: completedAt),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        if days >= 30 { return 30 }
        if days >= 7 { return 7 }
        return nil
    }
}

struct DelayedRecallView: View {
    let day: CourseDay
    let words: [Word]
    let completedAt: Date
    let stage: Int
    @AppStorage(DelayedRecallJournal.storageKey) private var data = Data()
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var answer = ""
    @State private var revealed = false

    private var journal: DelayedRecallJournal { .decode(data) }
    private var item: Word { words[min(index, words.count - 1)] }
    private var entryKey: String { "\(day.unitID).\(stage).\(item.id)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(stage == 7 ? "一周后回想" : "一个月后回想")
                    .font(.headline).foregroundStyle(MapStyle.pine)
                Text("先听完整单词，合上旧课的提示，试着说出意思。不会也可以直接看解释。")
                    .foregroundStyle(MapStyle.secondary)
                Text(item.word).font(.system(.largeTitle, design: .serif, weight: .bold))
                    .accessibilityIdentifier("delayed.word")
                SpeechButton(id: "delayed.\(entryKey)", text: item.word,
                             pronunciation: item.pronunciation, label: "听单词发音",
                             identifier: "delayed.audio")
                if !revealed {
                    TextField("写下你想到的意思（可以跳过）", text: $answer, axis: .vertical)
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("delayed.answer")
                    Button("看看解释") { revealed = true }
                        .accessibilityIdentifier("delayed.reveal")
                } else {
                    Text(item.primaryMeaning).font(.title3.weight(.semibold))
                        .accessibilityIdentifier("delayed.meaning")
                    Text(item.example).font(.body)
                    Text(item.translation).foregroundStyle(MapStyle.secondary)
                    TextField("如果需要，先听听自己怎样回想的", text: $answer, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                    Text("这次你能自己想起吗？")
                    Button("能自己想起") { save("independent") }
                        .accessibilityIdentifier("delayed.independent")
                    Button("看提示后才想起") { save("assisted") }
                        .accessibilityIdentifier("delayed.assisted")
                    Button("还想不起来") { save("not_recalled") }
                        .accessibilityIdentifier("delayed.notRecalled")
                }
                if words.count > 1 && index + 1 < words.count {
                    Button("跳过这词") { save("skipped") }
                        .accessibilityIdentifier("delayed.skip")
                }
            }
            .padding(22)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle("第 \(stage) 天回访")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save(_ result: String) {
        var updated = journal
        updated.entries[entryKey] = DelayedRecallEntry(completedAt: .now, result: result,
                                                        answer: answer.isEmpty ? nil : answer)
        data = updated.encoded()
        if index + 1 < words.count {
            index += 1
            answer = ""
            revealed = false
        } else {
            dismiss()
        }
    }
}

enum DelayedRecallSchedule {
    static func eligibleWords(day: CourseDay, lexicon: Lexicon, credited: Set<String>) -> [Word] {
        day.lessonIDs.compactMap { id in
            guard credited.contains(id), let word = lexicon.word(id: id) else { return nil }
            return word
        }
    }

    static func key(day: CourseDay, stage: Int, wordID: String) -> String {
        "\(day.unitID).\(stage).\(wordID)"
    }

    static func completedCount(day: CourseDay, stage: Int, words: [Word],
                               journal: DelayedRecallJournal) -> Int {
        words.filter { journal.entries[key(day: day, stage: stage, wordID: $0.id)] != nil }.count
    }
}
