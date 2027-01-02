import SwiftUI

struct DailySpeakingView: View {
    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @AppStorage private var saved: Data
    @State private var index = 0
    private var draft: String { replies[key + ".draft"] ?? "" }
    private var editingDraft: Binding<String> {
        Binding(get: { draft }, set: { text in
            let draftKey = key + ".draft"
            let value = text.isEmpty ? nil : text
            var updated = replies
            guard updated[draftKey] != value else { return }
            updated[draftKey] = value
            if let data = try? JSONEncoder().encode(updated) { saved = data }
        })
    }
    @State private var reveal = false
    @State private var translation = false
    @State private var showingDialogue = false
    @FocusState private var editing: Bool
    let day: CourseDay

    init(day: CourseDay) {
        self.day = day
        _saved = AppStorage(wrappedValue: Data(), "wordroot.talk.\(day.unitID)")
    }

    private var turn: SpeakingMission.Turn { day.speakingMission.turns[index] }
    private var replies: [String: String] { (try? JSONDecoder().decode([String: String].self, from: saved)) ?? [:] }
    private func turnKey(_ turnIndex: Int) -> String {
        day.speakingRevision.map { "v\($0).\(turnIndex)" } ?? String(turnIndex)
    }
    private var key: String { turnKey(index) }
    private let legacySpoken = "我已自己开口回答"
    private var firstAnswerTitle: String {
        switch replies[key + ".firstMode"] {
        case "unaided": "你先想到的说法"
        case "assisted": "看过示范后记下的说法"
        default: "之前记下的说法"
        }
    }
    private var conversation: [CourseDay.Line] {
        day.speakingMission.turns.flatMap { [.init(text: $0.partner, translation: $0.partnerZH), .init(text: $0.reply, translation: $0.replyZH)] }
    }
    private var sound: String { "talk.\(day.id).\(index)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(day.speakingMission.goal).font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary).accessibilityIdentifier("talk.goal")
                    Text("\(index + 1) / \(day.speakingMission.turns.count)").font(.caption.monospacedDigit()).foregroundStyle(MapStyle.secondary)
                    Text(turn.partner).font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    SpeechButton(id: sound, text: turn.partner, label: "听对方说", identifier: "talk.listen")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 14)
                .overlay(alignment: .bottom) { Rectangle().fill(MapStyle.line).frame(height: 1) }
                DisclosureGroup("看这句话的中文", isExpanded: $translation) { Text(turn.partnerZH).frame(maxWidth: .infinity, alignment: .leading) }
                Divider()
                Text("轮到你说")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.pine)
                Text("按自己的情况回答，可以开口说，也可以记下来。")
                    .font(.body).foregroundStyle(MapStyle.secondary)
                if let reply = replies[key], reply != legacySpoken {
                    Text(firstAnswerTitle).font(.headline)
                    Text(reply).foregroundStyle(MapStyle.pine).accessibilityIdentifier("talk.myReply")
                }
                if let later = replies[key + ".later"] {
                    Text("后来补充的说法").font(.headline)
                    Text(later).accessibilityIdentifier("talk.laterReply")
                }
                if replies[key + ".spoken"] != nil || replies[key] == legacySpoken {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已记下这次口头尝试")
                        if let mode = replies[key + ".spoken"], ["unaided", "assisted"].contains(mode) {
                            Text(mode == "unaided" ? "第一次开口时还没看示范" : "第一次开口前已看过示范")
                                .accessibilityIdentifier("talk.oralContext")
                        }
                    }.font(.subheadline).foregroundStyle(MapStyle.secondary)
                }
                if day.speakingRevision != nil, let earlier = replies[String(index)] {
                    DisclosureGroup("查看上版练习里记下的回答") { Text(earlier) }
                }
                answerControls
                Button(reveal ? "收起示例" : "听一种说法") {
                    reveal.toggle()
                    if reveal {
                        rememberModel(for: [index])
                        _ = speaker.toggle(id: sound + ".model", text: turn.reply)
                    } else { speaker.stop(id: sound + ".model") }
                }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    .accessibilityIdentifier("talk.reveal")
                    .prepares([turn.reply])
                if reveal {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(turn.reply).font(.system(.title2, design: .serif, weight: .medium)).accessibilityIdentifier("talk.model")
                        Text(turn.replyZH).foregroundStyle(MapStyle.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                    .overlay(alignment: .top) { Rectangle().fill(MapStyle.line).frame(height: 1) }
                }
                if index == 0 {
                    Button("听对方接着说") { setTurn(1) }.buttonStyle(.borderedProminent)
                        .tint(MapStyle.accent).accessibilityIdentifier("talk.follow")
                } else {
                    Button("回到第一句") { setTurn(0) }
                    Button("回到学习") { dismiss() }.buttonStyle(.borderedProminent).tint(MapStyle.accent)
                }
                DisclosureGroup("听这课的完整对话", isExpanded: $showingDialogue) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(conversation.indices, id: \.self) { index in
                            Text(conversation[index].text).font(.system(.body, design: .serif))
                            Text(conversation[index].translation).foregroundStyle(MapStyle.secondary)
                        }
                        SpeechButton(id: "talk.\(day.id).dialogue", dialogue: conversation.map(\.text),
                                     label: "听整段对话", identifier: "talk.dialogue")
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: showingDialogue) { _, expanded in
                    if expanded { rememberModel(for: Array(day.speakingMission.turns.indices)) }
                }
                .padding(.top, 6)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
        .background(MapStyle.page.ignoresSafeArea()).navigationTitle("用今天的词开口")
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .onDisappear { stopAudio() }
    }

    private var answerControls: some View {
        Group {
                Button("记为已口头尝试") {
                    var updated = replies
                    if updated[key] != legacySpoken {
                        updated[key + ".spoken"] = PracticeAnswerMode.first(updated[key + ".spoken"], sawModel: updated[key + ".modelSeen"] != nil)
                    }
                    persist(updated)
                }.accessibilityIdentifier("talk.spoken")
                HStack {
                    TextField("也可以记下自己的回答", text: editingDraft).textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.sentences).focused($editing).submitLabel(.done)
                        .onSubmit(storeDraft).accessibilityIdentifier("talk.reply")
                    Button("记下", action: storeDraft).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("talk.save")
                }
        }
    }

    private func recordDraft(in updated: inout [String: String]) {
        updated.removeValue(forKey: key + ".draft")
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if updated[key] == legacySpoken {
            updated[key + ".spoken"] = "yes"
            updated.removeValue(forKey: key)
        }
        if updated[key] == nil {
            updated[key] = text
            updated[key + ".firstMode"] = PracticeAnswerMode(sawModel: updated[key + ".modelSeen"] != nil).rawValue
        } else {
            updated[key + ".later"] = text
        }
    }

    private func persist(_ updated: [String: String]) {
        if let data = try? JSONEncoder().encode(updated) {
            saved = data
            editing = false
        }
    }

    private func storeDraft() {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var updated = replies
        recordDraft(in: &updated)
        persist(updated)
    }

    private func rememberModel(for indices: [Int]) {
        var updated = replies
        recordDraft(in: &updated)
        for index in indices { updated[turnKey(index) + ".modelSeen"] = "yes" }
        persist(updated)
    }

    private func setTurn(_ next: Int) {
        stopAudio()
        index = next
        reveal = false
        translation = false
        editing = false
    }
    private func stopAudio() {
        if let id = speaker.activeID, id.hasPrefix("talk.\(day.id).") { speaker.stop(id: id) }
    }
}
