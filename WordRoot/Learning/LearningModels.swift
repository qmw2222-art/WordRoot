import Foundation
import SwiftData

@Model
final class CourseDayRecord {
    @Attribute(.unique) var day: Int
    var step: Int
    var updatedAt: Date
    var completedAt: Date?
    // Nil identifies the pre-expansion course. The old row is projected without altering it on launch.
    var studiedIDs: [String]?

    func credited(in unit: CourseDay) -> Set<String> {
        if let studiedIDs { return Set(studiedIDs.map(WordSense.canonical)).intersection(unit.lessonIDs) }
        return completedAt == nil ? [] : Set(unit.wordIDs.prefix(unit.legacyWordCount))
    }

    func isFinished(in unit: CourseDay) -> Bool {
        completedAt != nil && credited(in: unit).isSuperset(of: unit.originalLessonIDs)
    }

    func position(in unit: CourseDay) -> Int {
        if studiedIDs == nil && (completedAt != nil || step > unit.legacyWordCount) {
            return unit.displayPosition(for: min(unit.legacyWordCount + 1, unit.originalLessonIDs.count + 1))
        }
        return unit.displayPosition(for: step)
    }

    init(day: Int, step: Int = 0, updatedAt: Date = .now, completedAt: Date? = nil) {
        self.day = day
        self.step = step
        self.updatedAt = updatedAt
        self.completedAt = completedAt
    }
}

@Model
final class ReviewCardRecord {
    @Attribute(.unique) var id: String
    var senseID: String
    var abilityRawValue: String
    var isWeakCard: Bool
    var stateData: Data
    var updatedAt: Date

    init(
        id: String,
        senseID: String,
        ability: LearningAbility,
        isWeakCard: Bool = false,
        state: ReviewScheduleState = ReviewScheduleState()
    ) throws {
        self.id = id
        self.senseID = senseID
        self.abilityRawValue = ability.rawValue
        self.isWeakCard = isWeakCard
        self.stateData = try JSONEncoder().encode(state)
        self.updatedAt = .now
    }

    init(snapshot: ReviewCardSnapshot) {
        id = snapshot.id
        senseID = snapshot.senseID
        abilityRawValue = snapshot.abilityRawValue
        isWeakCard = snapshot.isWeakCard
        stateData = snapshot.stateData
        updatedAt = snapshot.updatedAt
    }

    var state: ReviewScheduleState? {
        try? JSONDecoder().decode(ReviewScheduleState.self, from: stateData)
    }

    var ability: LearningAbility? {
        LearningAbility(rawValue: abilityRawValue)
    }
}

@Model
final class LearningAttemptRecord {
    @Attribute(.unique) var id: UUID
    var reviewAttemptID: UUID
    var senseID: String
    var abilityRawValue: String
    var firstAnswer: String
    var normalizedAnswer: String
    var outcomeRawValue: String
    var usedAssistance: Bool
    var independentEvidence: Bool
    var wasShownAnswer: Bool
    var answeredAt: Date
    var timeZoneIdentifier: String
    var assistanceKindRawValue: String?

    init(
        reviewAttemptID: UUID,
        senseID: String,
        ability: LearningAbility,
        firstAnswer: String,
        evaluation: AnswerEvaluation,
        wasShownAnswer: Bool,
        assistanceKindRawValue: String? = nil,
        answeredAt: Date = .now
    ) {
        self.id = UUID()
        self.reviewAttemptID = reviewAttemptID
        self.senseID = senseID
        self.abilityRawValue = ability.rawValue
        self.firstAnswer = firstAnswer
        self.normalizedAnswer = evaluation.normalizedAnswer
        self.outcomeRawValue = evaluation.outcome.rawValue
        self.usedAssistance = evaluation.usedAssistance
        self.independentEvidence = evaluation.isIndependentEvidence && !wasShownAnswer
        self.wasShownAnswer = wasShownAnswer
        self.answeredAt = answeredAt
        self.timeZoneIdentifier = TimeZone.current.identifier
        self.assistanceKindRawValue = assistanceKindRawValue
    }

    init(snapshot: AttemptSnapshot) {
        id = snapshot.id
        reviewAttemptID = snapshot.reviewAttemptID
        senseID = snapshot.senseID
        abilityRawValue = snapshot.abilityRawValue
        firstAnswer = snapshot.firstAnswer
        normalizedAnswer = snapshot.normalizedAnswer
        outcomeRawValue = snapshot.outcomeRawValue
        usedAssistance = snapshot.usedAssistance
        independentEvidence = snapshot.independentEvidence
        wasShownAnswer = snapshot.wasShownAnswer
        answeredAt = snapshot.answeredAt
        timeZoneIdentifier = snapshot.timeZoneIdentifier
        assistanceKindRawValue = snapshot.assistanceKindRawValue
    }
}
