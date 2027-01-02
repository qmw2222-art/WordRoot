import SwiftUI

/// Listen first without the text, answer two questions, then read along.
struct ListeningView: View {
    let dialogue: ListeningDialogue
    /// A second-stage dialogue. Its lesson number is not a day of the 100-day plan, so nothing is logged under that day.
    var stage2 = false
    var onFinish: (() -> Void)?

    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @AppStorage(SpeechPace.storageKey) private var pace = SpeechPace.standard
    @State private var slow = true
    @State private var heardOnce = false
    @State private var choices: [Int: Int] = [:]
    @State private var checked = false
    @State private var audioFailed = false

    private static let slowRate: Float = 0.8
    /// "常速" is the recorded speed. "慢速" is never faster than the learner's own setting.
    private var rate: Float { slow ? min(Self.slowRate, pace.rate) : 1 }
    private var playing: Bool { speaker.activeID == "listening.all" }
    private var correctCount: Int { dialogue.questions.indices.filter { choices[$0] == dialogue.questions[$0].answer }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(dialogue.title).font(.title.weight(.bold)).foregroundStyle(MapStyle.ink).accessibilityIdentifier("listening.title")
                    Text(dialogue.scene).font(.body).foregroundStyle(MapStyle.secondary)
                }
                Button(action: playAll) {
                    Label { Text(playing ? "停止" : (heardOnce ? "再听一遍" : "听对话")) } icon: {
                        SoundIcon(id: "listening.all", idle: "play.fill", active: "stop.fill")
                    }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .soundState(of: "listening.all").accessibilityIdentifier("listening.play")
                .prepares(dialogue.lines.map(\.text))
                Picker("语速", selection: $slow) {
                    Text("慢速").tag(true)
                    Text("常速").tag(false)
                }
                .pickerStyle(.segmented).accessibilityIdentifier("listening.speed")
                if audioFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote).foregroundStyle(MapStyle.secondary) }
                if heardOnce { questions }
                if checked { transcript }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 640).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle(stage2 ? "第 \(dialogue.day) 课 · 听对话" : "第 \(dialogue.day) 天 · 听对话").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .onChange(of: speaker.lastCompletedID) { _, id in if id == "listening.all" { heardOnce = true } }
        .onDisappear {
            if let id = speaker.activeID, id.hasPrefix("listening.") { speaker.stop(id: id) }
            speaker.rateOverride = nil
        }
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(dialogue.questions.enumerated()), id: \.offset) { number, question in
                VStack(alignment: .leading, spacing: 8) {
                    Text(question.question).font(.headline).foregroundStyle(MapStyle.ink)
                    ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                        Button { if !checked { choices[number] = index } } label: {
                            HStack {
                                Text(option).foregroundStyle(MapStyle.ink)
                                Spacer()
                                if checked, index == question.answer {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(MapStyle.accent)
                                } else if checked, choices[number] == index {
                                    Image(systemName: "xmark.circle").foregroundStyle(.red)
                                }
                            }
                            .padding(.horizontal, 14).frame(minHeight: 48)
                            .background(choices[number] == index ? MapStyle.tintSurface : MapStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(MapStyle.line))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("listening.q\(number).option\(index)")
                    }
                }
            }
            if checked {
                Text("答对 \(correctCount) / \(dialogue.questions.count) 题").font(.headline).foregroundStyle(MapStyle.ink)
                    .accessibilityIdentifier("listening.score")
            } else {
                Button(action: check) { Text("对答案").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                    .disabled(choices.count < dialogue.questions.count)
                    .accessibilityIdentifier("listening.check")
            }
        }
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("对照原文").font(.headline).foregroundStyle(MapStyle.pine).padding(.bottom, 6)
            ForEach(Array(dialogue.lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .top, spacing: 10) {
                    Text(line.speaker).font(.subheadline.weight(.bold)).foregroundStyle(MapStyle.secondary).frame(width: 18, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(line.text).font(.system(.body, design: .serif, weight: .semibold)).foregroundStyle(MapStyle.ink)
                        Text(line.translation).font(.subheadline).foregroundStyle(MapStyle.secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        speaker.rateOverride = rate
                        audioFailed = !speaker.toggle(id: "listening.line.\(index)", text: line.text)
                    } label: {
                        SoundIcon(id: "listening.line.\(index)", idle: "speaker.wave.2.circle.fill", active: "stop.circle.fill")
                            .font(.title2).foregroundStyle(MapStyle.accent).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain).accessibilityLabel("听这句话").soundState(of: "listening.line.\(index)")
                }
                .padding(.vertical, 9)
                if index < dialogue.lines.count - 1 { Divider() }
            }
            Button { if let onFinish { onFinish() } else { dismiss() } } label: {
                Text(stage2 ? "完成这一课" : "回到今天的任务").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent).padding(.top, 16)
                .accessibilityIdentifier("listening.done")
        }
    }

    private func playAll() {
        speaker.rateOverride = rate
        audioFailed = !speaker.toggle(id: "listening.all", dialogue: dialogue.lines.map(\.text))
        // Without sound the learner can still read the text and answer.
        if audioFailed { heardOnce = true }
    }

    private func check() {
        checked = true
        let score = correctCount
        if stage2 {
            // Still a day of study, but not the listening of day N of the 100-day plan.
            journalData = StudyJournal.decode(journalData).marking(.now).encoded
            return
        }
        journalData = StudyJournal.decode(journalData).updating(day: dialogue.day) {
            $0.listeningDoneAt = $0.listeningDoneAt ?? .now
            $0.listeningCorrect = max($0.listeningCorrect ?? 0, score)
        }.encoded
    }
}
