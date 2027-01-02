import SwiftUI

/// The reading passages, level by level.
struct ReadingListView: View {
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    let course: ReadingCourse

    var body: some View {
        let logs = StudyJournal.decode(journalData).days
        List {
            ForEach(course.levels, id: \.self) { level in
                let passages = course.passages(of: level)
                let finished = passages.filter { Self.mark(logs[ReadingCourse.journalDay(of: $0)]) == .done }.count
                Section {
                    ForEach(passages) { passage in
                        let mark = Self.mark(logs[ReadingCourse.journalDay(of: passage)])
                        NavigationLink(value: CourseView.Route.readingPassage(passage.number)) {
                            VStack(alignment: .leading, spacing: 5) {
                                Label("第 \(passage.number) 篇 · \(passage.titleTranslation)", systemImage: mark.symbol)
                                    .font(.headline).foregroundStyle(MapStyle.pine)
                                Text(passage.title).font(.subheadline).foregroundStyle(MapStyle.secondary)
                            }
                            .padding(.vertical, 7)
                        }
                        .listRowBackground(MapStyle.surface)
                        .accessibilityValue(mark.rawValue)
                        .accessibilityIdentifier("reading.passage.\(passage.number)")
                    }
                } header: {
                    Text("\(level) · 已完成 \(finished) / \(passages.count) 篇").accessibilityIdentifier("reading.completedCount.\(level)")
                } footer: {
                    if level == course.levels.last { Text("每篇先读短文、答 3 道题，再就一个话题开口说几句。") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MapStyle.page)
        .navigationTitle("读一读，说一说")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// How far the learner got with a passage. The raw value is read out by VoiceOver.
    enum Mark: String {
        case unread = ""
        case read = "已读，还没说"
        case done = "已完成"

        var symbol: String {
            switch self {
            case .unread: return "circle"
            case .read: return "circle.lefthalf.filled"
            case .done: return "checkmark.circle.fill"
            }
        }
    }

    static func mark(_ log: StudyJournal.DayLog?) -> Mark {
        guard let log, log.readingDoneAt != nil else { return .unread }
        return log.speakingDoneAt == nil ? .read : .done
    }
}

/// Read the passage, answer three questions about it, then talk about its topic.
struct ReadingLessonView: View {
    let passage: ReadingPassage

    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var showChinese = false
    @State private var choices: [Int: Int] = [:]
    @State private var checked = false
    /// The questions were answered on an earlier visit, and how many were right then.
    @State private var earlierScore: Int?
    @State private var attempt: String?
    @State private var audioFailed = false
    @State private var sampleFailed = false

    private var correctCount: Int { passage.questions.indices.filter { choices[$0] == passage.questions[$0].answer }.count }
    /// The topic waits for the questions the first time only.
    private var revealed: Bool { checked || earlierScore != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(passage.title).font(.system(.title, design: .serif, weight: .bold)).foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("reading.title")
                    Text(passage.titleTranslation).font(.body).foregroundStyle(MapStyle.secondary)
                }
                HStack(spacing: 12) {
                    Button {
                        audioFailed = !speaker.toggle(id: "reading.all", dialogue: passage.sentences.map(\.text))
                    } label: {
                        Label { Text(speaker.activeID == "reading.all" ? "停止" : "听全文") } icon: {
                            SoundIcon(id: "reading.all", idle: "play.fill", active: "stop.fill")
                        }
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered).tint(MapStyle.accent)
                    .soundState(of: "reading.all").accessibilityIdentifier("reading.play")
                    .prepares(passage.sentences.map(\.text))
                    Button { showChinese.toggle() } label: {
                        Text(showChinese ? "收起中文" : "看中文").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered).tint(MapStyle.accent)
                    .accessibilityIdentifier("reading.chinese")
                }
                if audioFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote).foregroundStyle(MapStyle.secondary) }
                text
                Divider()
                if !checked, let earlierScore {
                    Text("这一篇读过了，上次答对 \(earlierScore) / \(passage.questions.count) 题。说一说在下面，题目可以再做一遍。")
                        .font(.subheadline).foregroundStyle(MapStyle.secondary)
                        .accessibilityIdentifier("reading.earlier")
                }
                questions
                if revealed {
                    Divider()
                    topic
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 640).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle("\(passage.level) · 第 \(passage.number) 篇").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .onAppear(perform: restore)
        .onDisappear { if let id = speaker.activeID, id.hasPrefix("reading.") { speaker.stop(id: id) } }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(passage.paragraphs.enumerated()), id: \.offset) { index, paragraph in
                VStack(alignment: .leading, spacing: 6) {
                    Text(paragraph.map(\.text).joined(separator: " "))
                        .font(.system(.body, design: .serif)).lineSpacing(5).foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("reading.paragraph.\(index)")
                    if showChinese {
                        Text(paragraph.map(\.translation).joined())
                            .font(.subheadline).lineSpacing(3).foregroundStyle(MapStyle.secondary)
                            .accessibilityIdentifier("reading.translation.\(index)")
                    }
                }
            }
        }
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("读懂了吗").font(.headline).foregroundStyle(MapStyle.pine)
            ForEach(Array(passage.questions.enumerated()), id: \.offset) { number, question in
                VStack(alignment: .leading, spacing: 8) {
                    Text(question.question).font(.headline).foregroundStyle(MapStyle.ink)
                    ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                        Button { if !checked { choices[number] = index } } label: {
                            HStack {
                                Text(option).foregroundStyle(MapStyle.ink).multilineTextAlignment(.leading)
                                Spacer()
                                if checked, index == question.answer {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(MapStyle.accent)
                                } else if checked, choices[number] == index {
                                    Image(systemName: "xmark.circle").foregroundStyle(.red)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 48)
                            .background(choices[number] == index ? MapStyle.tintSurface : MapStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(MapStyle.line))
                        }
                        .buttonStyle(.plain)
                        // The tint and the marks are for the eye. VoiceOver is told the same.
                        .accessibilityAddTraits(choices[number] == index ? .isSelected : [])
                        .accessibilityValue(!checked ? "" : (index == question.answer ? "正确答案" : (choices[number] == index ? "选错了" : "")))
                        .accessibilityIdentifier("reading.q\(number).option\(index)")
                    }
                }
            }
            if checked {
                Text("答对 \(correctCount) / \(passage.questions.count) 题").font(.headline).foregroundStyle(MapStyle.ink)
                    .accessibilityIdentifier("reading.score")
            } else {
                Button(action: check) { Text("对答案").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                    .disabled(choices.count < passage.questions.count)
                    .accessibilityIdentifier("reading.check")
            }
        }
    }

    private var topic: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("说一说").font(.headline).foregroundStyle(MapStyle.pine)
            Text(passage.topic.prompt).font(.title3.weight(.semibold)).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("reading.topic")
            VStack(alignment: .leading, spacing: 4) {
                Text("用英语说四五句，可以这样开头：").font(.subheadline).foregroundStyle(MapStyle.secondary)
                ForEach(passage.topic.hints, id: \.self) { hint in
                    Text(hint).font(.system(.body, design: .serif)).foregroundStyle(MapStyle.ink)
                }
            }
            if let attempt {
                if !attempt.isEmpty {
                    Text("你说了 \(SpokenText.words(attempt).count) 个词：" + attempt).font(.body).foregroundStyle(MapStyle.secondary)
                        .accessibilityIdentifier("reading.attempt")
                }
                sample
                // The microphone stops at the first pause, so a learner adds one sentence at a time.
                SpeakOrTypeField(prompt: attempt.isEmpty ? "也可以打字" : "接着说，也可以打字") { said(in: $0) }
                Button { dismiss() } label: { Text("回到短文列表").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                    .accessibilityIdentifier("reading.done")
            } else {
                SpeakOrTypeField(prompt: "也可以打字") { said(in: $0) }
                Button("先看参考说法") { attempt = "" }
                    .frame(minHeight: 44).accessibilityIdentifier("reading.reveal")
            }
        }
    }

    private var sample: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("参考说法").font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                Spacer(minLength: 0)
                Button {
                    sampleFailed = !speaker.toggle(id: "reading.sample", dialogue: passage.topic.sample.map(\.text))
                } label: {
                    SoundIcon(id: "reading.sample", idle: "speaker.wave.2.circle.fill", active: "stop.circle.fill")
                        .font(.title2).foregroundStyle(MapStyle.accent).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel("听参考说法").soundState(of: "reading.sample")
                .prepares(passage.topic.sample.map(\.text))
            }
            Text(passage.topic.sample.map(\.text).joined(separator: " "))
                .font(.system(.body, design: .serif)).lineSpacing(5).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("reading.sample")
            Text(passage.topic.sample.map(\.translation).joined())
                .font(.subheadline).lineSpacing(3).foregroundStyle(MapStyle.secondary)
            if sampleFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote).foregroundStyle(MapStyle.secondary) }
        }
    }

    private func check() {
        checked = true
        // Answered again after the right answers were shown: the score of the first time stays.
        guard earlierScore == nil else { return }
        let score = correctCount
        journalData = StudyJournal.decode(journalData).updating(day: ReadingCourse.journalDay(of: passage)) {
            $0.readingDoneAt = $0.readingDoneAt ?? .now
            $0.readingCorrect = max($0.readingCorrect ?? 0, score)
        }.encoded
    }

    /// Coming back to a passage: the topic does not wait for the questions a second time.
    private func restore() {
        guard !checked, let log = StudyJournal.decode(journalData).days[ReadingCourse.journalDay(of: passage)],
              log.readingDoneAt != nil else { return }
        earlierScore = log.readingCorrect ?? 0
    }

    /// Talking about the topic counts as a round of speaking. Looking at the sample does not.
    private func said(in words: String) {
        let all = [attempt ?? "", words].filter { !$0.isEmpty }.joined(separator: " ")
        let count = SpokenText.words(all).count
        guard count > 0 else { return }
        attempt = all
        journalData = StudyJournal.decode(journalData).updating(day: ReadingCourse.journalDay(of: passage)) {
            $0.speakingDoneAt = $0.speakingDoneAt ?? .now
            $0.speakingSaid = max($0.speakingSaid ?? 0, count)
        }.encoded
    }
}
