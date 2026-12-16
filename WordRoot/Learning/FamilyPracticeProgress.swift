import Foundation
import SwiftData

struct ListeningQuestion: Codable, Identifiable {
    let id: UUID
    let wordID: String
    let options: [String]
    let retryDate: Date?

    init(wordID: String, options: [String], retryDate: Date? = nil) {
        id = UUID()
        self.wordID = wordID
        self.options = options
        self.retryDate = retryDate
    }

    var audioID: String { "cards.listen." + id.uuidString }
}

struct FamilyPracticeProgress: Codable {
    static let homeReviewKey = "home.due"
    static let homeRoundLimit = 20

    let questions: [ListeningQuestion]
    let nextIndex: Int
    let missed: Set<String>
    let spelling: Bool
    var showChoices: Bool?
    var usedHint: Bool?
    var unsure: Bool?
    var feedbackVisible: Bool?
    var recordedAnswer: String?
    var feedbackDate: Date?
    var firstSubmitted: String?
    var feedbackKind: String?
    var pendingRecall: Bool?
    var recallDraft: String?
    var showStructureHint: Bool?
    var usedStructureHint: Bool?
    var usedChoiceHint: Bool?

    var targetIDs: [String] {
        questions.filter { $0.retryDate == nil }.map(\.wordID)
    }

    static func key(familyID: String, targets: [String]) -> String {
        ([familyID] + targets.sorted()).joined(separator: "|")
    }

    func isValid(for key: String, in lexicon: Lexicon) -> Bool {
        let targets = targetIDs
        let allowed: Set<String>
        if key == Self.homeReviewKey {
            guard (1...Self.homeRoundLimit).contains(targets.count) else { return false }
            // Second-stage words come due like any other, so a saved round may hold them.
            // A round saved before a second-stage word was renamed still holds its old id.
            allowed = lexicon.familySenseIDs.union(lexicon.basicWords.keys).union(lexicon.stage2Words.keys)
                .union(WordSense.americanStage2.keys)
        } else {
            guard let familyID = key.components(separatedBy: "|").first,
                  let family = lexicon.family(id: familyID),
                  key == Self.key(familyID: familyID, targets: targets) else { return false }
            allowed = Set(family.words.map(\.id))
        }
        let repeated = questions.filter { $0.retryDate != nil }.map(\.wordID)
        return (0..<questions.count).contains(nextIndex)
            && Set(targets).count == targets.count && Set(targets).isSubset(of: allowed)
            && Set(repeated) == missed && repeated.count == missed.count && missed.isSubset(of: targets)
            && Set(questions.map(\.id)).count == questions.count
            && questions.allSatisfy {
                (1...4).contains($0.options.count) && Set($0.options).count == $0.options.count
                    && $0.options.contains($0.wordID) && Set($0.options).isSubset(of: allowed)
            }
    }
}

@Model
final class FamilyPracticeRecord {
    @Attribute(.unique) var key: String
    var payload: Data

    init(key: String, payload: Data) {
        self.key = key
        self.payload = payload
    }

    func progress(in lexicon: Lexicon) throws -> FamilyPracticeProgress? {
        let progress = try JSONDecoder().decode(FamilyPracticeProgress.self, from: payload)
        return progress.isValid(for: key, in: lexicon) ? progress : nil
    }

    static func fetch(_ key: String, in context: ModelContext) throws -> FamilyPracticeRecord? {
        var request = FetchDescriptor<FamilyPracticeRecord>(predicate: #Predicate { $0.key == key })
        request.fetchLimit = 1
        return try context.fetch(request).first
    }
}
