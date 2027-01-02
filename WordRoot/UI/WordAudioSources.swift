import SwiftUI

struct WordAudioSources: View {
    @AppStorage(EnglishVoice.storageKey) private var voice = EnglishVoice.standard

    var body: some View {
        Form {
            LabeledContent("英文朗读", value: voice.label)
            LabeledContent("中文讲解", value: "晓晓 · 普通话女声")
            Text("声音由 Kokoro 生成，离线也能听。中文讲解、所有单词和 Heart 的整句是提前录好的。")
                .font(.footnote)
            if voice != .standard {
                Text("\(voice.label.components(separatedBy: " ")[0]) 的整句由手机用 ONNX Runtime 现场合成，每句约用 6 焦耳电，一百句约占 1% 电量。合成过的存在手机里，最多占 100 MB。")
                    .font(.footnote)
                    .accessibilityIdentifier("settings.voice.madeHow")
                Text("点词根时播放的整词和那一小段、中文讲解里夹着的英文，还有这个声音读不清的个别短词，仍由 Heart 朗读。")
                    .font(.footnote)
                    .accessibilityIdentifier("settings.voice.heartNote")
            }
        }
        .navigationTitle("录音说明")
    }
}
