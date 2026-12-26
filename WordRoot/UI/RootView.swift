import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var speaker: SpeechPlayer
    @Environment(\.modelContext) private var context
    @State private var migrationFailed = false
    @State private var tab: Tab = .course
    @State private var requestedWord: String?
    @State private var learningSession = UUID()
    @State private var coursePath: [CourseView.Route] = []
    @State private var mapPath: [FamilyMapView.Route] = []
    @Query(sort: \CourseDayRecord.updatedAt, order: .reverse) private var courseRecords: [CourseDayRecord]

    let studyDefaults: UserDefaults

    init(studyDefaults: UserDefaults) {
        self.studyDefaults = studyDefaults
        _speaker = State(initialValue: SpeechPlayer(defaults: studyDefaults))
    }

    private func mergeEarlierRecords() {
        do {
            try CourseReview.mergeLegacySenses(in: context)
            try Stage2Course.bundled?.adoptRenamedWords(in: context)
            if context.hasChanges { try context.save() }
        } catch {
            context.rollback()
            migrationFailed = true
        }
    }

    private enum Tab: Hashable {
        case course, map, history, settings
    }

    var body: some View {
        switch Lexicon.bundled {
        case .success(let lexicon):
            let course = (try? DailyCourse.bundled.get())?.preservingLegacyRecords(Set(courseRecords.map(\.day)))
            TabView(selection: $tab) {
                Group {
                    if let course {
                        CourseView(path: $coursePath, course: course, lexicon: lexicon, studyDefaults: studyDefaults) { id in
                            requestedWord = id
                            tab = .map
                        }
                    } else {
                        ContentUnavailableView("无法载入课程", systemImage: "book",
                                               description: Text("应用内的课程文件缺失或损坏。"))
                    }
                }
                .id(learningSession)
                .tabItem { Label("课程", systemImage: "book") }
                .tag(Tab.course)
                FamilyMapView(path: $mapPath, lexicon: lexicon, course: course,
                              suggestedFamilyID: course?.nextStudyDay(in: courseRecords)?.familyID, requestedWord: $requestedWord)
                    .id(learningSession)
                    .tabItem { Label("地图", systemImage: "map") }
                    .tag(Tab.map)
                HistoryView(lexicon: lexicon, course: course)
                    .tabItem { Label("记录", systemImage: "chart.bar.xaxis") }
                    .tag(Tab.history)
                NavigationStack {
                    DataSettingsView(studyDefaults: studyDefaults) {
                        requestedWord = nil
                        coursePath.removeAll()
                        mapPath.removeAll()
                        learningSession = UUID()
                    }
                }
                    .tabItem { Label("设置", systemImage: "gearshape") }
                    .tag(Tab.settings)
            }
            .environment(speaker)
            .task { mergeEarlierRecords() }
            .alert("旧版复习记录暂未整理完成", isPresented: $migrationFailed) {
                Button("重试") { mergeEarlierRecords() }
                Button("稍后再试", role: .cancel) {}
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background, let id = speaker.activeID { speaker.stop(id: id) }
            }
            .tint(MapStyle.pine)
        case .failure:
            ContentUnavailableView("无法加载词根地图", systemImage: "map", description: Text("应用内的词汇文件缺失或损坏。"))
        }
    }
}

private struct HistoryView: View {
    @Query(sort: \LearningAttemptRecord.answeredAt, order: .reverse) private var records: [LearningAttemptRecord]
    @Query(sort: \CourseDayRecord.updatedAt, order: .reverse) private var lessons: [CourseDayRecord]
    let lexicon: Lexicon
    let course: DailyCourse?
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()

    @ViewBuilder private var planSummary: some View {
        let journal = StudyJournal.decode(journalData)
        if !journal.studiedOn.isEmpty {
            Section("本周") {
                let week = Calendar.current.dateInterval(of: .weekOfYear, for: .now)
                let logs = journal.days.values
                let inWeek: (Date?) -> Bool = { date in date.map { week?.contains($0) == true } ?? false }
                Text("学了 \(journal.studiedThisWeek(at: .now)) 天" + (journal.calendarDay(at: .now).map { " · 开始后的第 \($0) 天" } ?? ""))
                    .font(.headline).accessibilityIdentifier("history.week")
                Text("句型 \(logs.filter { inWeek($0.patternDoneAt) }.count) 课 · 听对话 \(logs.filter { inWeek($0.listeningDoneAt) }.count) 段 · 开口说 \(logs.filter { inWeek($0.speakingDoneAt) }.count) 轮")
                    .font(.subheadline).foregroundStyle(MapStyle.secondary)
            }.listRowBackground(MapStyle.page)
        }
        if !journal.tests.isEmpty {
            Section("阶段测") {
                ForEach(journal.tests.sorted { $0.day > $1.day }) { test in
                    let level = LevelTestCourse.level(ofJournalDay: test.day)
                    let taken = " · \(test.takenAt.formatted(date: .abbreviated, time: .omitted))"
                    VStack(alignment: .leading, spacing: 4) {
                        if let level {
                            // A level test is kept under a day past the course, and has four parts.
                            Text("\(level) 水平测").font(.headline)
                            Text(LevelScore(test).parts.map { "\($0.name) \($0.correct)/\($0.total)" }.joined(separator: " · ") + taken)
                                .font(.footnote).foregroundStyle(MapStyle.secondary)
                        } else {
                            Text(test.day == 0 ? "入学测" : (test.day >= 100 ? "结业测" : "第 \(test.day) 天")).font(.headline)
                            Text("单词 \(test.wordsCorrect)/\(test.wordsTotal)" + (test.sentencesTotal > 0 ? " · 句子 \(test.sentencesCorrect)/\(test.sentencesTotal)" : "") + taken)
                                .font(.footnote).foregroundStyle(MapStyle.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("history.test.\(test.day)")
                }
            }.listRowBackground(MapStyle.page)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                planSummary
                if let course, !lessons.isEmpty {
                    Section("课程进度") {
                        ForEach(lessons) { record in
                            if let day = course.day(forRecord: record.day) {
                                Label {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("第 \(day.id) 天 · \(day.title)").font(.headline)
                                        Text(record.isFinished(in: day) ? "已完成" : "学习中")
                                            .font(.footnote).foregroundStyle(MapStyle.secondary)
                                    }
                                } icon: {
                                    Image(systemName: record.isFinished(in: day) ? "checkmark.circle" : "book")
                                        .foregroundStyle(MapStyle.accent)
                                }.padding(.vertical, 4)
                            } else if CourseDay.dayRange.contains(record.day) {
                                Text("旧版场景课 · 第 \(record.day) 天").foregroundStyle(.secondary)
                            } else if let lesson = Stage2Course.bundled?.lesson(forRecord: record.day) {
                                Label {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("第二阶段 · 第 \(lesson.lesson) 课 · \(lesson.title)").font(.headline)
                                        Text(record.completedAt != nil ? "已完成" : "学习中")
                                            .font(.footnote).foregroundStyle(MapStyle.secondary)
                                    }
                                } icon: {
                                    Image(systemName: record.completedAt != nil ? "checkmark.circle" : "book")
                                        .foregroundStyle(MapStyle.accent)
                                }
                                .padding(.vertical, 4)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("history.stage2.\(lesson.lesson)")
                            }
                        }
                    }.listRowBackground(MapStyle.page)
                }
                if !records.isEmpty {
                    Section("词汇作答") {
                        ForEach(records) { record in
                            VStack(alignment: .leading, spacing: 5) {
                                if let word = lexicon.word(id: record.senseID) {
                                    Text(record.abilityRawValue == LearningAbility.choiceRecognition.rawValue
                                         ? "\(word.word) · \(word.meaning)" : word.word)
                                        .font(.system(.title3, design: .serif, weight: .semibold)).foregroundStyle(MapStyle.ink).accessibilityIdentifier("history.word." + record.senseID)
                                }
                                Text(answerDescription(record))
                                    .accessibilityIdentifier("history.result." + record.senseID)
                                Text("\(abilityName(record.abilityRawValue)) · \(record.answeredAt.formatted())")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }.listRowBackground(MapStyle.page)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(MapStyle.page)
            .overlay {
                // A grammar lesson or a passage is logged in the journal only, and it is a record too.
                if records.isEmpty && lessons.isEmpty && StudyJournal.decode(journalData).studiedOn.isEmpty {
                    ContentUnavailableView("还没有学习记录", systemImage: "chart.bar.xaxis")
                }
            }
            .navigationTitle("学习记录")
        }
    }

    private func answerDescription(_ record: LearningAttemptRecord) -> String {
        guard record.abilityRawValue == LearningAbility.choiceRecognition.rawValue else {
            return "作答：\(record.firstAnswer)"
        }
        let context = record.wasShownAnswer ? "回练时" : "第一次"
        switch record.outcomeRawValue {
        case "correct": return context + "选对了“" + record.firstAnswer + "”"
        case "incorrect" where record.firstAnswer == "想不起来": return context + "没想起来"
        case "incorrect": return context + "选错了，当时选了“" + record.firstAnswer + "”"
        default: return "当时的作答是“" + record.firstAnswer + "”"
        }
    }

    private func abilityName(_ raw: String) -> String {
        switch LearningAbility(rawValue: raw) {
        case .choiceRecognition: "记忆卡选择"
        case .pronunciationSelfCheck: "发音自查"
        case .meaningRecall: "词义回忆"
        case .audioMeaning: "听音识义"
        case .contextCuedProduction: "语境填词"
        case nil: "未知题型"
        }
    }
}
