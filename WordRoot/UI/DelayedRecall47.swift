import SwiftUI

struct DelayedRecallEntry: Codable, Equatable {
    var completedAt: Date?
    var result: String?
    var answer: String?
    var firstExposedAt: Date? = nil
    var answerRevealedAt: Date? = nil
    var selfReportedCorrect: Bool? = nil
    var revisitID: UUID? = nil
    var heardContext: Bool? = nil
}

struct MorphologyTransferEntry: Codable, Equatable {
    var baseKnown: Bool?
    var previouslySeen: Bool?
    var answer: String?
    var result: String?
    var completedAt: Date?
}

struct MorphologyPrompt {
    let baseID: String
    let base: String
    let baseMeaning: String
    let derivative: String
    let sentence: String
    let explanation: String
    var key: String { derivative == "washable" ? DelayedRecallJournal.migrationKey : "morph50." + derivative }
    static let prompts = [
        Self(baseID: "wash.wash", base: "wash", baseMeaning: "洗", derivative: "washable", sentence: "This bag is washable.", explanation: "washable = 可洗的、可清洗的。wash（洗）+ -able（可以……的）。"),
        Self(baseID: "cook.cook", base: "cook", baseMeaning: "烹饪", derivative: "precook", sentence: "We precook the rice at home.", explanation: "precook 是预先烹饪。pre- 表示提前，cook 是做饭。"),
        Self(baseID: "basic.heat", base: "heat", baseMeaning: "加热", derivative: "reheat", sentence: "Can I reheat the soup?", explanation: "reheat 是重新加热。re- 表示再一次，heat 在这里是加热。"),
        Self(baseID: "basic.open", base: "open", baseMeaning: "打开", derivative: "reopen", sentence: "They will reopen the shop tomorrow.", explanation: "reopen 在这里指重新开门营业。re- 是再一次，open 是开门。"),
        Self(baseID: "basic.print", base: "print", baseMeaning: "打印", derivative: "printable", sentence: "Is this map printable?", explanation: "printable 是可以打印的。print（打印）加 -able（可以……的）。")
    ]
    static func forLesson(_ credited: Set<String>, journal: DelayedRecallJournal) -> Self? {
        let known = Set(credited.map(WordSense.canonical))
        let options = prompts.filter { known.contains($0.baseID) }
        // Two bases may occur in one lesson. Resume an open item, then offer an unseen one.
        return options.first { journal.morphology?[$0.key]?.result == "viewed" }
            ?? options.first { journal.morphology?[$0.key] == nil }
    }
}

struct DelayedRecallJournal: Codable {
    var entries: [String: DelayedRecallEntry] = [:]
    // Optional to keep journals written by earlier builds decodable.
    var morphology: [String: MorphologyTransferEntry]? = nil

    static let storageKey = "wordroot.delayedRecall.v1"
    static let migrationKey = "7.7.washable"
    static let baselineKey = "wordroot.baseline.v47"

    static func decode(_ data: Data) -> Self {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func migrationEligible(day: Int, credited: Set<String>, journal: Self) -> Bool {
        MorphologyPrompt.forLesson(credited, journal: journal) != nil
    }

    static func baselineMarks(_ data: Data) -> [String: Bool] {
        (try? JSONDecoder().decode([String: Bool].self, from: data)) ?? [:]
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
    let credited: Set<String>
    let baseline: [String: Bool]
    @AppStorage(DelayedRecallJournal.storageKey) private var data = Data()
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var answer = ""
    @State private var revealed = false
    @State private var migrationSeen: Bool?
    @State private var migrationBaseKnown: Bool?
    @State private var migrationAnswer = ""
    @State private var migrationRevealed = false
    @State private var reopenedAfterExposure = false
    @State private var revisitNotice = false
    @State private var saveError = false
    private var morphologyPrompt: MorphologyPrompt? { MorphologyPrompt.forLesson(credited, journal: journal) }

    private var journal: DelayedRecallJournal { .decode(data) }
    private var item: Word { words[min(index, words.count - 1)] }
    private var entryKey: String { "\(day.unitID).\(stage).\(item.id)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(stage == 7 ? "一周后回想" : "一个月后回想")
                    .font(.headline).foregroundStyle(MapStyle.pine)
                Text("先听单词，不显示拼写，试着说出意思。不会也可以跳过。")
                    .foregroundStyle(MapStyle.secondary)
                if reopenedAfterExposure {
                    Text("这题之前已经展示过，记录会按再次练习统计。")
                        .font(.footnote).foregroundStyle(MapStyle.secondary)
                }
                if journal.entries[entryKey]?.completedAt == nil {
                SpeechButton(id: "delayed.\(entryKey)", text: item.word,
                             pronunciation: item.pronunciation, label: "听单词发音",
                             identifier: "delayed.audio")
                if !revealed, let lexicon = try? Lexicon.bundled.get(), lexicon.needsMeaningContext(item) {
                    SpeechButton(id: "delayed.context." + entryKey, text: item.example,
                                 label: "听例句，分清这里的意思", identifier: "delayed.context", onPlay: {
                            var updated = journal
                            var row = updated.entries[entryKey] ?? DelayedRecallEntry()
                            row.heardContext = true
                            updated.entries[entryKey] = row
                            data = updated.encoded()
                        })
                }
                if !revealed {
                    TextField("写下你想到的意思（可以跳过）", text: $answer, axis: .vertical)
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("delayed.answer")
                    Button("看解释") { revealAnswer() }
                        .accessibilityIdentifier("delayed.reveal")
                } else {
                    Text(item.word).font(.system(.largeTitle, design: .serif, weight: .bold))
                        .accessibilityIdentifier("delayed.word")
                    Text(item.primaryMeaning).font(.title3.weight(.semibold))
                        .accessibilityIdentifier("delayed.meaning")
                    if !answer.isEmpty {
                        Text("你写下的回答：" + answer).accessibilityIdentifier("delayed.savedAnswer")
                    }
                    Text(item.example).font(.body)
                    Text(item.translation).foregroundStyle(MapStyle.secondary)
                    Text("在看解释前，你觉得自己答对了吗？")
                    Button("我原本觉得答对了") { save("independent", selfReportedCorrect: true) }
                        .accessibilityIdentifier("delayed.independent")
                    Button("我原本不确定或觉得不对") { save("attempted", selfReportedCorrect: false) }
                        .accessibilityIdentifier("delayed.assisted")
                    Button("没想起来") { save("not_recalled", selfReportedCorrect: false) }
                        .accessibilityIdentifier("delayed.notRecalled")
                }
                if journal.entries[entryKey]?.completedAt == nil {
                    Button("跳过这词") { save("skipped") }
                        .accessibilityIdentifier("delayed.skip")
                }
                }
                if journal.entries[entryKey]?.completedAt != nil, index == words.count - 1, stage == 7, migrationRevealed || DelayedRecallJournal.migrationEligible(
                    day: day.id, credited: credited, journal: journal
                ) {
                    if let prompt = morphologyPrompt { migrationExercise(prompt) }
                }
                if revisitNotice {
                    Text("刚才没想起来的用法已安排近期再练。").font(.footnote).accessibilityIdentifier("delayed.revisitStatus")
                }
                let results = words.compactMap { word -> (Word, String)? in
                    guard let result = journal.entries[DelayedRecallSchedule.key(day: day, stage: stage, wordID: word.id)]?.result else { return nil }
                    return (word, result)
                }
                let marked = results.filter { baseline[DelayedRecallSchedule.baselineKey(day: day, wordID: $0.0.id)] == false }
                let exact = marked.filter { word, result in
                    guard result != "assisted", result != "skipped",
                          let answer = journal.entries[DelayedRecallSchedule.key(day: day, stage: stage, wordID: word.id)]?.answer else { return false }
                    return DelayedRecallSchedule.isExactAcceptedAnswer(answer, for: word)
                }
                Text("本轮已记录 \(results.count) / \(words.count) 个词。").font(.footnote)
                if !marked.isEmpty {
                    Text("在原本不熟的 \(marked.count) 个词中，第一次写出的释义有 \(exact.count) 个匹配词库。")
                        .font(.footnote)
                }
                if !results.isEmpty {
                    Text("自评想起 \(results.filter { $0.1 == "independent" }.count) 个，提示后再答 \(results.filter { $0.1 == "assisted" }.count) 个，跳过 \(results.filter { $0.1 == "skipped" }.count) 个。")
                        .font(.footnote)
                }
                if results.count == words.count {
                    Button("完成回访") { dismiss() }.accessibilityIdentifier("delayed.done")
                }
            }
            .padding(22)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .alert("这次回访没有保存", isPresented: $saveError) { Button("知道了", role: .cancel) {} }
        .navigationTitle("第 \(stage) 天回访")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            index = words.firstIndex { journal.entries[DelayedRecallSchedule.key(day: day, stage: stage, wordID: $0.id)]?.completedAt == nil } ?? (words.count - 1)
            restoreQuestion()
            if stage == 7, DelayedRecallJournal.migrationEligible(day: day.id, credited: credited, journal: journal),
               let prompt = morphologyPrompt, let partial = journal.morphology?[prompt.key], partial.result == "viewed" {
                migrationSeen = partial.previouslySeen
                migrationBaseKnown = partial.baseKnown
                migrationAnswer = partial.answer ?? ""
                migrationRevealed = true
            }
        }
    }

    private func restoreQuestion() {
        let existing = journal.entries[entryKey]
        reopenedAfterExposure = existing?.answerRevealedAt != nil
        answer = existing?.answer ?? ""
        revealed = reopenedAfterExposure
    }

    private func revealAnswer() {
        var updated = journal
        var entry = updated.entries[entryKey] ?? DelayedRecallEntry(completedAt: nil, result: nil, answer: nil)
        if entry.revisitID == nil { entry.revisitID = UUID() }
        entry.answer = answer.isEmpty ? nil : answer
        if entry.answerRevealedAt == nil { entry.answerRevealedAt = .now }
        updated.entries[entryKey] = entry
        data = updated.encoded()
        revealed = true
    }

    private func migrationExercise(_ prompt: MorphologyPrompt) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("新构词迁移 · 不计入旧词回忆")
                .font(.headline).foregroundStyle(MapStyle.pine)
            if migrationBaseKnown == nil {
                Text("你本来就认识 \(prompt.base) 吗？")
                Button("认识") { migrationBaseKnown = true }
                Button("不确定，请先教我 \(prompt.base)") { migrationBaseKnown = false }
            } else if migrationSeen == nil {
                Text("你以前见过 \(prompt.derivative) 这个词吗？")
                Button("见过") { migrationSeen = true }
                Button("没见过") { migrationSeen = false }
                Button("不确定") { saveMigration("uncertain") }
            } else if !migrationRevealed {
                if migrationBaseKnown == false { Text("\(prompt.base) = \(prompt.baseMeaning)。") }
                Text("先试着理解这句，不显示词义：")
                Text(prompt.sentence).font(.title3.weight(.semibold))
                TextField("用自己的话猜猜 \(prompt.derivative) 的意思", text: $migrationAnswer, axis: .vertical)
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("delayed.migration.answer")
                Button("看解释") {
                    var updated = journal
                    var rows = updated.morphology ?? [:]
                    rows[prompt.key] = MorphologyTransferEntry(baseKnown: migrationBaseKnown, previouslySeen: migrationSeen, answer: migrationAnswer, result: "viewed", completedAt: .now)
                    updated.morphology = rows
                    data = updated.encoded()
                    migrationRevealed = true
                }
                    .accessibilityIdentifier("delayed.migration.reveal")
            } else {
                Text(prompt.explanation)
                if !migrationAnswer.isEmpty { Text("你的解释：\(migrationAnswer)") }
                Text("你在看到解释前觉得自己的解释答对了吗？")
                Button("能根据构词解释") { saveMigration("inferred") }
                Button("看解释后才明白") { saveMigration("taught") }
                Button("还不确定") { saveMigration("uncertain") }
            }
            Button("跳过这项") { saveMigration("skipped") }
        }
        .accessibilityIdentifier("delayed.migration")
    }

    private func saveMigration(_ result: String) {
        var updated = journal
        var migration = updated.morphology ?? [:]
        guard let prompt = morphologyPrompt else { return }
        migration[prompt.key] = MorphologyTransferEntry(
            baseKnown: migrationBaseKnown, previouslySeen: migrationSeen, answer: migrationAnswer.isEmpty ? nil : migrationAnswer,
            result: result == "inferred" && (migrationBaseKnown != true || migrationSeen != false) ? "familiar_or_taught" : result, completedAt: .now
        )
        updated.morphology = migration
        data = updated.encoded()
        dismiss()
    }

    private func save(_ result: String, selfReportedCorrect: Bool? = nil) {
        var updated = journal
        guard updated.entries[entryKey]?.completedAt == nil else { return }
        let revisitID = updated.entries[entryKey]?.revisitID ?? UUID()
        if result == "not_recalled" {
            do {
                _ = try CourseReview.revisitWithoutGrade(item.id, attemptID: revisitID, in: context)
                try context.save()
                revisitNotice = true
            } catch { context.rollback(); saveError = true; return }
        }
        let recordedResult = (reopenedAfterExposure || updated.entries[entryKey]?.heardContext == true) && !["skipped", "not_recalled"].contains(result) ? "assisted" : result
        updated.entries[entryKey] = DelayedRecallEntry(completedAt: .now, result: recordedResult,
                                                        answer: answer.isEmpty ? nil : answer,
                                                        firstExposedAt: updated.entries[entryKey]?.firstExposedAt ?? .now,
                                                        answerRevealedAt: updated.entries[entryKey]?.answerRevealedAt,
                                                        selfReportedCorrect: selfReportedCorrect, revisitID: revisitID,
                                                        heardContext: updated.entries[entryKey]?.heardContext)
        data = updated.encoded()
        if let next = words.indices.first(where: { $0 > index && updated.entries[DelayedRecallSchedule.key(day: day, stage: stage, wordID: words[$0].id)]?.completedAt == nil }) {
            index = next
            restoreQuestion()
        }
    }
}

enum DelayedRecallSchedule {
    static func key(day: CourseDay, stage: Int, wordID: String) -> String {
        "\(day.unitID).\(stage).\(wordID)"
    }

    static func baselineKey(day: CourseDay, wordID: String) -> String { "\(day.unitID).\(wordID)" }

    static func eligibleWords(day: CourseDay, lexicon: Lexicon, credited: Set<String>, baseline: [String: Bool] = [:]) -> [Word] {
        day.lessonIDs.compactMap { id in
            guard credited.contains(id), let word = lexicon.word(id: id) else { return nil }
            return word
        }.sorted {
            let leftUnknown = baseline[baselineKey(day: day, wordID: $0.id)] == false
            let rightUnknown = baseline[baselineKey(day: day, wordID: $1.id)] == false
            return leftUnknown && !rightUnknown
        }
    }

    static func completedCount(day: CourseDay, stage: Int, words: [Word],
                               journal: DelayedRecallJournal) -> Int {
        words.filter { journal.entries[key(day: day, stage: stage, wordID: $0.id)]?.completedAt != nil }.count
    }

    static func monthEligibleWords(day: CourseDay, words: [Word], journal: DelayedRecallJournal,
                                   completedAt: Date, now: Date, calendar: Calendar = .current) -> [Word] {
        words.filter { word in
            guard (calendar.dateComponents([.day], from: calendar.startOfDay(for: completedAt),
                                           to: calendar.startOfDay(for: now)).day ?? 0) >= 30 else { return false }
            let weekEntry = journal.entries[key(day: day, stage: 7, wordID: word.id)]
            if let weeklyCompletion = weekEntry?.completedAt {
                guard (calendar.dateComponents([.day], from: calendar.startOfDay(for: weeklyCompletion),
                                               to: calendar.startOfDay(for: now)).day ?? 0) >= 7 else { return false }
            }
            return true
        }
    }

    static func monthSample(day: CourseDay, candidates: [Word], journal: DelayedRecallJournal,
                            completedAt: Date, now: Date, calendar: Calendar = .current) -> [Word] {
        let weeklyDates = candidates.compactMap { journal.entries[key(day: day, stage: 7, wordID: $0.id)]?.completedAt }
        if let latest = weeklyDates.max(), calendar.dateComponents([.day], from: calendar.startOfDay(for: latest),
            to: calendar.startOfDay(for: now)).day ?? 0 < 7 { return [] }
        let ready = monthEligibleWords(day: day, words: candidates, journal: journal, completedAt: completedAt, now: now, calendar: calendar)
        let started = ready.filter { journal.entries[key(day: day, stage: 30, wordID: $0.id)] != nil }
        let remaining = ready.filter { w in !started.contains { $0.id == w.id } }
        let unseen = remaining.filter { journal.entries[key(day: day, stage: 7, wordID: $0.id)] == nil }
        let repeated = remaining.filter { journal.entries[key(day: day, stage: 7, wordID: $0.id)] != nil }
        // A started untested word already occupies one of the two untested slots.
        let startedUnseen = started.filter { journal.entries[key(day: day, stage: 7, wordID: $0.id)] == nil }.count
        let slots = max(0, 2 - startedUnseen)
        return Array((started + Array(unseen.prefix(slots)) + repeated + Array(unseen.dropFirst(slots))).prefix(3))
    }

    static func isExactAcceptedAnswer(_ answer: String, for word: Word) -> Bool {
        word.acceptsMeaning(answer)
    }

    static func hasUnansweredMigration(day: CourseDay, credited: Set<String>, journal: DelayedRecallJournal) -> Bool {
        DelayedRecallJournal.migrationEligible(day: day.id, credited: credited, journal: journal)
    }
}
