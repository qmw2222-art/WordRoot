import SwiftUI

/// Say the sentence or type it. Both hand the attempt to `submit`.
struct SpeakOrTypeField: View {
    let prompt: String
    let submit: (String) -> Void

    @Environment(SpeechPlayer.self) private var speaker
    @State private var checker = SpeechChecker()
    @State private var typed = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if checker.isListening { checker.stop() } else {
                    typing = false
                    // A sentence the phone is still making would otherwise start in the middle of the learner's own.
                    if let id = speaker.activeID { speaker.stop(id: id) }
                    Task { await checker.listen { heard in if !heard.isEmpty { submit(heard) } } }
                }
            } label: {
                Label(checker.isListening ? "说完了" : "点这里，说英语", systemImage: checker.isListening ? "stop.circle.fill" : "mic.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent).tint(checker.isListening ? .red : MapStyle.accent)
            .accessibilityIdentifier("speak.button")
            if checker.isListening {
                Text(checker.transcript.isEmpty ? "正在听……" : checker.transcript)
                    .font(.body).foregroundStyle(MapStyle.secondary)
                    .accessibilityIdentifier("speak.transcript")
            }
            if case .unavailable(let reason) = checker.state {
                Text(reason).font(.footnote).foregroundStyle(MapStyle.secondary)
            }
            HStack(spacing: 8) {
                TextField(prompt, text: $typed)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($typing).submitLabel(.done)
                    .onSubmit(send)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(MapStyle.line))
                    .accessibilityIdentifier("speak.typed")
                Button("确定", action: send)
                    .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("speak.submit")
            }
        }
        .onDisappear { checker.stop() }
    }

    private func send() {
        let attempt = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !attempt.isEmpty else { return }
        typed = ""
        typing = false
        submit(attempt)
    }
}
