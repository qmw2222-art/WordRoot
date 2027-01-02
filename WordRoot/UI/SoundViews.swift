import SwiftUI

/// The symbol of a play button: play, stop, or a turning wheel while the phone is still making the sentence.
struct SoundIcon: View {
    @Environment(SpeechPlayer.self) private var speaker
    let id: String
    let idle: String
    let active: String

    var body: some View {
        // Hidden: what the symbol shows is said by `soundState(of:)` on the button.
        Group {
            if speaker.preparingID == id {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: speaker.activeID == id ? active : idle)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Tells VoiceOver what the symbol alone shows: that the voice is speaking, or still being made.
private struct SoundState: ViewModifier {
    @Environment(SpeechPlayer.self) private var speaker
    let id: String

    func body(content: Content) -> some View {
        content.accessibilityValue(speaker.preparingID == id ? "准备中" : speaker.activeID == id ? "播放中" : "")
    }
}

private struct PreparedSentences: ViewModifier {
    /// Cards that are only leafed through are not prepared.
    private static let pause = Duration.milliseconds(400)
    @Environment(SpeechPlayer.self) private var speaker
    let texts: [String]

    func body(content: Content) -> some View {
        content.task(id: texts) {
            guard !texts.isEmpty else { return }
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            await speaker.prepare(texts)
        }
    }
}

extension View {
    func soundState(of id: String) -> some View { modifier(SoundState(id: id)) }

    /// Has the first of these sentences ready by the time the learner presses play. Only the voices whose
    /// sentences the phone makes need it: for recordings it does nothing.
    func prepares(_ texts: [String]) -> some View { modifier(PreparedSentences(texts: texts)) }
}
