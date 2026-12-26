import SwiftUI

/// Today's sentence pattern: hear eight sentences, then say four of your own.
/// A grammar lesson of the B1 part is studied here too, under its own title.
struct PatternLessonView: View {
    let pattern: SentencePattern
    /// Set for a grammar lesson, which is not a day of the 100-day course.
    var grammarTitle: String?

    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var drillIndex: Int?
    @State private var attempt: String?
    @State private var correct = 0
    @State private var finished = false
    @State private var audioFailed = false

    private var drill: SentencePattern.Drill? { drillIndex.flatMap { pattern.drills.indices.contains($0) ? pattern.drills[$0] : nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if finished { summary } else if let drill { practice(drill) } else { introduction }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 640).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle(grammarTitle ?? "第 \(pattern.day) 天 · 句型").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .onDisappear { if let id = speaker.activeID, id.hasPrefix("pattern.") { speaker.stop(id: id) } }
    }

    private var introduction: some View {
        Group {
            VStack(alignment: .leading, spacing: 6) {
                Text(pattern.pattern).font(.system(.largeTitle, design: .serif, weight: .bold)).foregroundStyle(MapStyle.ink)
                    .accessibilityIdentifier("pattern.title")
                Text(pattern.meaning).font(.title3).foregroundStyle(MapStyle.secondary)
            }
            HStack(alignment: .top, spacing: 10) {
                Text(pattern.explain).font(.body).foregroundStyle(MapStyle.ink)
                Spacer(minLength: 0)
                playButton(id: "pattern.explain", label: "听讲解") {
                    speaker.toggleGuide(id: "pattern.explain", lines: [.mandarin(pattern.explain)])
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(pattern.examples.enumerated()), id: \.offset) { index, example in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(example.text).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(MapStyle.ink)
                            Text(example.translation).font(.subheadline).foregroundStyle(MapStyle.secondary)
                        }
                        Spacer(minLength: 0)
                        playButton(id: "pattern.example.\(index)", label: "听这句话") {
                            speaker.toggle(id: "pattern.example.\(index)", text: example.text)
                        }
                    }
                    .padding(.vertical, 11)
                    if index < pattern.examples.count - 1 { Divider() }
                }
            }
            if audioFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote).foregroundStyle(MapStyle.secondary) }
            Button { drillIndex = 0 } label: {
                Text("我来说 \(pattern.drills.count) 句").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent).tint(MapStyle.accent)
            .accessibilityIdentifier("pattern.startDrills")
        }
    }

    private func practice(_ drill: SentencePattern.Drill) -> some View {
        Group {
            Text("第 \((drillIndex ?? 0) + 1) 句 · 共 \(pattern.drills.count) 句").font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("用 \(pattern.pattern) 说：").font(.subheadline).foregroundStyle(MapStyle.secondary)
                Text(drill.prompt).font(.title2.weight(.semibold)).foregroundStyle(MapStyle.ink)
                    .accessibilityIdentifier("pattern.drill.prompt")
            }
            if let attempt {
                // In a grammar lesson the one word that differs is the lesson, so every word has to be there.
                let matched = drill.accepts(attempt)
                    || SpokenText.coverage(of: drill.answer, in: attempt) >= (grammarTitle == nil ? SpeechChecker.passingCoverage : 1)
                VStack(alignment: .leading, spacing: 10) {
                    Label(matched ? "说对了" : "对照一下", systemImage: matched ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(.headline).foregroundStyle(matched ? MapStyle.accent : MapStyle.ink)
                        .accessibilityIdentifier("pattern.drill.result")
                    Text("你说的：" + attempt).font(.body).foregroundStyle(MapStyle.secondary)
                    HStack(alignment: .top) {
                        Text(drill.answer).font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(MapStyle.ink)
                        Spacer(minLength: 0)
                        playButton(id: "pattern.answer", label: "听标准说法") { speaker.toggle(id: "pattern.answer", text: drill.answer) }
                    }
                    Button { next(matched: matched) } label: {
                        Text((drillIndex ?? 0) + 1 < pattern.drills.count ? "下一句" : "完成").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                    .accessibilityIdentifier("pattern.drill.next")
                }
            } else {
                SpeakOrTypeField(prompt: "也可以打字") { attempt = $0 }
                Button("想不出来，看答案") { attempt = "" }
                    .frame(minHeight: 44).accessibilityIdentifier("pattern.drill.reveal")
            }
        }
    }

    private var summary: some View {
        Group {
            Label(grammarTitle == nil ? "今天的句型练完了" : "这一课练完了", systemImage: "checkmark.seal.fill").font(.title2.weight(.bold)).foregroundStyle(MapStyle.ink)
            Text("\(pattern.drills.count) 句里说对了 \(correct) 句。"
                 + (grammarTitle == nil ? "想再练，回首页点这一课的句型。" : "想再练，回语法课表再点这一课。"))
                .font(.body).foregroundStyle(MapStyle.secondary)
                .accessibilityIdentifier("pattern.summary")
            Button { dismiss() } label: { Text(grammarTitle == nil ? "回到今天的任务" : "回到语法课表").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("pattern.done")
        }
    }

    private func next(matched: Bool) {
        if let id = speaker.activeID { speaker.stop(id: id) }
        let total = correct + (matched ? 1 : 0)
        correct = total
        attempt = nil
        guard let index = drillIndex, index + 1 < pattern.drills.count else {
            journalData = StudyJournal.decode(journalData).updating(day: pattern.day) {
                $0.patternDoneAt = $0.patternDoneAt ?? .now
                $0.drillsCorrect = max($0.drillsCorrect ?? 0, total)
            }.encoded
            finished = true
            return
        }
        drillIndex = index + 1
    }

    private func playButton(id: String, label: String, action: @escaping () -> Bool) -> some View {
        Button { audioFailed = !action() } label: {
            Image(systemName: speaker.activeID == id ? "stop.circle.fill" : "speaker.wave.2.circle.fill")
                .font(.title2).foregroundStyle(MapStyle.accent).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain).accessibilityLabel(label)
        // The icon alone tells a sighted learner that the voice is speaking.
        .accessibilityValue(speaker.activeID == id ? "播放中" : "")
    }
}
