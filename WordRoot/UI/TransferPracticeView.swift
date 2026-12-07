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
    var draft: String?
    var oralMode: String?
    var ownSentence: String?
    var sentenceDraft: String?
    var practicedAt: Date?
}

enum TransferJournal {
    static let storageKey = "wordroot.transfer.v1"
    static func key(_ unit: Int, later: Bool) -> String { "\(unit).\(later ? "later" : "lesson")" }
    static func meaningKey(_ unit: Int) -> String { "\(unit).drinkable-meaning" }
    // Keep the first shipped key so existing answers to the water example remain visible.
    static func meaningKey(_ unit: Int, wordID: String) -> String {
        wordID == "drink.drinkable" ? meaningKey(unit) : "\(unit).word.\(wordID)"
    }

    static func isValidKey(_ key: String, lexicon: Lexicon) -> Bool {
        guard let separator = key.firstIndex(of: "."), let unit = Int(key[..<separator]),
              CourseDay.dayRange.contains(unit) else { return false }
        if key == Self.key(unit, later: true) || key == Self.key(unit, later: false) || key == meaningKey(unit) { return true }
        let prefix = "\(unit).word."
        guard key.hasPrefix(prefix) else { return false }
        let id = String(key.dropFirst(prefix.count))
        return !id.isEmpty && lexicon.word(id: id) != nil && key == meaningKey(unit, wordID: id)
    }

    static func updating(_ data: Data, key: String, change: (inout TransferEntry) -> Void) throws -> Data {
        var rows = data.isEmpty ? [:] : try JSONDecoder().decode([String: TransferEntry].self, from: data)
        var entry = rows[key] ?? TransferEntry()
        change(&entry)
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
    @FocusState private var editing: Bool
    private var prompt: TransferPrompt {
        if let word = meaningWord {
            if word.id != "drink.drinkable" {
                let line: String
                let translation: String
                switch word.id {
                case "sense.portable.easy-carry": (line, translation) = ("Is this charger portable?", "这个充电器方便携带吗？")
                case "help.helpful": (line, translation) = ("Your directions were helpful.", "你指的路很有帮助。")
                case "help.helper": (line, translation) = ("We need a helper at the front desk.", "前台需要一个帮手。")
                default:
                    if let scene = day.starterExample(for: word.id) { (line, translation) = (scene.text, scene.translation) }
                    else if day.bridge.familyID == word.id || day.bridge.basicID == word.id {
                        (line, translation) = (day.bridge.text, day.bridge.translation)
                    } else { (line, translation) = (word.example, word.translation) }
                }
                return TransferPrompt(prompt: line, answer: word.primaryMeaning, translation: translation)
            }
            return TransferPrompt(prompt: "The tap water here is drinkable.", answer: "这里的自来水可以喝。",
                                  translation: "drinkable 在这句话里是「可以饮用的」。")
        }
        return later ? day.nextTransfer : day.transfer
    }
    private var key: String { meaningWord.map { TransferJournal.meaningKey(day.unitID, wordID: $0.id) } ?? TransferJournal.key(day.unitID, later: later) }
    private var entry: TransferEntry { TransferJournal.decode(saved)[key] ?? TransferEntry() }
    private var hasSavedAnswers: Bool { entry.firstAnswer != nil || entry.laterAnswer != nil || entry.ownSentence != nil }
    private var sound: String { "transfer." + key }
    private var canSaveAnswer: Bool {
        if meaningCheck { return draft.rangeOfCharacter(from: .letters) != nil }
        return draft.unicodeScalars.contains { (65...90).contains($0.value) || (97...122).contains($0.value) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(meaningCheck ? "换个语境" : (later ? "隔天再试" : "用自己的话表达"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                    Text(prompt.prompt).font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("transfer.prompt")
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
                if let oralMode = entry.oralMode {
                    Text(oralMode == "assisted" ? (meaningCheck ? "已记下看过示范后的口头尝试" : "已记下这次听过示范后的口头尝试") : "已记下这次独立的口头尝试")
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
                if reveal {
                    Text(prompt.answer).font(.system(.title3, design: .serif)).accessibilityIdentifier("transfer.model")
                    Text(prompt.translation).foregroundStyle(MapStyle.secondary)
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
                            $0.completed = true
                        }) else { return }
                        dismiss()
                    }.buttonStyle(.borderedProminent).tint(MapStyle.accent).accessibilityIdentifier("transfer.oral")
                }
                if let word = meaningWord, reveal || entry.firstAnswer != nil || entry.oralMode != nil || entry.ownSentence != nil || entry.sentenceDraft != nil {
                    Divider()
                    Text("换成你自己的情况").font(.headline)
                    Text("想想你在什么时候会用到 " + word.word + "，再用英语说或写一句。")
                        .foregroundStyle(MapStyle.secondary)
                    if showSavedAnswers, let sentence = entry.ownSentence {
                        Text(sentence).accessibilityIdentifier("transfer.ownSentence")
                    }
                    TextField("写一句自己的英语（可跳过）", text: Binding(
                        get: { entry.sentenceDraft ?? "" },
                        set: { text in update { $0.sentenceDraft = text.isEmpty ? nil : text } }
                    )).textFieldStyle(.roundedBorder).accessibilityIdentifier("transfer.useDraft")
                    if let sentence = entry.sentenceDraft?.trimmingCharacters(in: .whitespacesAndNewlines),
                       sentence.unicodeScalars.contains(where: { (65...90).contains($0.value) || (97...122).contains($0.value) }) {
                        Button("记下我的例句") {
                            if update({ $0.ownSentence = sentence; $0.sentenceDraft = nil; $0.practicedAt = Date.now }) { showSavedAnswers = true }
                        }.accessibilityIdentifier("transfer.saveUse")
                    }
                }
                Button("稍后再练") { dismiss() }
                    .frame(minHeight: 44).accessibilityIdentifier("transfer.later")
            }.frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity).padding(20)
        }
        .onAppear { showSavedAnswers = showSavedAnswersByDefault || !hasSavedAnswers }
        .background(MapStyle.page.ignoresSafeArea()).navigationTitle(meaningCheck ? "换一句试试" : (later ? "隔天换个条件" : "换个条件试一句"))
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .onDisappear { speaker.stop(id: sound); speaker.stop(id: sound + ".word") }
        .alert("这次练习没有保存", isPresented: $saveFailed) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("原有练习记录已保留。你可以返回，或在数据设置中从自己保存的备份恢复。")
        }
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
            } else { row.laterAnswer = answer }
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
