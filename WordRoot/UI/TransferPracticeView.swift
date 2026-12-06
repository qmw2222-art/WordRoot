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
}

enum TransferJournal {
    static let storageKey = "wordroot.transfer.v1"
    static func key(_ unit: Int, later: Bool) -> String { "\(unit).\(later ? "later" : "lesson")" }
    static func meaningKey(_ unit: Int) -> String { "\(unit).drinkable-meaning" }
    static func decode(_ data: Data) -> [String: TransferEntry] {
        (try? JSONDecoder().decode([String: TransferEntry].self, from: data)) ?? [:]
    }
}

struct TransferPracticeView: View {
    let day: CourseDay
    let later: Bool
    var drinkableMeaningCheck = false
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
    @State private var reveal = false
    @FocusState private var editing: Bool
    private var prompt: TransferPrompt {
        if drinkableMeaningCheck {
            return TransferPrompt(prompt: "The tap water here is drinkable.", answer: "这里的自来水可以喝。",
                                  translation: "drinkable 在这句话里是「可以饮用的」。")
        }
        return later ? day.nextTransfer : day.transfer
    }
    private var key: String { drinkableMeaningCheck ? TransferJournal.meaningKey(day.unitID) : TransferJournal.key(day.unitID, later: later) }
    private var entry: TransferEntry { TransferJournal.decode(saved)[key] ?? TransferEntry() }
    private var sound: String { "transfer." + key }
    private var canSaveAnswer: Bool {
        if drinkableMeaningCheck { return draft.rangeOfCharacter(from: .letters) != nil }
        return draft.unicodeScalars.contains { (65...90).contains($0.value) || (97...122).contains($0.value) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(drinkableMeaningCheck ? "换个语境" : (later ? "隔天再试" : "用自己的话表达"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                    Text(prompt.prompt).font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("transfer.prompt")
                    Text(drinkableMeaningCheck ? "这里的 drinkable 是什么意思？" : "先想一句适合这个情境的话。可以直接说，也可以记下来。")
                        .font(.body).foregroundStyle(MapStyle.secondary)
                }
                if let first = entry.firstAnswer {
                    Text(entry.firstMode == "unaided" ? "你先想到的说法" : (drinkableMeaningCheck ? "看过示范后写下的解释" : "听过示范后写下的说法")).font(.headline)
                    Text(first).accessibilityIdentifier("transfer.saved")
                }
                if let after = entry.laterAnswer {
                    Text("后来补充的说法").font(.headline)
                    Text(after)
                }
                if let oralMode = entry.oralMode {
                    Text(oralMode == "assisted" ? (drinkableMeaningCheck ? "已记下看过示范后的口头尝试" : "已记下这次听过示范后的口头尝试") : "已记下这次独立的口头尝试")
                        .font(.subheadline).foregroundStyle(MapStyle.secondary)
                }
                TextField(drinkableMeaningCheck ? "写下你理解的意思" : "写下自己的英语（可跳过）", text: editingDraft, axis: .vertical)
                    .lineLimit(2...5).padding(12).background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                    .focused($editing)
                    .textInputAutocapitalization(.sentences).submitLabel(.done)
                    .onSubmit(saveAnswer).accessibilityIdentifier("transfer.draft")
                if !draft.isEmpty {
                    Button(drinkableMeaningCheck ? "保存我的解释" : "保存这句英语", action: saveAnswer).disabled(!canSaveAnswer)
                        .accessibilityIdentifier("transfer.save")
                }
                Button {
                    editing = false
                    reveal.toggle()
                    if reveal {
                        // Preserve what the learner wrote before showing or playing the model.
                        if canSaveAnswer { saveAnswer() }
                        update { $0.sawModel = true }
                        if !drinkableMeaningCheck { _ = speaker.toggle(id: sound, text: prompt.answer) }
                    } else { speaker.stop(id: sound) }
                } label: {
                    Label(reveal ? "收起示范" : (drinkableMeaningCheck ? "看看一种解释" : "听一种说法"), systemImage: drinkableMeaningCheck ? "text.bubble" : "speaker.wave.2").frame(minHeight: 44)
                }.accessibilityIdentifier("transfer.reveal")
                if reveal {
                    Text(prompt.answer).font(.system(.title3, design: .serif)).accessibilityIdentifier("transfer.model")
                    Text(prompt.translation).foregroundStyle(MapStyle.secondary)
                }
                if canSaveAnswer || entry.firstAnswer != nil {
                    Button("完成这次练习") {
                        if canSaveAnswer { saveAnswer() }
                        update { $0.completed = true }
                        dismiss()
                }.buttonStyle(.borderedProminent).tint(MapStyle.accent).accessibilityIdentifier("transfer.done")
                } else {
                    Button("我已口头回答，完成练习") {
                        update {
                            $0.oralMode = PracticeAnswerMode.first($0.oralMode, sawModel: $0.sawModel)
                            $0.completed = true
                        }
                        dismiss()
                    }.buttonStyle(.borderedProminent).tint(MapStyle.accent).accessibilityIdentifier("transfer.oral")
                }
                Button("稍后再练") { dismiss() }
                    .frame(minHeight: 44).accessibilityIdentifier("transfer.later")
            }.frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity).padding(20)
        }
        .background(MapStyle.page.ignoresSafeArea()).navigationTitle(drinkableMeaningCheck ? "换一句试试" : (later ? "隔天换个条件" : "换个条件试一句"))
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .onDisappear { speaker.stop(id: sound) }
    }

    private func saveAnswer() {
        guard canSaveAnswer else { return }
        let answer = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        update { row in
            row.draft = nil
            if row.firstAnswer == nil {
                row.firstAnswer = answer
                row.firstMode = PracticeAnswerMode(sawModel: row.sawModel).rawValue
            } else { row.laterAnswer = answer }
        }
        editing = false
    }

    private func update(_ change: (inout TransferEntry) -> Void) {
        var journal = TransferJournal.decode(saved)
        var row = journal[key] ?? TransferEntry()
        change(&row)
        journal[key] = row
        if let data = try? JSONEncoder().encode(journal) { saved = data }
    }
}
