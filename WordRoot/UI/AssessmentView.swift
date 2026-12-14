import SwiftData
import SwiftUI

/// A five-minute check every ten days: twelve words and four sentences, then what to relearn.
struct AssessmentView: View {
    /// 0 is the placement check before the first lesson.
    let stage: Int
    let lexicon: Lexicon
    /// Words spread over the whole course, for the placement check.
    var entryPool: [Word] = []

    static let entryCount = 20
    static let confidentShare = 0.8

    /// Every n-th word of the course, so the sample runs from the first day to the last.
    static func entrySample(from course: DailyCourse, lexicon: Lexicon) -> [Word] {
        var seen = Set<String>()
        let words = course.days.flatMap(\.lessonIDs).filter { seen.insert($0).inserted }.compactMap { lexicon.word(id: $0) }
        guard words.count > entryCount else { return words }
        return stride(from: 0, to: words.count, by: words.count / entryCount).prefix(entryCount).map { words[$0] }
    }

    static let wordCount = 12
    static let sentenceCount = 4

    struct Item: Identifiable {
        enum Kind { case listen, produce, sentence }
        let id = UUID()
        let kind: Kind
        let wordID: String?
        let prompt: String
        let audio: (text: String, pronunciation: String?)?
        let options: [String]
        let answer: Int
    }

    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var cards: [ReviewCardRecord]
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var items: [Item]?
    @State private var index = 0
    @State private var picked: Int?
    @State private var wrong: [Item] = []
    @State private var result: StudyJournal.TestResult?

    private var item: Item? { items.flatMap { $0.indices.contains(index) ? $0[index] : nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let result { report(result) } else if let item { question(item) }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 640).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle(stage == 0 ? "入学测" : (stage >= 100 ? "结业测" : "第 \(stage) 天阶段测")).navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .onAppear {
            guard items == nil else { return }
            let built = stage == 0 ? Self.entryItems(entryPool)
                : Self.build(stage: stage, learned: Set(cards.map(\.senseID)), lexicon: lexicon, content: .bundled)
            items = built
            if built.isEmpty { finish() } else { play(built[0]) }
        }
        .onDisappear { if let id = speaker.activeID, id.hasPrefix("test.") { speaker.stop(id: id) } }
    }

    static func entryItems(_ pool: [Word]) -> [Item] {
        guard pool.count >= 4 else { return [] }
        return pool.map { word in
            let others = pool.filter { $0.id != word.id && $0.primaryMeaning != word.primaryMeaning }.shuffled().prefix(3)
            let options = (others.map(\.primaryMeaning) + [word.primaryMeaning]).shuffled()
            return Item(kind: .listen, wordID: word.id, prompt: "「\(word.word)」是什么意思？",
                        audio: (word.word, word.pronunciation), options: options,
                        answer: options.firstIndex(of: word.primaryMeaning) ?? 0)
        }
    }

    static func build(stage: Int, learned: Set<String>, lexicon: Lexicon, content: DailyContent) -> [Item] {
        let pool = learned.compactMap { lexicon.word(id: $0) }.sorted { $0.id < $1.id }
        guard pool.count >= 4 else { return [] }
        let chosen = Array(pool.shuffled().prefix(wordCount))
        var items = chosen.enumerated().map { number, word -> Item in
            let others = pool.filter { $0.id != word.id && $0.primaryMeaning != word.primaryMeaning && $0.word != word.word }
                .shuffled().prefix(3)
            let listening = number.isMultiple(of: 2)
            let options = (others.map { listening ? $0.primaryMeaning : $0.word } + [listening ? word.primaryMeaning : word.word]).shuffled()
            return Item(kind: listening ? .listen : .produce, wordID: word.id,
                        prompt: listening ? "听到的词是什么意思？" : "「\(word.primaryMeaning)」用英语怎么说？",
                        audio: listening ? (word.word, word.pronunciation) : nil,
                        options: options, answer: options.firstIndex(of: listening ? word.primaryMeaning : word.word) ?? 0)
        }
        let drills = content.patterns.values.filter { $0.day <= stage }.flatMap(\.drills)
        for drill in drills.shuffled().prefix(sentenceCount) {
            let others = drills.filter { $0.answer != drill.answer }.shuffled().prefix(2).map(\.answer)
            guard others.count == 2 else { continue }
            let options = (others + [drill.answer]).shuffled()
            items.append(Item(kind: .sentence, wordID: nil, prompt: "「\(drill.prompt)」用英语怎么说？", audio: nil,
                              options: options, answer: options.firstIndex(of: drill.answer) ?? 0))
        }
        return items
    }

    private func question(_ item: Item) -> some View {
        Group {
            Text("第 \(index + 1) 题 · 共 \(items?.count ?? 0) 题").font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
            Text(item.prompt).font(.title2.weight(.semibold)).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("test.prompt")
            if item.audio != nil {
                Button { play(item) } label: { Label("再听一遍", systemImage: "speaker.wave.2.fill").frame(minHeight: 44) }
                    .accessibilityIdentifier("test.replay")
            }
            ForEach(Array(item.options.enumerated()), id: \.offset) { number, option in
                Button { if picked == nil { picked = number } } label: {
                    HStack {
                        Text(option).font(item.kind == .listen ? .body : .system(.body, design: .serif, weight: .semibold))
                            .foregroundStyle(MapStyle.ink).multilineTextAlignment(.leading)
                        Spacer()
                        if picked != nil, number == item.answer {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(MapStyle.accent)
                        } else if picked == number {
                            Image(systemName: "xmark.circle").foregroundStyle(.red)
                        }
                    }
                    .padding(.horizontal, 14).frame(minHeight: 52)
                    .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(MapStyle.line))
                }
                .buttonStyle(.plain).accessibilityIdentifier("test.option\(number)")
            }
            if let picked {
                Button { advance(item, correct: picked == item.answer) } label: {
                    Text(index + 1 < (items?.count ?? 0) ? "下一题" : "看结果").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("test.next")
            }
        }
    }

    private func report(_ result: StudyJournal.TestResult) -> some View {
        Group {
            Label("测完了", systemImage: "checkmark.seal.fill").font(.title2.weight(.bold)).foregroundStyle(MapStyle.ink)
            if stage == 0 {
                Text("抽查的 \(result.wordsTotal) 个词里认识 \(result.wordsCorrect) 个").font(.headline)
                    .accessibilityIdentifier("test.words")
                Text(Double(result.wordsCorrect) >= Double(result.wordsTotal) * Self.confidentShare
                     ? "基础不错。前面的词可以学快一点，把时间多放在句型和开口说上。"
                     : "从第 1 天按顺序学就好，每天的任务都做完。")
                    .foregroundStyle(MapStyle.secondary)
            } else if result.wordsTotal == 0 {
                Text("学过的词还太少，学完几课再来测。").foregroundStyle(MapStyle.secondary)
            } else {
                Text("单词答对 \(result.wordsCorrect) / \(result.wordsTotal)").font(.headline).accessibilityIdentifier("test.words")
                if result.sentencesTotal > 0 {
                    Text("句子答对 \(result.sentencesCorrect) / \(result.sentencesTotal)").font(.headline).accessibilityIdentifier("test.sentences")
                }
                let weak = result.weakWordIDs.compactMap { lexicon.word(id: $0) }
                if weak.isEmpty {
                    Text("这次抽到的词都记住了。").foregroundStyle(MapStyle.secondary)
                } else {
                    Text("这些词已经排进近期复习：").foregroundStyle(MapStyle.secondary)
                    Text(weak.map(\.studyLabel).joined(separator: "、")).font(.system(.body, design: .serif)).foregroundStyle(MapStyle.ink)
                }
            }
            Button { dismiss() } label: { Text("回到今天的任务").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("test.done")
        }
    }

    private func play(_ item: Item) {
        guard let audio = item.audio else { return }
        speaker.toggle(id: "test." + item.id.uuidString, text: audio.text, pronunciation: audio.pronunciation)
    }

    private func advance(_ item: Item, correct: Bool) {
        if let id = speaker.activeID { speaker.stop(id: id) }
        if !correct { wrong.append(item) }
        picked = nil
        index += 1
        if let next = self.item { play(next) } else { finish() }
    }

    private func finish() {
        let all = items ?? []
        let words = all.filter { $0.kind != .sentence }, sentences = all.filter { $0.kind == .sentence }
        let weak = wrong.compactMap(\.wordID)
        let outcome = StudyJournal.TestResult(
            kind: stage == 0 ? "entry" : (stage >= 100 ? "final" : "stage"), day: stage, takenAt: .now,
            wordsCorrect: words.count - weak.count, wordsTotal: words.count,
            sentencesCorrect: sentences.count - wrong.filter { $0.kind == .sentence }.count, sentencesTotal: sentences.count,
            weakWordIDs: weak)
        // A missed word comes back in the next review round.
        for id in weak where stage > 0 { _ = try? CourseReview.grade(id, as: .again, attemptID: UUID(), in: context) }
        try? context.save()
        if !all.isEmpty {
            var journal = StudyJournal.decode(journalData).marking(.now)
            journal.tests.removeAll { $0.day == stage }
            journal.tests.append(outcome)
            journalData = journal.encoded
        }
        result = outcome
    }
}
