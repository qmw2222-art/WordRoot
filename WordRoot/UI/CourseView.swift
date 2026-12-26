import SwiftData
import SwiftUI

struct DelayedRecallRound: Identifiable {
    let id = UUID()
    let day: CourseDay
    let words: [Word]
    let completedAt: Date
    let stage: Int
    let credited: Set<String>
    let baseline: [String: Bool]
}

struct CourseView: View {
    @Query(sort: \CourseDayRecord.updatedAt, order: .reverse) private var storedLessons: [CourseDayRecord]
    private var records: [CourseDayRecord] { storedLessons.filter { course.day(forRecord: $0.day) != nil } }
    @Query(sort: \FamilyPracticeRecord.key) private var familyPractice: [FamilyPracticeRecord]
    @Query private var reviewCards: [ReviewCardRecord]
    @AppStorage(ReviewLoad.recoveryKey) private var recoveryDay = ""
    @AppStorage(ReviewLoad.newWordsKey) private var newWordsToday = ""
    @Binding var path: [Route]
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 48
    @State private var review: ReviewRound?
    @State private var delayedReview: DelayedRecallRound?
    @AppStorage(DelayedRecallJournal.storageKey) private var delayedRecallData = Data()
    @AppStorage(DelayedRecallJournal.baselineKey) private var baselineData = Data()
    @AppStorage(TransferJournal.storageKey) private var recallData = Data()
    private func nextRecall(at date: Date) -> CourseDay? {
        let journal = TransferJournal.decode(recallData)
        let today = Calendar.current.startOfDay(for: date)
        return records.compactMap { record -> (completed: Date, day: CourseDay)? in
            guard let finished = record.completedAt, finished < today,
                  let day = course.day(forRecord: record.day), record.isFinished(in: day),
                  journal[TransferJournal.key(day.unitID, later: true)]?.completed != true else { return nil }
            return (finished, day)
        }.min { ($0.completed, $0.day.id) < ($1.completed, $1.day.id) }?.day
    }
    @AppStorage("wordroot.course.autoGuide") private var autoGuide = true
    let course: DailyCourse
    let lexicon: Lexicon
    let studyDefaults: UserDefaults
    let openWord: (String) -> Void

    enum Route: Hashable {
        case discovery
        case recentUsage(Int, String, String)
        case phase(CoursePhase)
        case day(Int, fromBeginning: Bool = false)
        case pattern(Int)
        case listening(Int)
        case speaking(Int)
        case test(Int)
        case stage2
        case stage2Lesson(Int)
        case grammar
        case grammarLesson(Int)
        case reading
        case readingPassage(Int)
        case talks
        case talk(Int)
        case levelTests
        case levelTest(String)
    }

    private let stage2 = Stage2Course.bundled
    private let grammar = GrammarCourse.bundled
    private let reading = ReadingCourse.bundled
    private let talks = TalkCourse.bundled
    private let levelTests = LevelTestCourse.bundled

    private let content = DailyContent.bundled
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()

    /// The lesson whose pattern and dialogue are next: the last finished one until both are done, then today's.
    private var planDay: (day: Int, wordsFinished: Bool)? {
        let journal = StudyJournal.decode(journalData)
        if let last = completedDays.max() {
            let log = journal.days[last]
            let owed = (content.patterns[last] != nil && log?.patternDoneAt == nil)
                || (content.dialogues[last] != nil && log?.listeningDoneAt == nil)
            if owed || suggestedDay == nil { return (last, true) }
        }
        return suggestedDay.map { ($0.id, false) }
    }

    private var completedDays: Set<Int> {
        Set(records.compactMap { row in
            guard let day = course.day(forRecord: row.day), row.isFinished(in: day) else { return nil }
            return day.id
        })
    }

    private var suggestedDay: CourseDay? { course.nextStudyDay(in: records) }

    private func dueCount(at date: Date) -> Int {
        // Only cards the review round can show: a card left by a word that is no longer in the course must not hold lessons back.
        Set(reviewCards.filter { $0.ability == .meaningRecall && ($0.state?.card.due ?? .distantPast) <= date }
            .map { WordSense.canonical($0.senseID) }).filter { lexicon.word(id: $0) != nil }.count
    }

    /// Reviews come first: a backlog trims the new words, and the first day back has none.
    private func reviewLoad(at date: Date = .now) -> ReviewLoad {
        ReviewLoad.current(dueCount: dueCount(at: date), journal: StudyJournal.decode(journalData),
                           recoveryDay: recoveryDay, now: date)
    }

    private func startReview(_ words: [Word]) {
        let journal = StudyJournal.decode(journalData)
        // Reviewing counts as studying. The day the learner comes back stays a review day.
        if reviewLoad() == .reviewOnly { recoveryDay = ReviewLoad.stamp(.now) }
        journalData = journal.marking(.now).encoded
        review = ReviewRound(words: words)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 21) {
                    header
                    today
                    if let delayed = dueDelayedRecall {
                        Button { delayedReview = delayed } label: {
                            Label("开始第 \(delayed.stage) 天回访 · \(delayed.words.count) 个旧词", systemImage: "calendar.badge.clock")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent).tint(MapStyle.pine)
                        .accessibilityIdentifier("course.delayedRecall")
                    }
                    if let practice = discoveryWord {
                        NavigationLink(value: Route.discovery) {
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("拆词猜义").font(.subheadline.weight(.semibold))
                                    Text(practice.word.word).font(.system(.title2, design: .serif, weight: .bold))
                                }
                                Spacer()
                                Image(systemName: "chevron.right").accessibilityHidden(true)
                            }
                            .foregroundStyle(MapStyle.pine)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 13))
                        }.buttonStyle(.plain).accessibilityIdentifier("course.discovery")
                    }
                    if let recent = recentWordAttempt {
                        NavigationLink(value: Route.recentUsage(recent.day.id, recent.word.id, recent.key)) {
                            Label("回看 " + recent.word.word + " · " + recent.label, systemImage: "clock.arrow.circlepath")
                                .frame(minHeight: 44)
                        }.accessibilityIdentifier("course.recentWordAttempt")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("课程路线").font(.headline).foregroundStyle(MapStyle.pine)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(CoursePhase.allCases) { phase in
                            phaseCard(phase)
                        }
                        if let stage2 {
                            extraCard("第二阶段 · 常用词",
                                      detail: stage2.parts.count > 1
                                          ? "\(stage2.lessons.count) 课 · \(stage2.parts.map(\.shortTitle).joined(separator: "、"))"
                                          : "\(stage2.lessons.count) 课 · 百日课之外的日常用词",
                                      symbol: "text.book.closed", route: .stage2, identifier: "course.stage2")
                        }
                        if let grammar {
                            extraCard("语法", detail: "\(grammar.lessons.count) 课 · \(grammar.levels.map(\.title).joined(separator: "、")) · 先听例句，再开口说",
                                      symbol: "text.bubble", route: .grammar, identifier: "course.grammar")
                        }
                        if let reading {
                            extraCard("读一读，说一说", detail: "\(reading.passages.count) 篇短文 · 读完答题，再开口说几句",
                                      symbol: "doc.text", route: .reading, identifier: "course.reading")
                        }
                        if let talks {
                            extraCard("听一听，写一写", detail: "\(talks.talks.count) 段 · 先听后答题，再写几句",
                                      symbol: "headphones", route: .talks, identifier: "course.talks")
                        }
                        // The words of a level test are drawn from the second stage.
                        if let levelTests, stage2 != nil {
                            extraCard("水平测", detail: "\(levelTests.tests.map(\.level).joined(separator: "、")) 各一套 · 词汇、语法、听力、阅读",
                                      symbol: "checklist", route: .levelTests, identifier: "course.levelTests")
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 30)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(MapStyle.page.ignoresSafeArea())
            .navigationTitle("100 天英语")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .discovery:
                    if let practice = discoveryWord { HomeWordDiscovery(day: practice.day, word: practice.word) }
                case let .recentUsage(number, id, journalKey):
                    if let day = course[number], let word = lexicon.word(id: id) {
                        TransferPracticeView(day: day, later: false, meaningWord: word,
                                            showSavedAnswersByDefault: true, journalKeyOverride: journalKey)
                    }
                case .phase(let phase):
                    phaseDays(phase)
                case let .day(number, fromBeginning):
                    if let day = course[number], let family = lexicon.family(id: day.familyID) {
                        CourseLessonView(
                            day: day, fromBeginning: fromBeginning, isCurrentLesson: { path.last == route },
                            newWordLimit: reviewLoad() == .lighter ? ReviewLoad.lighterNewWords : nil,
                            newWordIDs: Set(day.lessonIDs.filter { course.firstDayBySense[$0] == day.id }),
                            nextFamily: course[number + 1].flatMap { lexicon.family(id: $0.familyID) },
                            family: family, lexicon: lexicon,
                            openWord: openWord, returnToCourse: { path.removeAll() },
                            nextDay: {
                                guard path.last == route else { return }
                                if course[number + 1] != nil {
                                    path.removeLast()
                                    if case .phase(let phase) = path.last, !phase.days.contains(number + 1) {
                                        path.removeLast()
                                    }
                                    path.append(.day(number + 1))
                                } else {
                                    path.removeAll()
                                }
                            }
                        )
                        .id(day.id)
                    }
                case .pattern(let number):
                    if let pattern = content.patterns[number] {
                        PatternLessonView(pattern: pattern)
                    }
                case .listening(let number):
                    if let dialogue = content.dialogues[number] {
                        ListeningView(dialogue: dialogue)
                    }
                case .speaking(let number):
                    SpeakingRoundView(day: number, lexicon: lexicon)
                case .stage2:
                    if let stage2 { Stage2ListView(course: stage2, lexicon: lexicon) }
                case .stage2Lesson(let number):
                    if let stage2, let lesson = stage2[number] {
                        Stage2LessonView(
                            lesson: lesson, lexicon: lexicon, hasNext: stage2[number + 1] != nil,
                            nextLesson: {
                                // The next lesson takes this one's place, so Back still leads to the list.
                                guard path.last == route else { return }
                                path[path.count - 1] = .stage2Lesson(number + 1)
                            },
                            backToList: { if path.last == route { path.removeLast() } }
                        )
                        .id(number)
                    }
                case .grammar:
                    if let grammar { GrammarListView(course: grammar) }
                case .grammarLesson(let number):
                    if let lesson = grammar?[number] {
                        PatternLessonView(pattern: lesson, grammarTitle: "\(grammar?.level(of: lesson) ?? "") 语法 · 第 \(number) 课")
                    }
                case .reading:
                    if let reading { ReadingListView(course: reading) }
                case .readingPassage(let number):
                    if let passage = reading?[number] {
                        ReadingLessonView(passage: passage)
                    }
                case .talks:
                    if let talks { TalkListView(course: talks) }
                case .talk(let number):
                    if let talk = talks?[number] {
                        TalkLessonView(talk: talk)
                    }
                case .levelTests:
                    if let levelTests { LevelTestListView(course: levelTests) }
                case .levelTest(let level):
                    if let test = levelTests?[level], let stage2 {
                        LevelTestView(test: test, lexicon: lexicon, stage2: stage2)
                    }
                case .test(let stage):
                    AssessmentView(stage: stage, lexicon: lexicon,
                                   entryPool: stage == 0 ? AssessmentView.entrySample(from: course, lexicon: lexicon) : [])
                }
            }
        }
        .sheet(item: $review) { MemoryCardsSheet(words: $0.words, lexicon: lexicon, family: $0.family, isHomeReview: $0.family == nil) }
        .sheet(item: $delayedReview) { round in
            NavigationStack {
                DelayedRecallView(day: round.day, words: round.words, completedAt: round.completedAt, stage: round.stage,
                                  credited: round.credited, baseline: round.baseline)
            }
        }
    }

    private var dueDelayedRecall: DelayedRecallRound? {
        let journal = DelayedRecallJournal.decode(delayedRecallData)
        let baseline = DelayedRecallJournal.baselineMarks(baselineData)
        let completed = records.compactMap { record -> (CourseDay, CourseDayRecord, Date)? in
            guard let day = course.day(forRecord: record.day), let finished = record.completedAt,
                  record.isFinished(in: day) else { return nil }
            return (day, record, finished)
        }.sorted { $0.2 < $1.2 }
        for (day, record, completedAt) in completed {
            let credited = record.credited(in: day)
            let candidates = DelayedRecallSchedule.eligibleWords(day: day, lexicon: lexicon, credited: credited, baseline: baseline)
            var words = Array(candidates.prefix(3))
            guard !words.isEmpty, let ageStage = DelayedRecallJournal.dueStage(completedAt: completedAt, now: .now) else { continue }
            let weekIncomplete = DelayedRecallSchedule.completedCount(day: day, stage: 7, words: words, journal: journal) < words.count
                || DelayedRecallSchedule.hasUnansweredMigration(day: day, credited: credited, journal: journal)
            let hasWeekAttempt = words.contains {
                journal.entries[DelayedRecallSchedule.key(day: day, stage: 7, wordID: $0.id)]?.completedAt != nil
            }
            let stage = ageStage == 30 && hasWeekAttempt && weekIncomplete ? 7 : ageStage
            if stage == 30 {
                words = DelayedRecallSchedule.monthSample(day: day, candidates: candidates, journal: journal,
                                                                completedAt: completedAt, now: .now)
                guard !words.isEmpty else { continue }
            }
            let done = DelayedRecallSchedule.completedCount(day: day, stage: stage, words: words, journal: journal)
            let migrationDue = stage == 7 && DelayedRecallSchedule.hasUnansweredMigration(day: day, credited: credited, journal: journal)
            if done < words.count || migrationDue {
                return DelayedRecallRound(day: day, words: words, completedAt: completedAt, stage: stage,
                                          credited: credited, baseline: baseline)
            }
        }
        return nil
    }

    private var recentWordAttempt: (day: CourseDay, word: Word, label: String, key: String)? {
        let rows = TransferJournal.decode(recallData).compactMap { key, value -> (Date, CourseDay, Word, String, String)? in
            guard let date = value.practicedAt, let split = key.firstIndex(of: "."),
                  let unit = Int(key[..<split]) else { return nil }
            guard let id = TransferJournal.meaningWordID(for: key, unit: unit) else { return nil }
            guard let word = lexicon.word(id: id),
                  let day = course.days.first(where: { $0.unitID == unit && $0.lessonIDs.contains(id) }) else { return nil }
            let label = value.ownSentence != nil ? "我写的例句" : (value.firstAnswer != nil ? "我的解释" : "口头尝试")
            return (date, day, word, label, key)
        }
        return rows.max(by: { $0.0 < $1.0 }).map { ($0.1, $0.2, $0.3, $0.4) }
    }

    private var discoveryWord: (day: CourseDay, word: Word)? {
        // When a learner already knows the stem, offer a word from the lesson they are taking.
        if let day = suggestedDay, let row = records.first(where: { $0.day == day.recordID }) {
            let learned = row.credited(in: day)
            if let next = day.words(in: lexicon).first(where: { $0.canInferMeaning(credited: learned) }) { return (day, next) }
        }
        guard let word = lexicon.word(id: "drink.drinkable"),
              let day = course.days.first(where: { $0.lessonIDs.contains(word.id) })
                    ?? (try? DailyCourse.bundled.get())?.days.first(where: { $0.lessonIDs.contains(word.id) }) else { return nil }
        return (day, word)
    }

    private var pendingReview: FamilyPracticeProgress? {
        guard let saved = familyPractice.first(where: { $0.key == FamilyPracticeProgress.homeReviewKey }) else { return nil }
        return try? saved.progress(in: lexicon)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("100 天英语")
                .font(.title2.weight(.semibold))
                .foregroundStyle(MapStyle.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("course.title")
            Divider()
        }
    }

    private var today: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Cards that are due come before the new lesson.
            HomeLearningProgress(lexicon: lexicon, course: course, lessons: records,
                                 studyDefaults: studyDefaults, completedDayCount: completedDays.count,
                                 pendingReview: pendingReview, part: .due, start: startReview)
            if let day = suggestedDay, let family = lexicon.family(id: day.familyID) {
                let words = day.words(in: lexicon)
                let step = records.first { $0.day == day.recordID }?.position(in: day) ?? 0
                let current = words.indices.contains(step - 1) ? words[step - 1] : nil
                let finishedWords = step > words.count
                let learned = records.first { $0.day == day.recordID }?.credited(in: day) ?? []
                HStack(alignment: .firstTextBaseline) {
                    Text("第 \(day.id) 天").accessibilityIdentifier("course.suggestedDay")
                    Text(family.courseGroupLabel(for: current))
                        .accessibilityIdentifier("course.currentGroupName")
                }.font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(finishedWords ? day.title : (current?.word ?? family.root))
                        .font(.system(size: headlineSize, weight: .bold, design: .serif))
                        .foregroundStyle(MapStyle.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("course.currentWord")
                    if finishedWords {
                        Text("本课小结").font(.title3)
                    } else if let current {
                        if !current.canInferMeaning(credited: learned) {
                            Text(current.primaryMeaning).font(.title2)
                        }
                    } else {
                        Text(family.meaning).font(.title2)
                    }
                }.padding(.vertical, 6)
                let teachingStep = day.teachingPosition(for: step)
                if let group = day.studyGroup(at: max(1, teachingStep)) {
                    let covered = records.first { $0.day == day.recordID }?.credited(in: day) ?? []
                    let labels = group.filter { $0 >= teachingStep && ($0 == teachingStep || !covered.contains(day.teachingOrder[$0 - 1])) }
                        .compactMap { lexicon.word(id: day.teachingOrder[$0 - 1])?.lessonLabel(credited: covered) }
                    if !labels.isEmpty {
                        Text((step == 0 ? "先学 " : "这组接着学 ") + labels.joined(separator: "、") + "。")
                            .font(.subheadline).accessibilityIdentifier("course.focus")
                    }
                } else {
                    Text(course.loadDescription(for: day)).font(.subheadline)
                }
                let load = finishedWords ? ReviewLoad.normal : reviewLoad()
                let learnedToday = ReviewLoad.newWords(in: newWordsToday)
                if load == .reviewOnly {
                    Text("隔了几天没学。今天只复习到期的词，新课明天接着学。")
                        .font(.subheadline).accessibilityIdentifier("home.reviewOnly")
                } else if load == .lighter, learnedToday >= ReviewLoad.lighterNewWords {
                    Text("到期的词还有不少。今天的 \(ReviewLoad.lighterNewWords) 个新词学完了，先把上面到期的词复习掉，再学新的。")
                        .font(.subheadline).accessibilityIdentifier("home.newWordsPaused")
                } else {
                    if load == .lighter {
                        Text("到期的词比较多，今天新词先学 \(ReviewLoad.lighterNewWords - learnedToday) 个。")
                            .font(.subheadline).accessibilityIdentifier("home.lighter")
                    }
                    NavigationLink(value: Route.day(day.id)) {
                        HStack {
                            Text(startTitle(day: day, words: words, step: step))
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.right").accessibilityHidden(true)
                        }
                        .font(.headline)
                        .foregroundStyle(MapStyle.onAccent)
                        .padding(.horizontal, 15)
                        .frame(minHeight: 48)
                        .background(MapStyle.accent, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("course.start")
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { lessonOptions(day: day, step: step) }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 2) { lessonOptions(day: day, step: step) }
                    }
                }
            } else {
                Label("100 天课程已完成", systemImage: "checkmark.seal.fill")
                    .font(.title2.weight(.bold))
                Text("回到下面的课程路线，就能重温任何一组词。")
            }
            if let plan = planDay {
                DailyPlanSection(day: plan.day, wordsFinished: plan.wordsFinished,
                                 completedDayCount: completedDays.count, newLearner: records.isEmpty, content: content)
            }
            Divider().padding(.top, 6)
            TimelineView(.everyMinute) { tick in
                if let day = nextRecall(at: tick.date) {
                    NavigationLink { TransferPracticeView(day: day, later: true) } label: {
                        Label("第 \(day.id) 天 · 换个条件再试", systemImage: "bubble.left.and.text.bubble.right")
                            .frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityIdentifier("home.transfer")
                }
            }
            HomeLearningProgress(lexicon: lexicon, course: course, lessons: records,
                                 studyDefaults: studyDefaults, completedDayCount: completedDays.count,
                                 pendingReview: pendingReview, start: startReview)
            ForEach(familyPractice.filter { $0.key != FamilyPracticeProgress.homeReviewKey }, id: \.key) { saved in
                if let progress = try? saved.progress(in: lexicon),
                   let first = progress.targetIDs.first, let family = lexicon.entry(id: first)?.family {
                    Button {
                        review = ReviewRound(words: progress.targetIDs.compactMap { lexicon.word(id: $0) },
                                             family: family)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("继续 \(family.root) 听音卡 · 第 \(progress.nextIndex + 1) 张",
                                  systemImage: "speaker.wave.2")
                                .font(.headline)
                            if progress.targetIDs.count < family.words.count, let word = lexicon.word(id: first) {
                                Text("\(word.studyLabel) 等 \(progress.targetIDs.count) 个词").font(.footnote)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 15).frame(minHeight: 48)
                        .foregroundStyle(MapStyle.pine)
                        .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.resumeCards." + saved.key)
                }
            }

        }
        .foregroundStyle(MapStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func startTitle(day: CourseDay, words: [Word], step: Int) -> String {
        if step == 0 { return day.id == 1 ? "跟我学第一课" : "跟我学第 \(day.id) 天" }
        if step <= words.count {
            let word = words[step - 1], learned = records.first { $0.day == day.recordID }?.credited(in: day) ?? []
            return "继续学 " + (word.canInferMeaning(credited: learned) ? word.word : word.studyLabel)
        }
        return "继续第 \(day.id) 天的小结"
    }

    @ViewBuilder private func lessonOptions(day: CourseDay, step: Int) -> some View {
        if step > 0 {
            NavigationLink(value: Route.day(day.id, fromBeginning: true)) {
                Label(day.id == 1 ? "从头跟学第一课" : "从头跟学这一天", systemImage: "arrow.counterclockwise")
                    .font(.subheadline).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("course.restart")
        }
        Button { autoGuide.toggle() } label: {
            Label(autoGuide ? "自动带读已开启" : "自动带读已关闭",
                  systemImage: autoGuide ? "speaker.wave.2" : "speaker.slash")
                .font(.subheadline).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityHint(autoGuide ? "轻点后可安静地看文字" : "轻点后会在课里自动播放示范")
        .accessibilityIdentifier("course.autoVoice")
    }

    private func phaseCard(_ phase: CoursePhase) -> some View {
        NavigationLink(value: Route.phase(phase)) {
            VStack(spacing: 0) {
                HStack(spacing: 13) {
                    Image(systemName: phase.symbol)
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(MapStyle.tintSurface, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(phase.title).font(.headline)
                        Text("第 \(phase.days.lowerBound)–\(phase.days.upperBound) 天 · \(phase.topics)")
                            .font(.footnote)
                            .foregroundStyle(MapStyle.secondary)
                    }
                    Spacer(minLength: 5)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(MapStyle.pine)
                .padding(.vertical, 9)
                Divider()
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("course.phase.\(phase.rawValue)")
    }

    /// The way into a part of the course that lies outside the 100 days.
    private func extraCard(_ title: String, detail: String, symbol: String, route: Route, identifier: String) -> some View {
        NavigationLink(value: route) {
            VStack(spacing: 0) {
                HStack(spacing: 13) {
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(MapStyle.tintSurface, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(MapStyle.secondary)
                    }
                    Spacer(minLength: 5)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(MapStyle.pine)
                .padding(.vertical, 9)
                Divider()
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func phaseDays(_ phase: CoursePhase) -> some View {
        List {
            Section {
                ForEach(phase.days.compactMap { course[$0] }) { day in
                    NavigationLink(value: Route.day(day.id)) {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(
                                "第 \(day.id) 天 · \(day.title)",
                                systemImage: completedDays.contains(day.id) ? "checkmark.circle.fill" : "circle"
                            )
                            .font(.headline)
                            .foregroundStyle(MapStyle.pine)
                            Text(day.taughtFamilyIDs.prefix(day.wordIDs.count).compactMap { lexicon.word(id: $0)?.word }.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(MapStyle.secondary)
                        }
                        .padding(.vertical, 7)
                    }
                    .listRowBackground(MapStyle.surface)
                    .accessibilityValue(completedDays.contains(day.id) ? "已完成" : "")
                    .accessibilityIdentifier("course.day.\(day.id)")
                }
            } header: {
                Text(phase.topics)
            }
        }
        .scrollContentBackground(.hidden)
        .background(MapStyle.page)
        .navigationTitle(phase.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension DailyCourse {
    /// Both home and the first visit to the map use the most recently opened unfinished lesson.
    func nextStudyDay(in recentRecords: [CourseDayRecord]) -> CourseDay? {
        var completed: Set<Int> = []
        for record in recentRecords {
            guard let lesson = day(forRecord: record.day) else { continue }
            if !record.isFinished(in: lesson) { return lesson }
            completed.insert(lesson.id)
        }
        return days.first { !completed.contains($0.id) }
    }
}

private struct HomeWordDiscovery: View {
    let day: CourseDay
    let word: Word
    @State private var revealed = false
    @State private var practicing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                StudyCard(word: word, prefix: "discovery", soundID: "discovery." + word.id, inferenceRevealed: revealed) {
                    Text(word.example).font(.system(.title3, design: .serif))
                    Text(word.translation).foregroundStyle(MapStyle.secondary)
                    SpeechButton(id: "discovery.example", text: word.example, label: "听例句", identifier: "discovery.exampleAudio")
                }
                Button(revealed ? "合上词卡，换一句试试" : "看词义") {
                    if revealed { practicing = true } else { revealed = true }
                }
                .buttonStyle(.borderedProminent).tint(MapStyle.pine)
                .accessibilityIdentifier(revealed ? "discovery.trySentence" : "discovery.reveal")
            }.padding(20).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle("拆词猜义").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .navigationDestination(isPresented: $practicing) {
            TransferPracticeView(day: day, later: false, meaningWord: word)
        }
    }
}

extension WordFamily {
    func courseGroupLabel(for word: Word?) -> String {
        if let word, !words.contains(where: { $0.id == word.id }) { return "日常表达" }
        return root + " 词族"
    }
}
