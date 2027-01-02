import SwiftUI

enum PracticeAnswerMode: String {
    case unaided, assisted

    init(sawModel: Bool) {
        self = sawModel ? .assisted : .unaided
    }

    static func first(_ existing: String?, sawModel: Bool) -> String {
        existing ?? Self(sawModel: sawModel).rawValue
    }
}

/// An English answer entered before a model is heard is distinct from a listening-card choice.
struct TransferEntry: Codable {
    var sawModel = false
    var firstAnswer: String?
    var firstMode: String?
    var laterAnswer: String?
    var completed = false
    var completedAt: Date?
    var draft: String?
    var oralMode: String?
    var ownSentence: String?
    var sentenceDraft: String?
    var practicedAt: Date?
    var meaningOutcome: String?
    var selfReportedMeaningUnderstood: Bool?
    var communicationOutcome: String?
    var targetWordUsed: Bool?
    var targetWordOutcome: String?
}

enum TransferJournal {
    static let storageKey = "wordroot.transfer.v1"
    static func key(_ unit: Int, later: Bool) -> String { "\(unit).\(later ? "later" : "lesson")" }
    static func meaningKey(_ unit: Int) -> String { "\(unit).drinkable-meaning" }
    // Keep the first shipped key so existing answers to the water example remain visible.
    static func meaningKey(_ unit: Int, wordID: String) -> String {
        wordID == "drink.drinkable" ? meaningKey(unit) : "\(unit).word.\(wordID)"
    }
    static func meaningWordID(for key: String, unit: Int) -> String? {
        if key == meaningKey(unit) { return "drink.drinkable" }
        let prefix = "\(unit).word."
        guard key.hasPrefix(prefix) else { return nil }
        let storedID = String(key.dropFirst(prefix.count))
        let suffix = [".v47", ".v50"].first(where: { storedID.hasSuffix($0) }) ?? ""
        let isNewPrompt = !suffix.isEmpty
        let id = isNewPrompt ? String(storedID.dropLast(4)) : storedID
        guard !id.isEmpty,
              key == meaningKey(unit, wordID: id) + suffix else { return nil }
        return id
    }

    static func isValidKey(_ key: String, lexicon: Lexicon) -> Bool {
        guard let separator = key.firstIndex(of: "."), let unit = Int(key[..<separator]),
              CourseDay.dayRange.contains(unit) else { return false }
        if key == Self.key(unit, later: true) || key == Self.key(unit, later: false) || key == meaningKey(unit) { return true }
        if WeeklyPracticeCatalog.units.contains(unit) && (key == "\(unit).week47.meaning" || key == "\(unit).week47.expression") { return true }
        let prefix = "\(unit).word."
        guard key.hasPrefix(prefix) else { return false }
        let storedID = String(key.dropFirst(prefix.count))
        let suffix = [".v47", ".v50"].first(where: { storedID.hasSuffix($0) }) ?? ""
        let isNewPrompt = !suffix.isEmpty
        let id = isNewPrompt ? String(storedID.dropLast(4)) : storedID
        guard !id.isEmpty, lexicon.word(id: id) != nil, key == meaningKey(unit, wordID: id) + suffix else { return false }
        return true
    }

    static func updating(_ data: Data, key: String, change: (inout TransferEntry) -> Void) throws -> Data {
        var rows = data.isEmpty ? [:] : try JSONDecoder().decode([String: TransferEntry].self, from: data)
        var entry = rows[key] ?? TransferEntry()
        change(&entry)
        if entry.completed, entry.completedAt == nil { entry.completedAt = .now }
        rows[key] = entry
        return try JSONEncoder().encode(rows)
    }

    static func decode(_ data: Data) -> [String: TransferEntry] {
        (try? JSONDecoder().decode([String: TransferEntry].self, from: data)) ?? [:]
    }
}

struct TransferPracticeView: View {
    let day: CourseDay
    let later: Bool
    var meaningWord: Word? = nil
    var showSavedAnswersByDefault = false
    var promptOverride: TransferPrompt? = nil
    var journalKeyOverride: String? = nil
    var expressionTarget: Word? = nil
    private var legacyMeaningPrompt: Bool {
        guard let word = meaningWord, word.id != "drink.drinkable", let journalKeyOverride else { return false }
        return journalKeyOverride == TransferJournal.meaningKey(day.unitID, wordID: word.id)
    }
    private var meaningCheck: Bool { meaningWord != nil }
    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TransferJournal.storageKey) private var saved = Data()
    private var draft: String { entry.draft ?? "" }
    private var editingDraft: Binding<String> {
        Binding(get: { draft }, set: { text in
            let value = text.isEmpty ? nil : text
            if entry.draft != value { update { $0.draft = value } }
        })
    }
    @State private var saveFailed = false
    @State private var reveal = false
    @State private var showSavedAnswers = false
    @State private var sentenceHidden = false
    @FocusState private var editing: Bool
    private var prompt: TransferPrompt {
        if let promptOverride { return promptOverride }
        if let word = meaningWord {
            if legacyMeaningPrompt {
                return TransferPrompt(prompt: word.example, answer: word.primaryMeaning, translation: word.translation)
            }
            if key.hasSuffix(".v50"), let expanded = TransferExamples47.expanded[word.id] { return expanded }
            if let authored = TransferExamples47.prompts[word.id] { return authored }
            if let reviewed = TransferExamples47.reviewPrompt(for: word, currentDay: day) { return reviewed }
            return TransferPrompt(prompt: word.example, answer: word.primaryMeaning, translation: word.translation)
        }
        return later ? day.nextTransfer : day.transfer
    }
    private var promptLabel: String {
        if promptOverride != nil { return "换个语境" }
        guard let word = meaningWord else { return "换个语境" }
        if legacyMeaningPrompt { return "复习原句" }
        if key.hasSuffix(".v50") || TransferExamples47.prompts[word.id] != nil { return "换个语境" }
        return TransferExamples47.reviewPrompt(for: word, currentDay: day) == nil ? "复习原句" : "换个语境"
    }
    private var key: String {
        if let journalKeyOverride { return journalKeyOverride }
        guard let word = meaningWord else { return TransferJournal.key(day.unitID, later: later) }
        let base = TransferJournal.meaningKey(day.unitID, wordID: word.id)
        if word.id == "drink.drinkable" { return base }
        return base + (TransferExamples47.expanded[word.id] == nil ? ".v47" : ".v50")
    }
    private var entry: TransferEntry { TransferJournal.decode(saved)[key] ?? TransferEntry() }
    private var hasSavedAnswers: Bool { entry.firstAnswer != nil || entry.laterAnswer != nil || entry.ownSentence != nil }
    private var sound: String { "transfer." + key }
    private var canSaveAnswer: Bool {
        if meaningCheck { return draft.rangeOfCharacter(from: .letters) != nil }
        return draft.unicodeScalars.contains { (65...90).contains($0.value) || (97...122).contains($0.value) }
    }
    private func checkMeaning(_ answer: String) -> String? {
        if meaningWord?.acceptsMeaning(answer) == true { return "verified_correct" }
        return TransferAnswerEvaluation.outcome(answer: answer, expected: prompt.answer)
    }
    private func containsTarget(_ sentence: String, word: Word) -> Bool {
        let target = word.word.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let words = sentence.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard !target.isEmpty, target.count <= words.count else { return false }
        return (0...(words.count - target.count)).contains { start in
            Array(words[start..<(start + target.count)]) == target
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(journalKeyOverride?.contains(".week47.") == true ? "隔周再试" : (meaningCheck ? promptLabel : (later ? "隔天再试" : "用自己的话表达")))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                    if !sentenceHidden {
                        Text(prompt.prompt).font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("transfer.prompt")
                    } else if let word = meaningWord {
                        Text(word.word).font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .accessibilityIdentifier("transfer.recallWord")
                    } else {
                        Text("先不看句子，凭词形回忆这个词的意思。")
                            .font(.system(.title3, design: .serif)).accessibilityIdentifier("transfer.noSentenceRecall")
                    }
                    if meaningCheck && promptLabel == "复习原句" {
                        Button(sentenceHidden ? "显示复习原句" : "遮住原句，凭词形回忆") {
                            sentenceHidden.toggle()
                        }.accessibilityIdentifier("transfer.hideSentence")
                    }
                    if meaningCheck && !sentenceHidden {
                        SpeechButton(id: sound + ".sentence", text: prompt.prompt, label: "听整句",
                                     identifier: "transfer.sentenceAudio")
                    }
                    if let word = meaningWord {
                        SpeechButton(id: sound + ".word", text: word.word, pronunciation: word.pronunciation,
                                     label: "听单词发音", identifier: "transfer.wordAudio")
                    }
                    Text(meaningCheck ? "这里的 \(meaningWord?.word ?? "") 是什么意思？用自己的话解释一下。" : "先用英语想一句。可以直接说，也可以把自己的说法记下来。")
                        .font(.body).foregroundStyle(MapStyle.secondary)
                }
                if meaningCheck && hasSavedAnswers {
                    Button {
                        showSavedAnswers.toggle()
                    } label: {
                        Label(showSavedAnswers ? "收起上次的回答" : "查看上次的回答",
                              systemImage: showSavedAnswers ? "chevron.up" : "chevron.down")
                    }
                    .accessibilityIdentifier("transfer.savedAnswers.toggle")
                }
                if !meaningCheck || showSavedAnswers {
                    if let first = entry.firstAnswer {
                        Text(entry.firstMode == "unaided" ? "你先想到的说法" : (meaningCheck ? "看过示范后写下的解释" : "听过示范后写下的说法")).font(.headline)
                        Text(first).accessibilityIdentifier("transfer.saved")
                    }
                    if let after = entry.laterAnswer {
                        Text("后来补充的说法").font(.headline)
                        Text(after)
                    }
                }
                if let firstAnswer = entry.firstAnswer {
                    let checked = checkMeaning(firstAnswer)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(checked == "verified_correct" ? "上次回答：标准答案匹配" : "上次回答：已记录，尚未自动判定")
                            .font(.subheadline).accessibilityIdentifier("transfer.answerStatus")
                        Text("这次你做到了什么？（自我记录）").font(.headline)
                        Button("我理解了这个词") { update { $0.selfReportedMeaningUnderstood = true } }
                            .accessibilityIdentifier("transfer.outcome.meaning")
                        if entry.selfReportedMeaningUnderstood == true {
                            Text("你自报理解了这个词；这与标准答案核对分开记录。")
                                .accessibilityIdentifier("transfer.selfReportedMeaningStatus")
                        }
                        if !meaningCheck {
                            Button("我完成了沟通") { update { $0.communicationOutcome = "self_reported_completed" } }
                                .accessibilityIdentifier("transfer.outcome.communication")
                            Button("我主动用了这个词") { update { $0.targetWordUsed = true } }
                                .accessibilityIdentifier("transfer.outcome.targetWord")
                        }
                    }
                } else if entry.oralMode != nil {
                    Text("口头回答已记为自我报告，尚未自动判定。").font(.subheadline)
                }
                if let oralMode = entry.oralMode {
                    Text(oralMode == "assisted" ? "上次记录为看过示范后的口头尝试" : "上次记录为独立口头尝试")
                        .font(.subheadline).foregroundStyle(MapStyle.secondary)
                }
                TextField(meaningCheck ? "写下你理解的意思" : "写下自己的英语（可跳过）", text: editingDraft)
                    .textFieldStyle(.plain).padding(12).frame(minHeight: 48)
                    .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                    .focused($editing)
                    .textInputAutocapitalization(.sentences).submitLabel(.done)
                    .onSubmit(saveAnswer).accessibilityIdentifier("transfer.draft")
                if !draft.isEmpty {
                    Button(meaningCheck ? "保存我的解释" : "保存这句英语", action: saveAnswer).disabled(!canSaveAnswer)
                        .accessibilityIdentifier("transfer.save")
                }
                Button {
                    editing = false
                    if !reveal {
                        // Preserve what the learner wrote before showing or playing the model.
                        if canSaveAnswer && !persistAnswer() { return }
                        guard update({ $0.sawModel = true }) else { return }
                        reveal = true
                        if !meaningCheck { _ = speaker.toggle(id: sound, text: prompt.answer) }
                    } else { reveal = false; speaker.stop(id: sound) }
                } label: {
                    Label(reveal ? "收起示范" : (meaningCheck ? "看看一种解释" : "听一种说法"), systemImage: meaningCheck ? "text.bubble" : "speaker.wave.2").frame(minHeight: 44)
                }.accessibilityIdentifier("transfer.reveal")
                    .prepares(meaningCheck ? [] : [prompt.answer])
                if reveal {
                    Text(prompt.answer).font(.system(.title3, design: .serif)).accessibilityIdentifier("transfer.model")
                    Text(prompt.translation).foregroundStyle(MapStyle.secondary)
                }
                if expressionTarget != nil, reveal {
                    Text("回想刚才说的那句话").font(.headline)
                    Button("意思说到了，用了别的说法") { finishSpokenExpression(targetUsed: false) }
                    Button("意思说到了，也用到了目标词") { finishSpokenExpression(targetUsed: true) }
                }
                if canSaveAnswer || entry.firstAnswer != nil {
                    Button("完成这次练习") {
                        if canSaveAnswer && !persistAnswer() { return }
                        guard update({ $0.completed = true }) else { return }
                        dismiss()
                }.buttonStyle(.borderedProminent).tint(MapStyle.accent).accessibilityIdentifier("transfer.done")
                } else {
                    Button("我已口头回答，完成练习") {
                        guard update({
                            $0.practicedAt = Date.now
                            $0.oralMode = PracticeAnswerMode.first($0.oralMode, sawModel: $0.sawModel)
                            $0.meaningOutcome = "self_reported"
                            $0.completed = true
                        }) else { return }
                        dismiss()
                    }.buttonStyle(.borderedProminent).tint(MapStyle.accent).accessibilityIdentifier("transfer.oral")
                }
                if let word = meaningWord {
                    Divider()
                    Text("换成你自己的情况").font(.headline)
                    Text("想想你在什么时候会用到 " + word.word + "，再用英语说或写一句。")
                        .foregroundStyle(MapStyle.secondary)
                    if showSavedAnswers, let sentence = entry.ownSentence {
                        Text(sentence).accessibilityIdentifier("transfer.ownSentence")
                    }
                    if entry.communicationOutcome == "self_reported_attempted" {
                        Text("上次表达尝试已记录；这句话是否容易理解尚未核验。")
                            .accessibilityIdentifier("transfer.communicationStatus")
                    }
                    if let outcome = entry.targetWordOutcome {
                        Text(outcome == "verified_used" ? "上次例句已核对：句中出现了目标词 \(word.word)。" : "上次例句未检测到目标词拼写；表达仍已保留。")
                            .accessibilityIdentifier("transfer.targetWordStatus")
                    }
                    if entry.targetWordUsed == true {
                        Text("你自报主动使用了目标词；口头表达没有自动核词。")
                            .accessibilityIdentifier("transfer.selfReportedTargetWordStatus")
                    }
                    TextField("写一句自己的英语（可跳过）", text: Binding(
                        get: { entry.sentenceDraft ?? "" },
                        set: { text in update { $0.sentenceDraft = text.isEmpty ? nil : text } }
                    )).textFieldStyle(.roundedBorder).accessibilityIdentifier("transfer.useDraft")
                    if let sentence = entry.sentenceDraft?.trimmingCharacters(in: .whitespacesAndNewlines),
                       sentence.unicodeScalars.contains(where: { (65...90).contains($0.value) || (97...122).contains($0.value) }) {
                        Button("记下我的例句") {
                            let usedTargetWord = containsTarget(sentence, word: word)
                            if update({
                                $0.ownSentence = sentence
                                $0.sentenceDraft = nil
                                $0.practicedAt = Date.now
                                $0.communicationOutcome = "self_reported_attempted"
                                $0.targetWordOutcome = usedTargetWord ? "verified_used" : "not_detected"
                            }) { showSavedAnswers = true }
                        }.accessibilityIdentifier("transfer.saveUse")
                    }
                    Button("我已口头表达这句话") {
                        update { $0.communicationOutcome = "self_reported_attempted"; $0.practicedAt = Date.now }
                    }.accessibilityIdentifier("transfer.outcome.communication")
                    Button("我主动用了这个词（自我报告）") {
                        update { $0.targetWordUsed = true; $0.practicedAt = Date.now }
                    }.accessibilityIdentifier("transfer.outcome.targetWord")
                }
                Button("稍后再练") { dismiss() }
                    .frame(minHeight: 44).accessibilityIdentifier("transfer.later")
            }.frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity).padding(20)
        }
        .onAppear {
            // A re-opened journal entry is evidence of an earlier attempt, not a new independent recall.
            showSavedAnswers = showSavedAnswersByDefault || !hasSavedAnswers
            sentenceHidden = promptLabel == "复习原句"
        }
        .background(MapStyle.page.ignoresSafeArea()).navigationTitle(
            meaningCheck ? (promptLabel == "复习原句" ? "回想这个词" : "换个语境") : (later ? "隔天换个条件" : "换个条件试一句")
        )
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .onDisappear { speaker.stop(id: sound); speaker.stop(id: sound + ".word"); speaker.stop(id: sound + ".sentence") }
        .alert("这次练习没有保存", isPresented: $saveFailed) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("原有练习记录已保留。你可以返回，或在数据设置中从自己保存的备份恢复。")
        }
    }

    private func finishSpokenExpression(targetUsed: Bool) {
        guard update({ row in
            row.practicedAt = .now
            row.communicationOutcome = "self_reported_completed"
            row.targetWordUsed = targetUsed
            row.completed = true
        }) else { return }
        dismiss()
    }

    private func saveAnswer() { _ = persistAnswer() }

    private func persistAnswer() -> Bool {
        guard canSaveAnswer else { return false }
        let answer = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard update({ row in
            row.draft = nil
            row.practicedAt = Date.now
            if row.firstAnswer == nil {
                row.firstAnswer = answer
                row.firstMode = PracticeAnswerMode(sawModel: row.sawModel).rawValue
                if meaningCheck { row.meaningOutcome = checkMeaning(answer) }
                if let expressionTarget {
                    row.targetWordOutcome = containsTarget(answer, word: expressionTarget) ? "verified_used" : "not_detected"
                }
            } else {
                row.laterAnswer = answer
            }
        }) else { return false }
        showSavedAnswers = true
        editing = false
        return true
    }

    @discardableResult private func update(_ change: (inout TransferEntry) -> Void) -> Bool {
        do {
            saved = try TransferJournal.updating(saved, key: key, change: change)
            return true
        } catch {
            saveFailed = true
            return false
        }
    }
}
