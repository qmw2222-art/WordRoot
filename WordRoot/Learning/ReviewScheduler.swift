import Foundation
import FSRS

struct ReviewScheduleState: Codable, Equatable {
    var card: Card
    var algorithmVersion: String
    var lastAttemptID: UUID?

    init(now: Date = .now) {
        self.card = FSRSDefaults().createEmptyCard(now: now)
        self.algorithmVersion = "FSRS-6.0.0"
    }
}

enum ReviewScheduler {
    private static let scheduler = FSRS(parameters: FSRSParameters(
        w: FSRSDefaults.defaultWv6,
        enableFuzz: false,
        enableShortTerm: false
    ))

    static func schedule(
        state: ReviewScheduleState,
        grade: ReviewGrade,
        attemptID: UUID,
        now: Date = .now
    ) throws -> ReviewScheduleState {
        guard state.lastAttemptID != attemptID else { return state }
        let rating: Rating
        switch grade {
        case .again: rating = .again
        case .hard: rating = .hard
        case .good: rating = .good
        }
        let result = try scheduler.next(card: state.card, now: now, grade: rating)
        return ReviewScheduleState(
            card: result.card,
            algorithmVersion: "FSRS-6.0.0",
            lastAttemptID: attemptID
        )
    }

}

extension ReviewScheduleState {
    init(card: Card, algorithmVersion: String, lastAttemptID: UUID?) {
        self.card = card
        self.algorithmVersion = algorithmVersion
        self.lastAttemptID = lastAttemptID
    }
}
