import Foundation
import SwiftData

struct LearningSnapshot: Codable {
    let formatVersion: Int
    let exportedAt: Date
    let reviewCards: [ReviewCardSnapshot]
    let attempts: [AttemptSnapshot]
    let courseDays: [CourseDaySnapshot]?
    var familyRounds: [FamilyRoundBackup]? = nil
    var dueReview: Data? = nil
    var familyCursors: [String: String]? = nil
    var spokenPractice: [String: Data]? = nil
    var savedRounds: [FamilyRoundBackup] {
        var all = familyRounds ?? []
        if let dueReview {
            all.append(FamilyRoundBackup(key: FamilyPracticeProgress.homeReviewKey, payload: dueReview))
        }
        return all
    }
}

struct FamilyRoundBackup: Codable {
    let key: String
    let payload: Data
}

struct CourseDaySnapshot: Codable {
    let day: Int
    let step: Int
    let updatedAt: Date
    let completedAt: Date?
    var studiedIDs: [String]? = nil
}

struct ReviewCardSnapshot: Codable {
    let id: String
    let senseID: String
    let abilityRawValue: String
    let isWeakCard: Bool
    let stateData: Data
    let updatedAt: Date
}

struct AttemptSnapshot: Codable {
    let id: UUID
    let reviewAttemptID: UUID
    let senseID: String
    let abilityRawValue: String
    let firstAnswer: String
    let normalizedAnswer: String
    let outcomeRawValue: String
    let usedAssistance: Bool
    let independentEvidence: Bool
    let wasShownAnswer: Bool
    let answeredAt: Date
    let timeZoneIdentifier: String
    var assistanceKindRawValue: String? = nil
}

enum BackupError: Error {
    case unsupportedVersion
    case invalidSnapshot
}

@MainActor
enum BackupService {
    static let formatVersion = 9

    static func export(from context: ModelContext, defaults: UserDefaults = .standard) throws -> Data {
        let cards = try context.fetch(FetchDescriptor<ReviewCardRecord>()).map {
            ReviewCardSnapshot(
                id: $0.id,
                senseID: $0.senseID,
                abilityRawValue: $0.abilityRawValue,
                isWeakCard: $0.isWeakCard,
                stateData: $0.stateData,
                updatedAt: $0.updatedAt
            )
        }
        let attempts = try context.fetch(FetchDescriptor<LearningAttemptRecord>()).map {
            AttemptSnapshot(
                id: $0.id,
                reviewAttemptID: $0.reviewAttemptID,
                senseID: $0.senseID,
                abilityRawValue: $0.abilityRawValue,
                firstAnswer: $0.firstAnswer,
                normalizedAnswer: $0.normalizedAnswer,
                outcomeRawValue: $0.outcomeRawValue,
                usedAssistance: $0.usedAssistance,
                independentEvidence: $0.independentEvidence,
                wasShownAnswer: $0.wasShownAnswer,
                answeredAt: $0.answeredAt,
                timeZoneIdentifier: $0.timeZoneIdentifier,
                assistanceKindRawValue: $0.assistanceKindRawValue
            )
        }
        let courseDays = try context.fetch(FetchDescriptor<CourseDayRecord>()).map {
            CourseDaySnapshot(day: $0.day, step: $0.step, updatedAt: $0.updatedAt, completedAt: $0.completedAt, studiedIDs: $0.studiedIDs)
        }
        let rounds = try context.fetch(FetchDescriptor<FamilyPracticeRecord>()).map { FamilyRoundBackup(key: $0.key, payload: $0.payload) }
        let cursors = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("wordroot.familyStudy.") }.compactMapValues { $0 as? String }
        return try JSONEncoder().encode(
            LearningSnapshot(
                formatVersion: formatVersion,
                exportedAt: .now,
                reviewCards: cards,
                attempts: attempts,
                courseDays: courseDays,
                familyRounds: rounds.filter { $0.key != FamilyPracticeProgress.homeReviewKey },
                dueReview: rounds.first { $0.key == FamilyPracticeProgress.homeReviewKey }?.payload,
                familyCursors: cursors,
                spokenPractice: defaults.dictionaryRepresentation().filter { validPracticeKey($0.key) }.compactMapValues { $0 as? Data }
            )
        )
    }

    static func validate(_ data: Data) throws -> LearningSnapshot {
        guard let snapshot = try? JSONDecoder().decode(LearningSnapshot.self, from: data) else {
            throw BackupError.invalidSnapshot
        }
        guard (1...formatVersion).contains(snapshot.formatVersion) else {
            throw BackupError.unsupportedVersion
        }
        let courseDays = snapshot.courseDays ?? []
        let course = (try? DailyCourse.bundled.get())?.preservingLegacyRecords(Set(courseDays.map(\.day)))
        let stage2 = Stage2Course.bundled
        guard Set(snapshot.reviewCards.map(\.id)).count == snapshot.reviewCards.count,
              Set(snapshot.attempts.map(\.id)).count == snapshot.attempts.count,
              snapshot.reviewCards.allSatisfy({
                  !$0.senseID.isEmpty && $0.id == $0.senseID + ":" + $0.abilityRawValue &&
                  LearningAbility(rawValue: $0.abilityRawValue) != nil &&
                  (try? JSONDecoder().decode(ReviewScheduleState.self, from: $0.stateData)) != nil
              }),
              snapshot.attempts.allSatisfy({
                  LearningAbility(rawValue: $0.abilityRawValue) != nil && AnswerOutcome(rawValue: $0.outcomeRawValue) != nil
              }),
              snapshot.formatVersion == 1 || snapshot.courseDays != nil,
              Set(courseDays.map(\.day)).count == courseDays.count,
              courseDays.allSatisfy({
                  if CourseDay.dayRange.contains($0.day) { return (0...5).contains($0.step) }
                  if Stage2Course.records.contains($0.day) {
                      guard snapshot.formatVersion >= 8, let lesson = stage2?.lesson(forRecord: $0.day) else { return false }
                      let ids = $0.studiedIDs ?? []
                      // A finished lesson has been through every card.
                      // A lesson that has lost a word since may carry the step of its longer form.
                      return (0...max(lesson.wordIDs.count, Stage2Course.largestLesson)).contains($0.step)
                          && ($0.completedAt == nil || $0.step >= lesson.wordIDs.count)
                          && Set(ids).count == ids.count && Set(ids.map(WordSense.canonical)).isSubset(of: lesson.wordIDs)
                  }
                  guard snapshot.formatVersion >= 3, let unit = course?.day(forRecord: $0.day) else { return false }
                  // Build 57 wrote the first backups that can hold a lesson of its edition.
                  if CourseDay.trimmedRecords.contains($0.day), snapshot.formatVersion < 9 { return false }
                  if CourseDay.dailyStartRecords.contains($0.day), snapshot.formatVersion < 7 || $0.studiedIDs == nil {
                      return false
                  }
                  if CourseDay.plannedRecords.contains($0.day), snapshot.formatVersion < 6 || $0.studiedIDs == nil {
                      return false
                  }
                  if let ids = $0.studiedIDs {
                      return snapshot.formatVersion >= 4 && (0...unit.maxStoredStep).contains($0.step)
                          && Set(ids).count == ids.count && Set(ids.map(WordSense.canonical)).isSubset(of: unit.lessonIDs)
                  }
                  return (0...(unit.legacyWordCount + 1)).contains($0.step)
              }) else {
            throw BackupError.invalidSnapshot
        }
        let rounds = snapshot.savedRounds
        if !rounds.isEmpty {
            guard snapshot.formatVersion >= 5, snapshot.dueReview == nil || snapshot.formatVersion >= 8,
                  Set(rounds.map(\.key)).count == rounds.count,
                  let lexicon = try? Lexicon.bundled.get(),
                  rounds.allSatisfy({ item in
                      guard let round = try? JSONDecoder().decode(FamilyPracticeProgress.self, from: item.payload) else { return false }
                      return round.isValid(for: item.key, in: lexicon)
                  }) else { throw BackupError.invalidSnapshot }
        }
        if let cursors = snapshot.familyCursors, !cursors.isEmpty {
            guard snapshot.formatVersion >= 5, let lexicon = try? Lexicon.bundled.get(),
                  cursors.allSatisfy({ key, cursor in
                      guard key.hasPrefix("wordroot.familyStudy."),
                            let family = lexicon.family(id: String(key.dropFirst("wordroot.familyStudy.".count))) else { return false }
                      return cursor.isEmpty || cursor == "finished" || family.words.contains { $0.id == cursor }
                  }) else { throw BackupError.invalidSnapshot }
        }
        if let practice = snapshot.spokenPractice {
            guard snapshot.formatVersion >= 8, practice.allSatisfy({ key, value in
                guard validPracticeKey(key) else { return false }
                if key == TransferJournal.storageKey {
                    guard let journal = try? JSONDecoder().decode([String: TransferEntry].self, from: value) else { return false }
                    guard let lexicon = try? Lexicon.bundled.get() else { return false }
                    return journal.keys.allSatisfy { TransferJournal.isValidKey($0, lexicon: lexicon) }
                }
                if key == DelayedRecallJournal.storageKey {
                    return (try? JSONDecoder().decode(DelayedRecallJournal.self, from: value)) != nil
                }
                if key == StudyJournal.storageKey {
                    return (try? JSONDecoder().decode(StudyJournal.self, from: value)) != nil
                }
                if key == DelayedRecallJournal.baselineKey {
                    return (try? JSONDecoder().decode([String: Bool].self, from: value)) != nil
                }
                return (try? JSONDecoder().decode([String: String].self, from: value)) != nil
            }) else { throw BackupError.invalidSnapshot }
        }
        return snapshot
    }

    static func restore(_ data: Data, into context: ModelContext, defaults: UserDefaults = .standard) throws {
        let snapshot = try validate(data)
        do {
            try replace(with: snapshot, context: context)
            try CourseReview.mergeLegacySenses(in: context)
            try context.save()
            replaceFamilyCursors(with: snapshot.familyCursors ?? [:], defaults: defaults)
            replacePractice(with: snapshot.spokenPractice ?? [:], defaults: defaults)
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func validPracticeKey(_ key: String) -> Bool {
        if key == TransferJournal.storageKey { return true }
        if key == DelayedRecallJournal.storageKey { return true }
        if key == DelayedRecallJournal.baselineKey { return true }
        if key == StudyJournal.storageKey { return true }
        let prefix = "wordroot.talk."
        guard key.hasPrefix(prefix), let unit = Int(key.dropFirst(prefix.count)) else { return false }
        return CourseDay.dayRange.contains(unit) && key == prefix + String(unit)
    }

    static func replacePractice(with values: [String: Data], defaults: UserDefaults) {
        for key in defaults.dictionaryRepresentation().keys where validPracticeKey(key) { defaults.removeObject(forKey: key) }
        for (key, value) in values { defaults.set(value, forKey: key) }
    }

    static func replaceFamilyCursors(with cursors: [String: String], defaults: UserDefaults) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("wordroot.familyStudy.") {
            defaults.removeObject(forKey: key)
        }
        for (key, cursor) in cursors { defaults.set(cursor, forKey: key) }
    }

    static func clearLearningRows(in context: ModelContext) throws {
        try context.fetch(FetchDescriptor<LearningAttemptRecord>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<ReviewCardRecord>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<CourseDayRecord>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<FamilyPracticeRecord>()).forEach(context.delete)
    }

    private static func replace(with snapshot: LearningSnapshot, context: ModelContext) throws {
        try clearLearningRows(in: context)
        for item in snapshot.savedRounds {
            context.insert(FamilyPracticeRecord(key: item.key, payload: item.payload))
        }
        for item in snapshot.reviewCards {
            context.insert(ReviewCardRecord(snapshot: item))
        }
        for day in snapshot.courseDays ?? [] {
            let record = CourseDayRecord(day: day.day, step: day.step, updatedAt: day.updatedAt, completedAt: day.completedAt)
            record.studiedIDs = day.studiedIDs
            context.insert(record)
        }
        for item in snapshot.attempts {
            context.insert(LearningAttemptRecord(snapshot: item))
        }
    }
}
