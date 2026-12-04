import Foundation

enum LearningAbility: String, Codable, CaseIterable, Identifiable {
    case choiceRecognition = "choice_recognition"
    case pronunciationSelfCheck = "pronunciation_self_check"
    case meaningRecall = "meaning_recall"
    case audioMeaning = "audio_meaning"
    case contextCuedProduction = "context_cued_production"

    var id: String { rawValue }
}

enum AnswerOutcome: String {
    case correct
    case incorrect
    case needsReview
}

enum ReviewGrade: String, Codable {
    case again
    case good
}

struct AnswerEvaluation {
    let outcome: AnswerOutcome
    let normalizedAnswer: String
    let usedAssistance: Bool
    let isIndependentEvidence: Bool
}
