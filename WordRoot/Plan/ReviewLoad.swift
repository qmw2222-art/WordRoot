import Foundation

/// How much new material the home screen offers while reviews are waiting.
enum ReviewLoad: Equatable {
    case normal
    /// More than two rounds of cards are waiting: fewer new words until the backlog shrinks.
    case lighter
    /// The first day back after a gap of three days or more: reviews only.
    case reviewOnly

    /// Due cards from which new words are cut back. Two full home rounds.
    static let debtThreshold = 2 * FamilyPracticeProgress.homeRoundLimit
    /// New words a day while the backlog is over the threshold.
    static let lighterNewWords = 6
    static let recoveryKey = "wordroot.plan.recoveryDay.v1"
    static let newWordsKey = "wordroot.plan.newWords.v1"

    static func stamp(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// `recoveryDay` is the day the learner came back and started reviewing; it stays a review day until midnight.
    static func current(dueCount: Int, journal: StudyJournal, recoveryDay: String, now: Date = .now) -> Self {
        #if DEBUG
        switch ProcessInfo.processInfo.environment["WORDROOT_TEST_REVIEW_LOAD"] {
        case "recovery": return .reviewOnly
        case "debt": return .lighter
        default: break
        }
        #endif
        if recoveryDay == stamp(now) || (dueCount > 0 && journal.isRecoveryDay(at: now)) { return .reviewOnly }
        return dueCount >= debtThreshold ? .lighter : .normal
    }

    /// The count is stored with its day, "2026-12-15:4", so it starts again every morning.
    static func newWords(in stored: String, on date: Date = .now) -> Int {
        let parts = stored.split(separator: ":")
        guard parts.count == 2, parts[0] == stamp(date) else { return 0 }
        return Int(parts[1]) ?? 0
    }

    static func addingNewWord(to stored: String, on date: Date = .now) -> String {
        stamp(date) + ":" + String(newWords(in: stored, on: date) + 1)
    }
}
