import SwiftData
import SwiftUI

/// The level tests and how each went the last time.
struct LevelTestListView: View {
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    let course: LevelTestCourse

    var body: some View {
        let results = StudyJournal.decode(journalData).tests
        List {
            Section {
                ForEach(course.tests) { test in
                    let last = results.first { $0.day == LevelTestCourse.journalDay(of: test) }.map(LevelScore.init)
                    let state = last?.summary ?? "还没测过"
                    NavigationLink(value: CourseView.Route.levelTest(test.level)) {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("\(test.level) 水平测", systemImage: last == nil ? "circle" : (last?.passed == true ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath"))
                                .font(.headline).foregroundStyle(MapStyle.pine)
                            Text(state).font(.subheadline).foregroundStyle(MapStyle.secondary)
                        }
                        .padding(.vertical, 7)
                    }
                    .listRowBackground(MapStyle.surface)
                    .accessibilityIdentifier("level.test.\(test.level)")
                }
            } footer: {
                Text("每套测这一级的词汇、语法、听力和阅读，大约十五分钟，可以重测。这是对本课程内容的自测，不是官方的 CEFR 考试。")
                    .accessibilityIdentifier("level.notice")
            }
        }
        .scrollContentBackground(.hidden)
        .background(MapStyle.page)
        .navigationTitle("水平测")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One level test: words, grammar gaps, a talk that is heard and a passage that is read, one question a screen.
struct LevelTestView: View {
    let test: LevelTest
    let lexicon: Lexicon
    let stage2: Stage2Course

    static let wordCount = 20
    static let wordOptions = 4
    static let talkID = "level.talk"

    enum Part: String {
        case words = "词汇"
        case grammar = "语法"
        case listening = "听力"
        case reading = "阅读"
    }

    struct Item: Identifiable {
        let id = UUID()
        let part: Part
        let prompt: String
        let options: [String]
        let answer: Int
        /// Shown once the question is answered: the whole sentence of a gap, in Chinese.
        var note: String?
        var wordID: String?
        /// A word that is heard and not shown.
        var audio: (text: String, pronunciation: String?)?
        /// The grammar lesson of a gap.
        var lesson: Int?
    }

    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var items: [Item]?
    @State private var index = 0
    @State private var picked: Int?
    @State private var wrong: [Item] = []
    @State private var result: StudyJournal.TestResult?
    /// Missed words that were already being reviewed, and so came back into review.
    @State private var requeued = 0
    @State private var audioFailed = false

    private var item: Item? { items.flatMap { $0.indices.contains(index) ? $0[index] : nil } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Color.clear.frame(height: 0).id("top")
                    if let result { report(result) } else if let item { question(item) } else { intro }
                }
                .padding(.horizontal, 24).padding(.vertical, 18)
                .frame(maxWidth: 640).frame(maxWidth: .infinity, alignment: .leading)
            }
            // A new question starts at its top. The passage stays put between its questions: the next one is shown instead.
            .onChange(of: index) { old, new in
                let sameText = items.map { $0.indices.contains(old) && $0.indices.contains(new) && $0[old].part == .reading && $0[new].part == .reading } ?? false
                proxy.scrollTo(sameText ? "prompt" : "top", anchor: .top)
            }
            .onChange(of: result) { proxy.scrollTo("top", anchor: .top) }
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle("\(test.level) 水平测").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .onDisappear { if let id = speaker.activeID, id.hasPrefix("level.") { speaker.stop(id: id) } }
    }

    /// The questions of one sitting. The words are drawn anew each time; the rest comes from the file in its order.
    static func items(for test: LevelTest, lexicon: Lexicon, stage2: Stage2Course) -> [Item] {
        wordItems(level: test.level, lexicon: lexicon, stage2: stage2)
            + test.grammar.map { Item(part: .grammar, prompt: $0.text, options: $0.options, answer: $0.answer, note: $0.translation, lesson: $0.lesson) }
            + test.listening.questions.map { Item(part: .listening, prompt: $0.question, options: $0.options, answer: $0.answer) }
            + test.reading.questions.map { Item(part: .reading, prompt: $0.question, options: $0.options, answer: $0.answer) }
    }

    /// Twenty words of the level's part of the second stage: the first half is heard, the second half is asked for.
    static func wordItems(level: String, lexicon: Lexicon, stage2: Stage2Course) -> [Item] {
        let pool = (stage2.parts.first { $0.shortTitle == level }?.lessons ?? []).flatMap { $0.words(in: lexicon) }
        guard pool.count >= wordOptions else { return [] }
        return pool.shuffled().prefix(wordCount).enumerated().map { number, word in
            let heard = number < wordCount / 2
            let right = heard ? word.primaryMeaning : word.word
            // The other options are words of the same level that could not be the answer as well.
            let options = pool.shuffled().reduce(into: [right]) { options, other in
                let label = heard ? other.primaryMeaning : other.word
                if options.count < wordOptions, other.word != word.word, !options.contains(label), !meaningsOverlap(word, other) {
                    options.append(label)
                }
            }.shuffled()
            return Item(part: .words, prompt: heard ? "听到的词是什么意思？" : "「\(word.primaryMeaning)」用英语怎么说？",
                        options: options, answer: options.firstIndex(of: right) ?? 0, wordID: word.id,
                        audio: heard ? (word.word, word.pronunciation) : nil)
        }
    }

    /// Two words that share a sense, or two characters in a row of one ("完全地" and "完全的"),
    /// could both be the answer to a question about either. "calm" is 冷静的 and also 平静的, which is "peaceful".
    static func meaningsOverlap(_ one: Word, _ other: Word) -> Bool {
        func pieces(_ word: Word) -> Set<String> {
            var found: Set<String> = []
            for sense in word.meaning.components(separatedBy: CharacterSet(charactersIn: "；;，,、")) {
                let characters = sense.filter { $0 != "的" && $0 != "地" && !$0.isWhitespace }.map(String.init)
                if characters.count == 1 { found.insert(characters[0]) }
                for index in characters.indices.dropLast() { found.insert(characters[index] + characters[index + 1]) }
            }
            return found
        }
        return !pieces(one).isDisjoint(with: pieces(other))
    }

    private var intro: some View {
        Group {
            Text("\(test.level) 水平测").font(.system(.title, design: .serif, weight: .bold)).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("level.title")
            Text("大约十五分钟，一题一页：\(Self.wordCount) 个词、\(test.grammar.count) 道语法填空、听一段话答 \(test.listening.questions.count) 题、读一篇短文答 \(test.reading.questions.count) 题。")
                .font(.body).foregroundStyle(MapStyle.ink)
            Text("词是从第二阶段 \(test.level) 词汇里现抽的，每次不一样。填空的句子、听的那段话和读的短文，课里都没有出现过。")
                .font(.subheadline).foregroundStyle(MapStyle.secondary)
            Text("达标线：总分七成以上，而且每一项都过半。").font(.subheadline).foregroundStyle(MapStyle.secondary)
            Text("这是对本课程 \(test.level) 内容的自测，不是官方的 CEFR 考试。").font(.footnote).foregroundStyle(MapStyle.secondary)
                .accessibilityIdentifier("level.notice")
            Button(action: start) { Text("开始").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("level.start")
        }
    }

    private func question(_ item: Item) -> some View {
        Group {
            Text("\(item.part.rawValue) · 第 \(index + 1) 题 · 共 \(items?.count ?? 0) 题")
                .font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                .accessibilityIdentifier("level.progress")
            if item.part == .listening { talk }
            if item.part == .reading { passage }
            if item.part == .grammar {
                Text("选出填在空里的说法：").font(.subheadline).foregroundStyle(MapStyle.secondary)
            }
            Text(item.prompt)
                .font(item.part == .words ? .title2.weight(.semibold) : .system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("level.prompt")
                .id("prompt")
            if item.audio != nil {
                Button { play(item) } label: { Label("再听一遍", systemImage: "speaker.wave.2.fill").frame(minHeight: 44) }
                    .accessibilityIdentifier("level.replay")
            }
            if audioFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote).foregroundStyle(MapStyle.secondary) }
            ForEach(Array(item.options.enumerated()), id: \.offset) { number, option in
                Button { if picked == nil { picked = number } } label: {
                    HStack {
                        Text(option).font(item.audio != nil ? .body : .system(.body, design: .serif, weight: .semibold))
                            .foregroundStyle(MapStyle.ink).multilineTextAlignment(.leading)
                        Spacer()
                        if picked != nil, number == item.answer {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(MapStyle.accent)
                        } else if picked == number {
                            Image(systemName: "xmark.circle").foregroundStyle(.red)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 52)
                    .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(MapStyle.line))
                }
                .buttonStyle(.plain)
                // The marks are for the eye. VoiceOver is told the same.
                .accessibilityAddTraits(picked == number ? .isSelected : [])
                .accessibilityValue(picked == nil ? "" : (number == item.answer ? "正确答案" : (picked == number ? "选错了" : "")))
                .accessibilityIdentifier("level.option\(number)")
            }
            if let picked {
                if let note = item.note {
                    Text(note).font(.subheadline).foregroundStyle(MapStyle.secondary).accessibilityIdentifier("level.note")
                }
                Button { advance(item, correct: picked == item.answer) } label: {
                    Text(index + 1 < (items?.count ?? 0) ? "下一题" : "看结果").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("level.next")
            }
        }
    }

    /// The talk is heard as often as the learner likes. Its text is never shown.
    private var talk: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("听一段\(test.listening.kind)，回答 \(test.listening.questions.count) 个问题。没有原文，可以多听几遍。")
                .font(.subheadline).foregroundStyle(MapStyle.secondary)
            Button {
                audioFailed = !speaker.toggle(id: Self.talkID, dialogue: test.listening.sentences.map(\.text))
            } label: {
                Label { Text(speaker.activeID == Self.talkID ? "停止" : "听一遍") } icon: {
                    SoundIcon(id: Self.talkID, idle: "play.fill", active: "stop.fill")
                }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent).tint(MapStyle.accent)
            .soundState(of: Self.talkID).accessibilityIdentifier("level.play")
            .prepares(test.listening.sentences.map(\.text))
        }
    }

    private var passage: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(test.reading.title).font(.system(.title3, design: .serif, weight: .bold)).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("level.reading.title")
            Text(test.reading.sentences.map(\.text).joined(separator: " "))
                .font(.system(.body, design: .serif)).lineSpacing(5).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("level.reading.text")
            Divider()
        }
    }

    private func report(_ result: StudyJournal.TestResult) -> some View {
        let score = LevelScore(result)
        let lessons = (result.weakLessons ?? []).map(String.init).joined(separator: "、")
        return Group {
            Label(score.passed ? "达标" : "还没达标", systemImage: score.passed ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath")
                .font(.title2.weight(.bold)).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("level.verdict")
            Text("答对 \(score.correct) / \(score.total) 题").font(.headline).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("level.total")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(score.parts) { part in
                    Text("\(part.name) \(part.correct) / \(part.total)").font(.body).foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("level.part.\(part.name)")
                }
            }
            Text(score.passed ? "\(test.level) 的内容掌握得不错。" : "达标线是总分七成以上，而且每一项都过半。下面几项再学一学，过几天重测。")
                .foregroundStyle(MapStyle.secondary)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(score.weak) { part in
                    Text(Self.advice(for: part.name, level: test.level)).foregroundStyle(MapStyle.ink)
                }
                if !lessons.isEmpty {
                    Text("答错的语法题出自语法第 \(lessons) 课。").foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("level.lessons")
                }
                if requeued > 0 {
                    Text("答错的词里有 \(requeued) 个是学过的，已经排进近期复习。").foregroundStyle(MapStyle.ink)
                }
            }
            Text("这是对本课程 \(test.level) 内容的自测，不是官方的 CEFR 考试。").font(.footnote).foregroundStyle(MapStyle.secondary)
            Button { dismiss() } label: { Text("回到水平测").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("level.done")
        }
    }

    /// Where to go to work on a part that fell short.
    static func advice(for part: String, level: String) -> String {
        switch part {
        case Part.words.rawValue: return "词汇：回「第二阶段 · 常用词」，把 \(level) 词汇再过一遍。"
        case Part.grammar.rawValue: return "语法：回「语法」，重学答错的那几课。"
        case Part.listening.rawValue: return "听力：回「听一听，写一写」，多听几段 \(level) 的内容。"
        default: return "阅读：回「读一读，说一说」，再读几篇 \(level) 的短文。"
        }
    }

    private func start() {
        let built = Self.items(for: test, lexicon: lexicon, stage2: stage2)
        items = built
        if let first = built.first { play(first) }
    }

    private func play(_ item: Item) {
        guard let audio = item.audio else { return }
        let id = "level." + item.id.uuidString
        // "再听一遍" while the word is still being said starts it again; a toggle would only stop it.
        if speaker.activeID == id { speaker.stop(id: id) }
        audioFailed = !speaker.toggle(id: id, text: audio.text, pronunciation: audio.pronunciation)
    }

    private func advance(_ item: Item, correct: Bool) {
        // The talk goes on over its questions. Anything else stops with its question.
        let next = items.flatMap { $0.indices.contains(index + 1) ? $0[index + 1] : nil }
        if let id = speaker.activeID, !(id == Self.talkID && next?.part == .listening) { speaker.stop(id: id) }
        if !correct { wrong.append(item) }
        picked = nil
        audioFailed = false
        index += 1
        if let next { play(next) } else { finish() }
    }

    /// Whether the word has a review card. Grading makes a card where there is none,
    /// so a word the learner never studied must not be graded.
    private func isStudied(_ wordID: String) -> Bool {
        let key = WordSense.canonical(wordID) + ":" + LearningAbility.meaningRecall.rawValue
        var query = FetchDescriptor<ReviewCardRecord>(predicate: #Predicate { $0.id == key })
        query.fetchLimit = 1
        return ((try? context.fetchCount(query)) ?? 0) > 0
    }

    private func finish() {
        let all = items ?? []
        func total(_ part: Part) -> Int { all.filter { $0.part == part }.count }
        func right(_ part: Part) -> Int { total(part) - wrong.filter { $0.part == part }.count }
        let missed = wrong.compactMap(\.wordID)
        let outcome = StudyJournal.TestResult(
            kind: LevelTestCourse.kind, day: LevelTestCourse.journalDay(of: test), takenAt: .now,
            wordsCorrect: right(.words), wordsTotal: total(.words),
            sentencesCorrect: right(.grammar), sentencesTotal: total(.grammar),
            weakWordIDs: missed,
            listeningCorrect: right(.listening), listeningTotal: total(.listening),
            readingCorrect: right(.reading), readingTotal: total(.reading),
            weakLessons: Array(Set(wrong.compactMap(\.lesson))).sorted())
        // A missed word comes back in the next review round when the learner has studied it.
        let again = missed.filter(isStudied)
        for id in again { _ = try? CourseReview.grade(id, as: .again, attemptID: UUID(), in: context) }
        try? context.save()
        requeued = again.count
        var journal = StudyJournal.decode(journalData).marking(.now)
        journal.tests.removeAll { $0.day == outcome.day }
        journal.tests.append(outcome)
        journalData = journal.encoded
        result = outcome
    }
}
