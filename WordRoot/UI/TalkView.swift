import SwiftUI

/// The listening talks, level by level.
struct TalkListView: View {
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    let course: TalkCourse

    var body: some View {
        let logs = StudyJournal.decode(journalData).days
        List {
            ForEach(course.levels, id: \.self) { level in
                let talks = course.talks(of: level)
                let finished = talks.filter { Self.mark(logs[TalkCourse.journalDay(of: $0)]) == .done }.count
                Section {
                    ForEach(talks) { talk in
                        let mark = Self.mark(logs[TalkCourse.journalDay(of: talk)])
                        NavigationLink(value: CourseView.Route.talk(talk.number)) {
                            VStack(alignment: .leading, spacing: 5) {
                                Label("第 \(talk.number) 段 · \(talk.titleTranslation)", systemImage: mark.symbol)
                                    .font(.headline).foregroundStyle(MapStyle.pine)
                                Text("\(talk.kind) · \(talk.title)").font(.subheadline).foregroundStyle(MapStyle.secondary)
                            }
                            .padding(.vertical, 7)
                        }
                        .listRowBackground(MapStyle.surface)
                        .accessibilityValue(mark.rawValue)
                        .accessibilityIdentifier("talks.talk.\(talk.number)")
                    }
                } header: {
                    Text("\(level) · 已完成 \(finished) / \(talks.count) 段").accessibilityIdentifier("talks.completedCount.\(level)")
                } footer: {
                    if level == course.levels.last { Text("每段先听、答 3 道题，再看原文，最后写几句。") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MapStyle.page)
        .navigationTitle("听一听，写一写")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// How far the learner got with a talk. The raw value is read out by VoiceOver.
    enum Mark: String {
        case unheard = ""
        case heard = "听过，还没写"
        case done = "已完成"

        var symbol: String {
            switch self {
            case .unheard: return "circle"
            case .heard: return "circle.lefthalf.filled"
            case .done: return "checkmark.circle.fill"
            }
        }
    }

    static func mark(_ log: StudyJournal.DayLog?) -> Mark {
        guard let log, log.listeningDoneAt != nil else { return .unheard }
        return log.writingDoneAt == nil ? .heard : .done
    }
}

/// Listen without the text, answer three questions, read what was said, then write a few sentences.
struct TalkLessonView: View {
    let talk: ListeningTalk

    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var showChinese = false
    @State private var choices: [Int: Int] = [:]
    @State private var checked = false
    @State private var draft = ""
    @State private var written: String?
    @State private var audioFailed = false
    @FocusState private var writingFocused: Bool

    private var correctCount: Int { talk.questions.indices.filter { choices[$0] == talk.questions[$0].answer }.count }
    private var draftWords: Int { SpokenText.words(draft).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(talk.kind).font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.pine)
                    Text(talk.title).font(.system(.title, design: .serif, weight: .bold)).foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("talks.title")
                    Text(talk.titleTranslation).font(.body).foregroundStyle(MapStyle.secondary)
                }
                Button {
                    audioFailed = !speaker.toggle(id: "talks.all", dialogue: talk.sentences.map(\.text))
                } label: {
                    Label(speaker.activeID == "talks.all" ? "停止" : (checked ? "再听一遍" : "听一遍"),
                          systemImage: speaker.activeID == "talks.all" ? "stop.fill" : "play.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("talks.play")
                if audioFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote).foregroundStyle(MapStyle.secondary) }
                if !checked {
                    Text("先听，不看原文。可以多听几遍，答完题再看原文。").font(.subheadline).foregroundStyle(MapStyle.secondary)
                }
                Divider()
                questions
                if checked {
                    Divider()
                    transcript
                    Divider()
                    writing
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 640).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle("\(talk.level) · 第 \(talk.number) 段").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .onDisappear { speaker.stop(id: "talks.all") }
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("听懂了吗").font(.headline).foregroundStyle(MapStyle.pine)
            ForEach(Array(talk.questions.enumerated()), id: \.offset) { number, question in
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
                        .accessibilityIdentifier("talks.q\(number).option\(index)")
                    }
                }
            }
            if checked {
                Text("答对 \(correctCount) / \(talk.questions.count) 题").font(.headline).foregroundStyle(MapStyle.ink)
                    .accessibilityIdentifier("talks.score")
            } else {
                Button(action: check) { Text("对答案，看原文").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                    .buttonStyle(.bordered).tint(MapStyle.accent)
                    .disabled(choices.count < talk.questions.count)
                    .accessibilityIdentifier("talks.check")
            }
        }
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("原文").font(.headline).foregroundStyle(MapStyle.pine)
                Spacer(minLength: 0)
                Button(showChinese ? "收起中文" : "看中文") { showChinese.toggle() }
                    .font(.subheadline.weight(.semibold)).tint(MapStyle.accent).frame(minHeight: 44)
                    .accessibilityIdentifier("talks.chinese")
            }
            ForEach(Array(talk.sentences.enumerated()), id: \.offset) { index, sentence in
                VStack(alignment: .leading, spacing: 3) {
                    Text(sentence.text).font(.system(.body, design: .serif)).lineSpacing(4).foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("talks.sentence.\(index)")
                    if showChinese {
                        Text(sentence.translation).font(.subheadline).foregroundStyle(MapStyle.secondary)
                    }
                }
            }
        }
    }

    private var writing: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("写一写").font(.headline).foregroundStyle(MapStyle.pine)
            Text(talk.writing.prompt).font(.title3.weight(.semibold)).foregroundStyle(MapStyle.ink)
                .accessibilityIdentifier("talks.prompt")
            VStack(alignment: .leading, spacing: 4) {
                Text("用英语写三到五句，可以这样开头：").font(.subheadline).foregroundStyle(MapStyle.secondary)
                ForEach(talk.writing.hints, id: \.self) { hint in
                    Text(hint).font(.system(.body, design: .serif)).foregroundStyle(MapStyle.ink)
                }
            }
            if let written {
                VStack(alignment: .leading, spacing: 6) {
                    Text("你写了 \(SpokenText.words(written).count) 个词").font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                        .accessibilityIdentifier("talks.count")
                    Text(written).font(.system(.body, design: .serif)).lineSpacing(4).foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("talks.written")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("参考写法").font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                    Text(talk.writing.sample.map(\.text).joined(separator: " "))
                        .font(.system(.body, design: .serif)).lineSpacing(5).foregroundStyle(MapStyle.ink)
                        .accessibilityIdentifier("talks.sample")
                    Text(talk.writing.sample.map(\.translation).joined())
                        .font(.subheadline).lineSpacing(3).foregroundStyle(MapStyle.secondary)
                }
                Button { dismiss() } label: { Text("回到列表").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                    .accessibilityIdentifier("talks.done")
            } else {
                TextField("在这里写", text: $draft, axis: .vertical)
                    .lineLimit(4...10)
                    .font(.system(.body, design: .serif))
                    .padding(12)
                    .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(MapStyle.line))
                    .focused($writingFocused)
                    .accessibilityIdentifier("talks.draft")
                    // Return starts a new line here, so the keyboard needs its own way out:
                    // the button below the draft sits behind it.
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("完成") { writingFocused = false }
                                .accessibilityIdentifier("talks.keyboardDone")
                        }
                    }
                Button(action: submit) { Text("写好了，看参考写法").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                    .disabled(draftWords == 0)
                    .accessibilityIdentifier("talks.submit")
            }
        }
    }

    private func check() {
        checked = true
        let score = correctCount
        journalData = StudyJournal.decode(journalData).updating(day: TalkCourse.journalDay(of: talk)) {
            $0.listeningDoneAt = $0.listeningDoneAt ?? .now
            $0.listeningCorrect = max($0.listeningCorrect ?? 0, score)
        }.encoded
    }

    /// Writing counts once something was written. The sample is shown only after that.
    private func submit() {
        let count = draftWords
        guard count > 0 else { return }
        written = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        journalData = StudyJournal.decode(journalData).updating(day: TalkCourse.journalDay(of: talk)) {
            $0.writingDoneAt = $0.writingDoneAt ?? .now
            $0.writingWords = max($0.writingWords ?? 0, count)
        }.encoded
    }
}
