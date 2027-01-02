import Foundation

/// What the learner did outside the word cards: the plan, the daily pattern and listening, and tests.
struct StudyJournal: Codable, Equatable {
    static let storageKey = "wordroot.plan.journal.v1"
    static let minuteChoices = [30, 45, 60]
    static let lapseDays = 3
    static let stageTestInterval = 10

    struct DayLog: Codable, Equatable {
        var patternDoneAt: Date?
        var drillsCorrect: Int?
        var listeningDoneAt: Date?
        var listeningCorrect: Int?
        var speakingDoneAt: Date?
        var speakingSaid: Int?
        /// A reading passage: its questions were answered, and how many were right.
        var readingDoneAt: Date?
        var readingCorrect: Int?
        /// What was written after a listening talk, and how many words it had.
        var writingDoneAt: Date?
        var writingWords: Int?
        /// The sentences themselves, so that coming back to the talk shows them again beside the sample.
        var writingText: String?
        /// Sentences that were begun and not handed in before the learner left the talk.
        var writingDraft: String?
    }

    struct TestResult: Codable, Equatable, Identifiable {
        var id: String { kind + "." + String(day) }
        let kind: String
        let day: Int
        let takenAt: Date
        let wordsCorrect: Int
        let wordsTotal: Int
        let sentencesCorrect: Int
        let sentencesTotal: Int
        let weakWordIDs: [String]
        /// A level test also has a talk that is heard and a passage that is read,
        /// and names the grammar lessons of the gaps that were missed. Its gaps are counted as its sentences.
        var listeningCorrect: Int?
        var listeningTotal: Int?
        var readingCorrect: Int?
        var readingTotal: Int?
        var weakLessons: [Int]?
    }

    var startedAt: Date?
    var dailyMinutes = 45
    var reminderEnabled = false
    var reminderHour = 20
    var reminderMinute = 0
    var days: [Int: DayLog] = [:]
    var tests: [TestResult] = []
    var studiedOn: [String] = []
    var producedAt: [String: Date] = [:]

    static func decode(_ data: Data) -> Self {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    private static func stamp(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func marking(_ date: Date, calendar: Calendar = .current) -> Self {
        var copy = self
        let today = Self.stamp(date, calendar: calendar)
        if copy.startedAt == nil { copy.startedAt = date }
        if copy.studiedOn.last != today { copy.studiedOn.append(today) }
        return copy
    }

    func updating(day: Int, at date: Date = .now, _ change: (inout DayLog) -> Void) -> Self {
        var copy = marking(date)
        var log = copy.days[day] ?? DayLog()
        change(&log)
        copy.days[day] = log
        return copy
    }

    /// Whole days since the last session. Nil before the first one.
    func daysAway(at date: Date, calendar: Calendar = .current) -> Int? {
        guard let last = studiedOn.last else { return nil }
        let today = Self.stamp(date, calendar: calendar)
        guard last != today else { return 0 }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.dateFormat = "yyyy-MM-dd"
        guard let then = formatter.date(from: last) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: then), to: calendar.startOfDay(for: date)).day
    }

    /// After a long gap the day opens with review only.
    func isRecoveryDay(at date: Date, calendar: Calendar = .current) -> Bool {
        (daysAway(at: date, calendar: calendar) ?? 0) >= Self.lapseDays
    }

    func studiedThisWeek(at date: Date, calendar: Calendar = .current) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return 0 }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.dateFormat = "yyyy-MM-dd"
        return studiedOn.compactMap(formatter.date(from:)).filter(week.contains).count
    }

    /// The calendar day of the plan, counted from the first session.
    func calendarDay(at date: Date, calendar: Calendar = .current) -> Int? {
        guard let startedAt else { return nil }
        let passed = calendar.dateComponents([.day], from: calendar.startOfDay(for: startedAt),
                                             to: calendar.startOfDay(for: date)).day ?? 0
        return passed + 1
    }

    /// The stage test that is owed once this many lessons are finished.
    func pendingStageTest(completedDays: Int) -> Int? {
        let stage = completedDays / Self.stageTestInterval * Self.stageTestInterval
        guard stage > 0, !tests.contains(where: { $0.day == stage }) else { return nil }
        return stage
    }
}
