import SwiftUI

struct WordAudioSources: View {
    @AppStorage(EnglishVoice.storageKey) private var voice = EnglishVoice.standard

    var body: some View {
        Form {
            LabeledContent("英文朗读", value: voice.label)
            LabeledContent("中文讲解", value: "晓晓 · 普通话女声")
            Text("课程录音由 Kokoro 生成，保存在手机上，离线也能听。")
                .font(.footnote)
            if voice != .standard {
                Text("词根在词里的那一小段，和中文讲解里夹着的英文，仍由 Heart 朗读。")
                    .font(.footnote)
                    .accessibilityIdentifier("settings.voice.heartNote")
            }
        }
        .navigationTitle("录音说明")
    }
}
