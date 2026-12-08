import SwiftData
import SwiftUI

private enum ListeningAnswer: String, CaseIterable, Identifiable {
    case meaning = "选意思"
    case spelling = "选单词"
    var id: Self { self }
    func label(_ word: Word) -> String { self == .spelling ? word.word : word.meaning }
}

struct MemoryCardsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @State private var reviewingAnswer = false
    @State private var mode: ListeningAnswer = .meaning
    @State private var queue: [ListeningQuestion]
    @State private var index = 0
    @State private var chosen: String?
    @State private var nextDue: Date?
    @State private var heard = false
    @State private var recallAnswer = ""
    @State private var showChoices = false
    @State private var usedHint = false
    @State private var unsure = false
    @State private var playbackFailed = false
    @State private var missed: Set<String> = []
    @State private var saveFailed = false
    @State private var ready = false
    @State private var loadFailed = false
    private let practiceKey: String?
    private let lexicon: Lexicon
    private var originalQuestions: [ListeningQuestion] { queue.filter { $0.retryDate == nil } }
    private var usesFreeRecall: Bool { mode == .meaning && (familyName != nil || practiceKey == FamilyPracticeProgress.homeReviewKey) }
    private let familyName: String?

    private let finishTitle: String
    private let onFinish: (() -> Void)?

    init(words: [Word], lexicon: Lexicon, family: WordFamily? = nil,
         isHomeReview: Bool = false, finishTitle: String = "完成", onFinish: (() -> Void)? = nil) {
        self.finishTitle = finishTitle
        self.onFinish = onFinish
        var seen: Set<String> = []
        let targets = words.filter { seen.insert($0.id).inserted }
        let all = lexicon.families.flatMap(\.words) + Array(lexicon.basicWords.values)
        let sameSound = Dictionary(grouping: all, by: Self.soundKey)
        let allShuffled = all.shuffled()
        let questions = targets.map { word in
            let neighbors = lexicon.entry(id: word.id)?.family.words ?? []
            let pool = family.map { targets.shuffled() + $0.words.shuffled() } ?? ((neighbors + targets).shuffled() + allShuffled)
            let sound = Self.soundKey(word)
            var sounds: Set<String> = [sound]
            var spellings: Set<String> = [word.word.lowercased()]
            var meanings = Set((sameSound[sound] ?? [word]).flatMap { Self.aliases($0) })
            var options = [word]
            for other in pool {
                let spelling = other.word.lowercased()
                let candidateSound = Self.soundKey(other)
                let senses = Self.aliases(other)
                guard !spellings.contains(spelling), !sounds.contains(candidateSound), meanings.isDisjoint(with: senses) else { continue }
                options.append(other)
                spellings.insert(spelling)
                sounds.insert(candidateSound)
                meanings.formUnion(senses)
                if options.count == 4 { break }
            }
            return ListeningQuestion(wordID: word.id, options: options.map(\.id).shuffled())
        }
        self.lexicon = lexicon
        practiceKey = isHomeReview
            ? FamilyPracticeProgress.homeReviewKey
            : family.map { FamilyPracticeProgress.key(familyID: $0.id, targets: targets.map(\.id)) }
        familyName = family?.root
        _queue = State(initialValue: questions)
    }

    private static func soundKey(_ word: Word) -> String {
        (word.pronunciation ?? word.word).precomposedStringWithCanonicalMapping
            .filter { !"ˈˌ. ".contains($0) }.replacingOccurrences(of: "ɡ", with: "g")
    }

    private static func aliases(_ word: Word) -> Set<String> {
        let parts = ([word.meaning] + word.acceptedAnswers + (word.otherMeanings ?? [])).flatMap { $0.components(separatedBy: CharacterSet(charactersIn: "；，、/;,")) }
        return Set(parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
    }

    private var question: ListeningQuestion? { queue.indices.contains(index) ? queue[index] : nil }
    private var feedbackPrefix: String {
        if unsure { return "这次先看解释。 " }
        if chosen == question?.wordID { return "记得很清楚。 " }
        return "再记一下。 "
    }

    private var autoAdvanceID: UUID? {
        guard let question, question.retryDate.map({ $0 > .now }) ?? true,
              nextDue != nil, chosen == question.wordID, !reviewingAnswer,
              scenePhase == .active, !voiceOver, !switchControl, speaker.activeID == nil else { return nil }
        return question.id
    }

    var body: some View {
        let automaticQuestion = ready ? question : nil
        let answeredID = autoAdvanceID
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !ready {
                    if loadFailed {
                        Text("这轮练习的进度暂时读不出来。")
                        Button("重新读取") { resume() }
                    } else {
                        ProgressView()
                    }
                } else if let q = question, let word = lexicon.word(id: q.wordID) {
                    if let familyName { Text("\(familyName) 词族").font(.headline).accessibilityIdentifier("cards.family") }
                    Text("第 \(index + 1) 张 · 共 \(queue.count) 张").font(.subheadline).foregroundStyle(MapStyle.secondary)
                    VStack(alignment: .leading, spacing: 13) {
                        if let retry = q.retryDate {
                            Text(retry <= .now ? "上次没记住的词，再想一次" : "刚才那张，再想一次")
                                .font(.subheadline).foregroundStyle(MapStyle.secondary)
                        }
                        Text(mode == .spelling ? "听到的是哪个单词？" : "听到的词是什么意思？")
                            .font(.title2.bold()).accessibilityIdentifier("cards.prompt")
                        Button { play(q) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "speaker.wave.2.fill").font(.title2)
                                Text("再听这个词").font(.headline)
                                Spacer()
                                Image(systemName: "arrow.clockwise").foregroundStyle(MapStyle.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                            .padding(.horizontal, 16)
                            .background(MapStyle.tintSurface, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain).foregroundStyle(MapStyle.pine).accessibilityIdentifier("cards.listen")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("cards.question")
                    if playbackFailed { Text("这次没播出声音，请点「再听这个词」。").font(.subheadline) }
                    if heard || nextDue != nil {
                        if nextDue == nil {
                            if usesFreeRecall {
                                TextField("先想想它是什么意思", text: $recallAnswer)
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier("cards.recallAnswer")
                                Button("检查我的回答") { submitRecall(recallAnswer, for: q) }
                                    .disabled(recallAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    .accessibilityIdentifier("cards.recallSubmit")
                                Button(unsure ? "收起选项" : "给我选项") {
                                    unsure.toggle()
                                    showChoices = unsure
                                    usedHint = true
                                }.accessibilityIdentifier("cards.showChoices")
                                if unsure {
                                    Button("我不确定") { submitUncertain(for: q) }
                                        .accessibilityIdentifier("cards.uncertain")
                                } else {
                                    Button("我想不起来") { submitUnknown(for: q) }
                                        .accessibilityIdentifier("cards.skip")
                                }
                            }
                            if !usesFreeRecall || showChoices {
                                HStack(spacing: 10) { answerModes }
                                ForEach(q.options.compactMap { lexicon.word(id: $0) }) { option in
                                    choice(option, for: q, mode: mode)
                                }
                            }
                        } else {
                            HStack {
                                Text(feedbackPrefix + word.word + " · " + word.meaning)
                                    .font(.headline).accessibilityIdentifier("cards.feedback")
                                Spacer()
                                if answeredID != nil {
                                    Button("再看一下") { reviewingAnswer = true }
                                        .font(.subheadline).frame(minHeight: 44)
                                        .accessibilityIdentifier("cards.hold")
                                }
                            }
                        }
                        if let date = nextDue {
                            WordPronunciationRow(word: word, prefix: "cards.answer", audioID: "cards.answer." + q.wordID)
                                .simultaneousGesture(TapGesture().onEnded { reviewingAnswer = true })
                            if chosen != q.wordID, let parts = word.parts, parts.count > 1 {
                                Text(parts.map { "\($0.text)（\($0.meaning)）" }.joined(separator: " + "))
                                    .font(.headline).foregroundStyle(MapStyle.pine)
                                    .accessibilityIdentifier("cards.wordParts")
                            }
                            Text(word.combined ?? word.plainCue ?? word.memoryCue).accessibilityIdentifier("cards.clue")
                            if chosen != q.wordID, (word.parts?.count ?? 0) < 2 {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(word.example).font(.body).accessibilityIdentifier("cards.example")
                                        SpeechButton(id: "cards.example." + word.id, text: word.example,
                                                     label: "听例句", identifier: "cards.exampleAudio")
                                            .labelStyle(.iconOnly)
                                    }
                                    Text(word.translation).font(.subheadline).foregroundStyle(MapStyle.secondary)
                                        .accessibilityIdentifier("cards.exampleTranslation")
                                }
                            }
                            if let chosen, chosen != q.wordID, let other = lexicon.word(id: chosen) {
                                HStack(spacing: 5) {
                                    Text("刚才选的是 \(other.word) · \(other.meaning)")
                                        .font(.subheadline).accessibilityIdentifier("cards.comparison")
                                    SpeechButton(id: "cards.wrong." + other.id, text: other.word, pronunciation: other.pronunciation,
                                                 label: "听 " + other.word, identifier: "cards.wrongAudio")
                                        .labelStyle(.iconOnly)
                                }
                            }
                            Text("下次复习 · " + nextRecallDescription(date)).font(.subheadline)
                                .foregroundStyle(MapStyle.secondary).accessibilityIdentifier("cards.nextDate")
                        } else if !usesFreeRecall {
                            Button("想不起来") { submit(nil, for: q) }.frame(minHeight: 44)
                                .accessibilityIdentifier("cards.unknown")
                        }
                        if saveFailed { Text("这次选择还没存好，请再点一次。").foregroundStyle(.red) }
                    }
                } else {
                    Image(systemName: "rectangle.stack.badge.checkmark").font(.largeTitle).foregroundStyle(MapStyle.pine)
                    Text("这一轮练完了").font(.title.bold()).accessibilityIdentifier("cards.done")
                    let originals = originalQuestions
                    Text("共练了 \(originals.count) 个用法，第一次就选对了 \(originals.count - missed.count) 个。")
                    if !missed.isEmpty {
                        Text("这次再记一下").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(originals.filter { missed.contains($0.wordID) }) { item in
                            if let word = lexicon.word(id: item.wordID) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(word.word) · \(word.meaning)").font(.headline)
                                        .accessibilityIdentifier("cards.missed." + word.id)
                                    HStack(spacing: 6) {
                                        if let ipa = word.pronunciation { Text(verbatim: "/\(ipa)/").foregroundStyle(MapStyle.secondary) }
                                        SpeechButton(id: "cards.recap." + word.id, text: word.word, pronunciation: word.pronunciation,
                                                     label: "听 " + word.word, identifier: "cards.missed." + word.id + ".audio")
                                    }
                                }
                            }
                        }
                    }
                    Text("这些词到期时，会出现在课程首页。")
                }
            }.frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity).padding(20)
        }
        .id(question?.id)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let q = question, nextDue != nil {
                footerButton(index + 1 == queue.count ? "看本轮小结" : "下一张", id: "cards.next") {
                    advance(from: q.id)
                }
            } else if ready, question == nil {
                footerButton(finishTitle, id: "cards.close") {
                    if let onFinish { onFinish() } else { dismiss() }
                }
            }
        }
        .background(MapStyle.page.ignoresSafeArea()).foregroundStyle(MapStyle.ink)
        .navigationTitle("听音卡片").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .onAppear { if !ready { resume() } }
        .task(id: automaticQuestion?.id) {
            guard let automaticQuestion, !Task.isCancelled, nextDue == nil else { return }
            play(automaticQuestion)
        }
        .task(id: answeredID) {
            guard let answeredID else { return }
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            guard !Task.isCancelled, autoAdvanceID == answeredID else { return }
            advance(from: answeredID)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, nextDue != nil { reviewingAnswer = true }
        }
        .onChange(of: speaker.lastCompletedID) { _, id in
            if let id, id == question?.audioID { heard = true }
        }
        .onDisappear { stop() }
    }

    private func footerButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderedProminent).tint(MapStyle.accent).foregroundStyle(MapStyle.onAccent)
        .accessibilityIdentifier(id)
        .padding(.horizontal, 16).padding(.vertical, 6).background(MapStyle.page)
    }

    @ViewBuilder private var answerModes: some View {
        ForEach(ListeningAnswer.allCases) { option in
            Button {
                guard mode != option else { return }
                mode = option
            } label: {
                Label(option == .meaning ? "选中文意思" : "选英文单词",
                      systemImage: mode == option ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline).frame(minHeight: 44)
            }
                .buttonStyle(.plain).foregroundStyle(MapStyle.pine)
                .accessibilityAddTraits(mode == option ? .isSelected : [])
                .accessibilityIdentifier(option == .meaning ? "cards.mode.meaning" : "cards.mode.spelling")
        }
    }

    private func choice(_ option: Word, for q: ListeningQuestion, mode: ListeningAnswer) -> some View {
        Button { submit(option, for: q) } label: {
            HStack {
                Text(mode.label(option)).font(.body.weight(.medium))
                Spacer(minLength: 8)
                Image(systemName: "circle").accessibilityHidden(true)
            }
            .foregroundStyle(MapStyle.ink).padding(.horizontal, 15).frame(minHeight: 60)
            .background(MapStyle.surface)
            .overlay(alignment: .bottom) { Rectangle().fill(MapStyle.line).frame(height: 0.75) }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(mode.label(option)).accessibilityIdentifier("cards.choice." + option.id)
    }

    private func resume() {
        do {
            if let practiceKey, let saved = try FamilyPracticeRecord.fetch(practiceKey, in: context),
               let progress = try saved.progress(in: lexicon) {
                queue = progress.questions
                index = progress.nextIndex
                missed = progress.missed
                mode = progress.spelling ? .spelling : .meaning
            }
            loadFailed = false
            ready = true
        } catch { loadFailed = true }
    }

    private func saveProgress(questions: [ListeningQuestion], missed: Set<String>) throws {
        guard let practiceKey else { return }
        let saved = try FamilyPracticeRecord.fetch(practiceKey, in: context)
        guard index + 1 < questions.count else {
            if let saved { context.delete(saved) }
            return
        }
        let progress = FamilyPracticeProgress(questions: questions, nextIndex: index + 1,
                                              missed: missed, spelling: mode == .spelling)
        let payload = try JSONEncoder().encode(progress)
        if let saved { saved.payload = payload }
        else { context.insert(FamilyPracticeRecord(key: practiceKey, payload: payload)) }
    }

    private func play(_ q: ListeningQuestion) {
        guard let word = lexicon.word(id: q.wordID) else { return }
        if nextDue != nil { reviewingAnswer = true }
        if speaker.activeID == q.audioID { speaker.stop(id: q.audioID) }
        LessonPlaybackTrace.note("question \(q.audioID) \(q.wordID)")
        playbackFailed = !speaker.toggle(id: q.audioID, text: word.word, pronunciation: word.pronunciation)
    }

    private func submit(_ option: Word?, for q: ListeningQuestion) {
        guard heard, nextDue == nil, question?.id == q.id else { return }
        let correct = option?.id == q.wordID
        let answer = option.map { mode.label($0) } ?? "想不起来"
        persistAnswer(correct: correct, answer: answer, q: q, independent: false)
    }

    private func submitRecall(_ rawAnswer: String, for q: ListeningQuestion) {
        guard heard, nextDue == nil, question?.id == q.id,
              let word = lexicon.word(id: q.wordID) else { return }
        let answer = rawAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        let acceptable = [word.meaning] + word.acceptedAnswers + (word.otherMeanings ?? [])
        let normalized = answer.lowercased().filter { $0.isLetter || $0.isNumber }
        let correct = acceptable.contains {
            $0.lowercased().filter { $0.isLetter || $0.isNumber } == normalized
        }
        persistAnswer(correct: correct, answer: answer, q: q, independent: !usedHint)
    }

    private func submitUnknown(for q: ListeningQuestion) {
        persistAnswer(correct: false, answer: "想不起来", q: q, independent: false)
    }

    private func submitUncertain(for q: ListeningQuestion) {
        unsure = true
        // Keep this as an ungraded self-report. Showing the answer is feedback, not a wrong response.
        chosen = nil
        nextDue = q.retryDate ?? .now
    }

    private func persistAnswer(correct: Bool, answer: String, q: ListeningQuestion, independent: Bool) {
        do {
            let date: Date
            if let original = q.retryDate { date = original }
            else { date = try CourseReview.grade(q.wordID, as: correct && independent ? .good : .again, attemptID: q.id, in: context) }
            let assisted = q.retryDate != nil
            let assistedAnswer = usedHint || assisted
            let result = AnswerEvaluation(outcome: correct ? .correct : .incorrect, normalizedAnswer: answer,
                                          usedAssistance: assistedAnswer,
                                          isIndependentEvidence: independent && !assistedAnswer)
            let ability: LearningAbility = independent ? .meaningRecall : .choiceRecognition
            context.insert(LearningAttemptRecord(reviewAttemptID: q.id, senseID: q.wordID, ability: ability,
                                                firstAnswer: answer, evaluation: result, wasShownAnswer: assistedAnswer))
            var updatedQueue = queue
            var updatedMissed = missed
            if !correct && !assisted {
                updatedMissed.insert(q.wordID)
                let retry = ListeningQuestion(wordID: q.wordID, options: q.options.shuffled(), retryDate: date)
                updatedQueue.insert(retry, at: min(updatedQueue.count, index + 3))
            }
            // The answer, FSRS grade and the next unanswered card survive or roll back together.
            try saveProgress(questions: updatedQueue, missed: updatedMissed)
            try context.save()
            queue = updatedQueue
            missed = updatedMissed
            saveFailed = false
            reviewingAnswer = false
            chosen = option?.id
            nextDue = date
            recallAnswer = ""
        } catch {
            context.rollback()
            saveFailed = true
        }
    }

    private func advance(from id: UUID) {
        guard question?.id == id, nextDue != nil else { return }
        stop()
        reviewingAnswer = false
        heard = false; playbackFailed = false; chosen = nil; nextDue = nil; saveFailed = false
        recallAnswer = ""; showChoices = false; usedHint = false
        index += 1
    }

    private func stop() {
        if let id = speaker.activeID, id.hasPrefix("cards.") { speaker.stop(id: id) }
    }
}

struct MemoryCardsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let words: [Word]
    let lexicon: Lexicon
    var family: WordFamily? = nil
    var isHomeReview = false

    var body: some View {
        NavigationStack {
            MemoryCardsView(words: words, lexicon: lexicon, family: family, isHomeReview: isHomeReview, onFinish: { dismiss() })
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() }.accessibilityIdentifier("cards.dismiss") } }
        }
    }
}
