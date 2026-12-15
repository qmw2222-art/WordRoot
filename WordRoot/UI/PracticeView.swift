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
    @State private var feedbackVisible = false
    @State private var recordedAnswer: String?
    @State private var firstSubmitted: String?
    @State private var feedbackKind: String?
    @State private var pendingRecall = false
    @State private var showStructureHint = false
    @State private var usedStructureHint = false
    @State private var usedChoiceHint = false
    @State private var answerCorrect: Bool?
    @State private var assistedFeedback = false
    @State private var choiceFeedback = false
    @State private var playbackFailed = false
    @State private var missed: Set<String> = []
    @State private var saveFailed = false
    @State private var ready = false
    @State private var loadFailed = false
    private let practiceKey: String?
    private let lexicon: Lexicon
    private var originalQuestions: [ListeningQuestion] { queue.filter { $0.retryDate == nil } }
    private var usesFreeRecall: Bool {
        mode == .meaning
    }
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
        Set((meaningAnswers(word) + (word.otherMeanings ?? [])).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
    }

    private static func meaningAnswers(_ word: Word) -> [String] {
        word.meaningAliases
    }

    private var question: ListeningQuestion? { queue.indices.contains(index) ? queue[index] : nil }
    private var feedbackPrefix: String {
        if feedbackKind == "otherSense" { return "你听出了另一个意思。下面的例句用的是本卡的意思。 " }
        if feedbackKind == "selfMatched" { return "已按你的自评记为想对了。 " }
        if feedbackKind == "revised" { return "订正后答对了，下次复习会来得早一些。 " }
        if unsure { return "你这次选择了不确定，已安排近期复习。 " }
        guard let answerCorrect else { return "" }
        if !answerCorrect { return "这次没答对，再记一下。 " }
        if assistedFeedback { return "提示后想起来了。 " }
        if choiceFeedback { return "选项辨认正确。 " }
        return "独立回忆正确。 "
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
                            HStack(spacing: 10) { answerModes }
                            if usesFreeRecall && lexicon.needsMeaningContext(word) {
                                SpeechButton(id: "cards.context." + q.wordID, text: word.example,
                                             label: "听一句话，分清这个词在这里的意思", identifier: "cards.meaningContext",
                                             onPlay: {
                                                 usedHint = true
                                                 persistCurrentProgress()
                                             })
                            }
                            if usesFreeRecall {
                                TextField("先想想它是什么意思", text: $recallAnswer)
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier("cards.recallAnswer")
                                    .onChange(of: recallAnswer) { _, _ in
                                        if pendingRecall && nextDue == nil { pendingRecall = false }
                                    }
                                if pendingRecall {
                                    // Think first, then see the answer and judge it yourself.
                                    Text("答案：" + word.meaning).font(.title3.bold())
                                        .accessibilityIdentifier("cards.revealedAnswer")
                                    Text("对照一下：你刚才想的是这个意思吗？")
                                        .font(.subheadline).foregroundStyle(MapStyle.secondary)
                                    Button("我想对了") {
                                        submitUncertain(for: q, answer: recallAnswer, kind: "selfMatched")
                                    }.buttonStyle(.borderedProminent).tint(MapStyle.accent).foregroundStyle(MapStyle.onAccent)
                                        .accessibilityIdentifier("cards.selfMatched")
                                    Button("没想对") {
                                        pendingRecall = false
                                        submitUnknown(for: q, answer: recallAnswer)
                                    }.buttonStyle(.bordered).accessibilityIdentifier("cards.recallWrong")
                                } else {
                                    Button("检查我的回答") { submitRecall(recallAnswer, for: q) }
                                        .disabled(recallAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                        .accessibilityIdentifier("cards.recallSubmit")
                                    Button("想好了，看答案") { revealAnswer(for: q) }
                                        .accessibilityIdentifier("cards.reveal")
                                    Button(showChoices ? "收起选项" : "给我选项") {
                                        showChoices.toggle()
                                        usedHint = true
                                        usedChoiceHint = true
                                        persistCurrentProgress()
                                    }.accessibilityIdentifier("cards.showChoices")
                                    Button(showStructureHint ? "收起拼写提示" : "看拼写 / 构词提示") {
                                        showStructureHint.toggle()
                                        usedHint = true
                                        usedStructureHint = true
                                        persistCurrentProgress()
                                    }.accessibilityIdentifier("cards.structureHint")
                                }
                                if showStructureHint {
                                    Text(word.word).font(.title3.bold()).accessibilityIdentifier("cards.spellingHint")
                                    if let parts = word.parts, !parts.isEmpty {
                                        Text(parts.map { "\($0.text)（\($0.meaning)）" }.joined(separator: " + "))
                                            .font(.headline).foregroundStyle(MapStyle.pine)
                                            .accessibilityIdentifier("cards.structureHint.parts")
                                    }
                                }
                                if !pendingRecall {
                                    Button("我不确定") { submitUncertain(for: q) }
                                        .accessibilityIdentifier("cards.uncertain")
                                    Button("我想不起来") { submitUnknown(for: q) }
                                        .accessibilityIdentifier("cards.skip")
                                }
                            }
                            if !usesFreeRecall || (showChoices && !pendingRecall) {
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
                            if feedbackKind == "otherSense" || (chosen != q.wordID && (word.parts?.count ?? 0) < 2) {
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
                    ListeningRoundSummary(questions: originals)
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
            if phase != .active {
                if nextDue != nil { reviewingAnswer = true }
                else if ready, question != nil { persistCurrentProgress() }
            }
        }
        .onChange(of: speaker.lastCompletedID) { _, id in
            if let id, id == question?.audioID { heard = true }
        }
        .onDisappear {
            if ready, question != nil, nextDue == nil { persistCurrentProgress() }
            stop()
        }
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
                usedHint = true
                usedChoiceHint = true
                persistCurrentProgress()
            } label: {
                Label(option == .meaning ? "回想词义" : "选英文单词",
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
                showChoices = progress.showChoices ?? false
                usedHint = progress.usedHint ?? false
                unsure = progress.unsure ?? false
                feedbackVisible = progress.feedbackVisible ?? false
                recordedAnswer = progress.recordedAnswer
                feedbackKind = progress.feedbackKind
                firstSubmitted = progress.firstSubmitted ?? (progress.pendingRecall == true ? progress.recallDraft : nil)
                pendingRecall = progress.pendingRecall ?? false
                recallAnswer = progress.recallDraft ?? ""
                showStructureHint = progress.showStructureHint ?? false
                usedStructureHint = progress.usedStructureHint ?? false
                usedChoiceHint = progress.usedChoiceHint ?? false
                if feedbackVisible { nextDue = progress.feedbackDate ?? .now; heard = true }
            }
            loadFailed = false
            ready = true
        } catch { loadFailed = true }
    }

    private func saveProgress(questions: [ListeningQuestion], missed: Set<String>) throws {
        try saveProgress(questions: questions, missed: missed, nextIndex: index + 1)
    }

    private func persistCurrentProgress() {
        do {
            try saveProgress(questions: queue, missed: missed, nextIndex: index)
            try context.save()
        } catch {
            saveFailed = true
        }
    }

    private func saveProgress(questions: [ListeningQuestion], missed: Set<String>, nextIndex: Int) throws {
        guard let practiceKey else { return }
        let saved = try FamilyPracticeRecord.fetch(practiceKey, in: context)
        guard nextIndex < questions.count else {
            if let saved { context.delete(saved) }
            return
        }
        var progress = FamilyPracticeProgress(questions: questions, nextIndex: nextIndex,
                                              missed: missed, spelling: mode == .spelling)
        if nextIndex == index {
            progress.showChoices = showChoices
            progress.usedHint = usedHint
            progress.unsure = unsure
            progress.feedbackVisible = feedbackVisible
            progress.recordedAnswer = recordedAnswer
            progress.feedbackDate = nextDue
            progress.firstSubmitted = firstSubmitted
            progress.feedbackKind = feedbackKind
            progress.pendingRecall = pendingRecall
            progress.recallDraft = recallAnswer
            progress.showStructureHint = showStructureHint
            progress.usedStructureHint = usedStructureHint
            progress.usedChoiceHint = usedChoiceHint
        }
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
        persistAnswer(correct: correct, answer: answer, q: q, independent: false, chosenID: option?.id)
    }

    private func submitRecall(_ rawAnswer: String, for q: ListeningQuestion) {
        guard heard, nextDue == nil, question?.id == q.id,
              let word = lexicon.word(id: q.wordID) else { return }
        let answer = rawAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if word.acceptsMeaning(answer) {
            persistAnswer(correct: true, answer: answer, q: q, independent: !usedHint && firstSubmitted == nil, chosenID: nil)
        } else if lexicon.recognizesOtherSense(answer, of: word) {
            submitUncertain(for: q, answer: answer, kind: "otherSense")
        } else {
            if firstSubmitted == nil { firstSubmitted = answer }
            pendingRecall = true
            persistCurrentProgress()
        }
    }

    private func submitUnknown(for q: ListeningQuestion, answer: String = "想不起来") {
        let given = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        persistAnswer(correct: false, answer: given.isEmpty ? "想不起来" : given, q: q, independent: false, chosenID: nil)
    }

    // Typing is optional: the learner may think of the meaning, look at the answer and judge it.
    private func revealAnswer(for q: ListeningQuestion) {
        guard heard, nextDue == nil, question?.id == q.id else { return }
        let typed = recallAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if firstSubmitted == nil { firstSubmitted = typed.isEmpty ? Self.selfCheckAnswer : typed }
        pendingRecall = true
        persistCurrentProgress()
    }
    private static let selfCheckAnswer = "看答案后自评"

    private func submitUncertain(for q: ListeningQuestion, answer rawAnswer: String = "不确定", kind: String? = nil) {
        guard heard, nextDue == nil, question?.id == q.id else { return }
        let typed = rawAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = typed.isEmpty ? Self.selfCheckAnswer : typed
        do {
            let due: Date
            if let retry = q.retryDate {
                due = retry
            } else if kind == "selfMatched" {
                // Judged right against the shown answer: the schedule moves on, sooner if a hint was used.
                due = try CourseReview.grade(q.wordID, as: usedHint ? .hard : .good, attemptID: q.id, in: context)
            } else {
                // Unsure is not recorded as a wrong answer, but it schedules a short-term revisit.
                due = try CourseReview.revisitWithoutGrade(q.wordID, attemptID: q.id, in: context)
            }
            let helpKind: String
            switch (usedStructureHint, usedChoiceHint) {
            case (true, true): helpKind = "structure+choices"
            case (true, false): helpKind = "structure"
            case (false, true): helpKind = "choices"
            case (false, false): helpKind = usedHint ? "context" : "none"
            }
            context.insert(LearningAttemptRecord(
                reviewAttemptID: q.id, senseID: q.wordID, ability: .meaningRecall,
                firstAnswer: firstSubmitted ?? answer,
                evaluation: AnswerEvaluation(outcome: .needsReview,
                                             normalizedAnswer: answer.lowercased().filter { $0.isLetter || $0.isNumber },
                                             usedAssistance: usedHint || q.retryDate != nil,
                                             isIndependentEvidence: false),
                wasShownAnswer: q.retryDate != nil, assistanceKindRawValue: kind ?? (q.retryDate != nil && helpKind == "none" ? "retry" : helpKind)
            ))
            nextDue = due
            feedbackKind = kind
            pendingRecall = false
            unsure = true
            chosen = nil
            feedbackVisible = true
            recordedAnswer = answer
            try saveProgress(questions: queue, missed: missed, nextIndex: index)
            try context.save()
        } catch {
            context.rollback()
            nextDue = nil
            unsure = false
            feedbackVisible = false
            recordedAnswer = nil
            saveFailed = true
            return
        }
        saveFailed = false
    }

    private func persistAnswer(correct: Bool, answer: String, q: ListeningQuestion, independent: Bool, chosenID: String?) {
        guard heard, nextDue == nil, question?.id == q.id else { return }
        do {
            let date: Date
            if let original = q.retryDate { date = original }
            // Right with a choice, a hint or after a correction still moves the schedule on, by a shorter step.
            else if correct && !independent { date = try CourseReview.grade(q.wordID, as: .hard, attemptID: q.id, in: context) }
            else { date = try CourseReview.grade(q.wordID, as: correct ? .good : .again, attemptID: q.id, in: context) }
            let assisted = q.retryDate != nil
            let revised = firstSubmitted != nil && correct
            let assistedAnswer = usedHint || assisted || revised
            let assistedFeedbackResult = usedHint || assisted
            let choiceFeedbackResult = chosenID != nil || mode == .spelling
            let result = AnswerEvaluation(outcome: correct ? .correct : .incorrect, normalizedAnswer: answer,
                                          usedAssistance: assistedAnswer,
                                          isIndependentEvidence: independent && !assistedAnswer)
            let ability: LearningAbility = choiceFeedbackResult ? .choiceRecognition : .meaningRecall
            let helpKind: String
            if revised { helpKind = "revised" }
            else if usedChoiceHint && usedStructureHint { helpKind = "structure+choices" }
            else if usedChoiceHint || choiceFeedbackResult { helpKind = "choices" }
            else if usedStructureHint { helpKind = "structure" }
            else if usedHint { helpKind = "context" }
            else { helpKind = assisted ? "retry" : "none" }
            context.insert(LearningAttemptRecord(reviewAttemptID: q.id, senseID: q.wordID, ability: ability,
                                                firstAnswer: firstSubmitted ?? answer, evaluation: result, wasShownAnswer: assisted,
                                                assistanceKindRawValue: helpKind))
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
            chosen = chosenID
            answerCorrect = correct
            feedbackKind = revised ? "revised" : nil
            assistedFeedback = assistedFeedbackResult
            choiceFeedback = choiceFeedbackResult
            feedbackVisible = false
            recordedAnswer = nil
            nextDue = date
            recallAnswer = ""
        } catch {
            context.rollback()
            nextDue = nil
            answerCorrect = nil
            saveFailed = true
        }
    }

    private func advance(from id: UUID) {
        guard question?.id == id, nextDue != nil else { return }
        let persistSelfReport = unsure
        stop()
        reviewingAnswer = false
        heard = false; playbackFailed = false; chosen = nil; nextDue = nil; saveFailed = false
        unsure = false; feedbackVisible = false; recordedAnswer = nil
        answerCorrect = nil; assistedFeedback = false
        choiceFeedback = false
        recallAnswer = ""; showChoices = false; usedHint = false
        firstSubmitted = nil; feedbackKind = nil
        pendingRecall = false
        showStructureHint = false
        usedStructureHint = false; usedChoiceHint = false
        index += 1
        if persistSelfReport { persistCurrentProgress() }
    }

    private func stop() {
        if let id = speaker.activeID, id.hasPrefix("cards.") { speaker.stop(id: id) }
    }
}

/// Read the original submissions only. Retries have separate IDs and cannot inflate the result.
private struct ListeningRoundSummary: View {
    let questions: [ListeningQuestion]
    @Query private var attempts: [LearningAttemptRecord]

    init(questions: [ListeningQuestion]) {
        self.questions = questions
        let ids = questions.map(\.id)
        _attempts = Query(filter: #Predicate<LearningAttemptRecord> { ids.contains($0.reviewAttemptID) },
                          sort: \LearningAttemptRecord.answeredAt)
    }

    var body: some View {
        let first = Dictionary(attempts.map { ($0.reviewAttemptID, $0) }, uniquingKeysWith: { older, _ in older }).values
        let correct = first.filter { $0.outcomeRawValue == AnswerOutcome.correct.rawValue }
        let independent = correct.filter { $0.independentEvidence && !$0.usedAssistance && !$0.wasShownAnswer }.count
        let selfMatched = first.filter { $0.assistanceKindRawValue == "selfMatched" }.count
        let otherSense = first.filter { $0.assistanceKindRawValue == "otherSense" }.count
        let revised = correct.filter { $0.assistanceKindRawValue == "revised" }.count
        let unsure = first.filter { $0.assistanceKindRawValue != "selfMatched" && $0.assistanceKindRawValue != "otherSense" && $0.outcomeRawValue == AnswerOutcome.needsReview.rawValue }.count
        let missed = first.filter { $0.outcomeRawValue == AnswerOutcome.incorrect.rawValue }.count
        VStack(alignment: .leading, spacing: 4) {
            Text("共练了 \(questions.count) 个用法，首次独立想起 \(independent) 个。")
                .accessibilityIdentifier("cards.round.independent")
            if correct.count > independent + revised { Text("看过提示或选项后答对 \(correct.count - independent - revised) 个。") }
            if revised > 0 { Text("订正后答对 \(revised) 个。").accessibilityIdentifier("cards.round.revised") }
            if selfMatched > 0 { Text("自评意思相同 \(selfMatched) 个。") }
            if otherSense > 0 { Text("听出另一词义 \(otherSense) 个，目标用法待复习。") }
            if unsure > 0 { Text("不确定 \(unsure) 个，已安排再练。").accessibilityIdentifier("cards.round.unsure") }
            if missed > 0 { Text("首次没答对 \(missed) 个。").accessibilityIdentifier("cards.round.missed") }
            if questions.count > first.count { Text("有 \(questions.count - first.count) 个用法缺少首次作答记录。") }
        }.font(.subheadline)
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
