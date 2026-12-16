#if DEBUG
import Foundation
import SwiftData

/// Build 57 (days 16-100 teach at most 13 new words). Only called from the isolated UI-test container.
/// A failed check throws, and the test run then shows 「测试数据无法载入」.
@MainActor
enum TrimmedCourseFixture {
    static func prepare(_ name: String, container: ModelContainer, defaults: UserDefaults) throws {
        let context = ModelContext(container)
        let course = try DailyCourse.bundled.get()
        // Every lesson as builds 53-56 taught it.
        let paced = course.preservingLegacyRecords(Set(CourseDay.pacedRecords))
        guard paced.days.allSatisfy({ CourseDay.pacedRecords.contains($0.recordID) }) else { throw BackupError.invalidSnapshot }
        switch name {
        case "new": try checkNewLearner(course: course, paced: paced)
        case "backup": try checkBackups(course: course, paced: paced, defaults: defaults)
        case "aliases": try seedAliasCards(in: context, defaults: defaults)
        case "aliases-merged": try checkMergedCards(in: context)
        default:
            guard name.hasPrefix("paced-"), let count = Int(name.dropFirst("paced-".count)), (1..<100).contains(count) else {
                throw BackupError.invalidSnapshot
            }
            try prepareReturningLearner(finished: count, course: course, paced: paced, context: context)
        }
    }

    private static func newWords(on number: Int, of course: DailyCourse) -> Int {
        course[number]?.lessonIDs.filter { course.firstDayBySense[$0] == number }.count ?? .max
    }

    // (a) Someone who starts now gets the lighter days under the new record numbers.
    private static func checkNewLearner(course: DailyCourse, paced: DailyCourse) throws {
        let fresh = course.preservingLegacyRecords([])
        let ids = fresh.days.flatMap(\.lessonIDs)
        guard fresh.days.allSatisfy({ CourseDay.trimmedRecords.contains($0.recordID) }),
              Set(fresh.days.map(\.recordID)).count == CourseDay.dayRange.count,
              newWords(on: 1, of: fresh) == 8, newWords(on: 2, of: fresh) == 12,
              (16...100).allSatisfy({ newWords(on: $0, of: fresh) <= 13 }),
              newWords(on: 31, of: paced) == 20, newWords(on: 31, of: fresh) == 13,
              // The first two weeks keep their lists.
              (1...15).allSatisfy({ fresh[$0]?.lessonIDs == paced[$0]?.lessonIDs }),
              // A derivative left the lessons; an everyday word moved from day 17 to day 49.
              paced[31]?.lessonIDs.contains("duc.conductor") == true, !ids.contains("duc.conductor"),
              paced[17]?.lessonIDs.contains("basic.big") == true, fresh[17]?.lessonIDs.contains("basic.big") == false,
              fresh[49]?.lessonIDs.contains("basic.big") == true,
              // No everyday word is lost, and help, work and respect are each one word.
              Set(ids).isSuperset(of: paced.days.flatMap(\.lessonIDs).filter { $0.hasPrefix("basic.") }),
              !ids.contains("basic.help"), !ids.contains("basic.work"), !ids.contains("basic.respect"),
              ids.contains("help.help"), ids.contains("work.work"), ids.contains("spect.respect") else {
            throw BackupError.invalidSnapshot
        }
    }

    // (b) Lessons opened in builds 53-56 keep their cards and saved step. The others follow the new plan.
    private static func prepareReturningLearner(finished count: Int, course: DailyCourse, paced: DailyCourse,
                                                context: ModelContext) throws {
        let opened = Array(paced.days.prefix(count + 1))
        let records = Set(opened.map(\.recordID))
        let mixed = course.preservingLegacyRecords(records)
        let taught = Set(opened.flatMap(\.lessonIDs))
        guard let current = opened.last, current.lessonIDs.count >= 5 else { throw BackupError.invalidSnapshot }
        let step = current.storedStep(for: 5)
        for (old, new) in zip(opened, mixed.days) {
            guard new.recordID == old.recordID, new.lessonIDs == old.lessonIDs, new.maxStoredStep == old.maxStoredStep,
                  (0...old.lastStep).allSatisfy({ new.storedStep(for: $0) == old.storedStep(for: $0) }) else {
                throw BackupError.invalidSnapshot
            }
        }
        for (index, day) in mixed.days.enumerated().dropFirst(count + 1) {
            let planned = Set(course.days[index].lessonIDs)
            let bridge = WordSense.canonical(day.bridge.basicID)
            guard CourseDay.trimmedRecords.contains(day.recordID), Set(day.lessonIDs).count == day.lessonIDs.count,
                  planned.isSuperset(of: day.lessonIDs),
                  // A word the kept lessons taught comes up again only where that lesson always had it.
                  Set(day.lessonIDs).intersection(taught).subtracting([bridge]).isSubset(of: paced.days[index].lessonIDs),
                  newWords(on: day.id, of: mixed) <= 13 else { throw BackupError.invalidSnapshot }
        }
        guard Set(mixed.days.flatMap(\.lessonIDs)).isSuperset(of: course.days.flatMap(\.lessonIDs)),
              mixed.day(forRecord: current.recordID)?.displayPosition(for: step) == 5 else { throw BackupError.invalidSnapshot }
        // The other way round: the day a word moved to was opened first, and its old day was not.
        guard let target = paced[49], paced[17]?.lessonIDs.contains("basic.big") == true else { throw BackupError.invalidSnapshot }
        let late = course.preservingLegacyRecords([target.recordID])
        guard late[49]?.recordID == target.recordID, late[49]?.lessonIDs == target.lessonIDs,
              late[17].map({ CourseDay.trimmedRecords.contains($0.recordID) }) == true,
              late.days.filter({ $0.lessonIDs.contains("basic.big") }).count == 1,
              Set(late.days.flatMap(\.lessonIDs)).isSuperset(of: course.days.flatMap(\.lessonIDs)) else {
            throw BackupError.invalidSnapshot
        }
        guard try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 else { return }
        for day in opened.dropLast() {
            let finished = Calendar.current.date(byAdding: .hour, value: -(count - day.id + 2), to: .now)!
            let row = CourseDayRecord(day: day.recordID, step: day.storedStep(for: day.lastStep),
                                      updatedAt: finished, completedAt: finished)
            row.studiedIDs = day.lessonIDs
            context.insert(row)
        }
        let row = CourseDayRecord(day: current.recordID, step: step)
        row.studiedIDs = Array(current.lessonIDs.prefix(4))
        context.insert(row)
        try context.save()
    }

    // (c) A backup from build 56 restores. Records of the new edition need the new format.
    private static func checkBackups(course: DailyCourse, paced: DailyCourse, defaults: UserDefaults) throws {
        guard let first = paced[1], let old = paced[31], let new = course[31], old.recordID == 5000 + old.unitID,
              new.recordID == 6000 + new.unitID, old.lessonIDs.count > new.lessonIDs.count else {
            throw BackupError.invalidSnapshot
        }
        func backup(version: Int, _ days: [CourseDaySnapshot]) throws -> Data {
            try JSONEncoder().encode(LearningSnapshot(formatVersion: version, exportedAt: .now, reviewCards: [], attempts: [], courseDays: days))
        }
        func store() throws -> ModelContext {
            let schema = Schema([LearningAttemptRecord.self, ReviewCardRecord.self, CourseDayRecord.self, FamilyPracticeRecord.self])
            return ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
        }
        func rows(_ context: ModelContext) throws -> [String] {
            try context.fetch(FetchDescriptor<CourseDayRecord>()).sorted { $0.day < $1.day }.map {
                "\($0.day) \($0.step) \($0.completedAt != nil) \($0.studiedIDs ?? [])"
            }
        }
        // Build 56: day 1 finished, day 31 left at its last card, which the new day 31 no longer has.
        let done = CourseDaySnapshot(day: first.recordID, step: first.storedStep(for: first.lastStep), updatedAt: .now,
                                     completedAt: .now, studiedIDs: first.lessonIDs)
        let halfway = CourseDaySnapshot(day: old.recordID, step: old.storedStep(for: old.lessonIDs.count), updatedAt: .now,
                                        completedAt: nil, studiedIDs: Array(old.lessonIDs.dropLast()))
        let expected = [done, halfway].map { "\($0.day) \($0.step) \($0.completedAt != nil) \($0.studiedIDs ?? [])" }
        let source = try store()
        try BackupService.restore(try backup(version: 8, [done, halfway]), into: source, defaults: defaults)
        guard try rows(source) == expected else { throw BackupError.invalidSnapshot }
        // Exported again in the current format, it comes back the same.
        let exported = try BackupService.export(from: source, defaults: defaults)
        guard try BackupService.validate(exported).formatVersion == 9 else { throw BackupError.invalidSnapshot }
        let copy = try store()
        try BackupService.restore(exported, into: copy, defaults: defaults)
        guard try rows(copy) == expected else { throw BackupError.invalidSnapshot }
        // A lesson of the new edition goes through the current format only.
        let trimmed = CourseDaySnapshot(day: new.recordID, step: new.storedStep(for: 3), updatedAt: .now, completedAt: nil,
                                        studiedIDs: Array(new.lessonIDs.prefix(2)))
        guard (try? BackupService.validate(try backup(version: 8, [trimmed]))) == nil,
              (try? BackupService.validate(try backup(version: 10, [trimmed]))) == nil,
              // The step of the longer build-56 lesson does not fit the shorter one.
              (try? BackupService.validate(try backup(version: 9, [CourseDaySnapshot(
                  day: new.recordID, step: old.maxStoredStep, updatedAt: .now, completedAt: nil, studiedIDs: [])]))) == nil else {
            throw BackupError.invalidSnapshot
        }
        let latest = try store()
        try BackupService.restore(try backup(version: 9, [done, trimmed]), into: latest, defaults: defaults)
        let again = try store()
        try BackupService.restore(try BackupService.export(from: latest, defaults: defaults), into: again, defaults: defaults)
        guard try rows(again) == rows(latest), try rows(again).count == 2,
              try rows(again).last == "\(trimmed.day) \(trimmed.step) false \(trimmed.studiedIDs ?? [])" else {
            throw BackupError.invalidSnapshot
        }
    }

    private static let aliases = ["basic.help": "help.help", "basic.work": "work.work", "basic.respect": "spect.respect"]

    // (d) Cards and answers saved under the everyday id. The app merges them when it starts.
    private static func seedAliasCards(in context: ModelContext, defaults: UserDefaults) throws {
        guard try context.fetchCount(FetchDescriptor<ReviewCardRecord>()) == 0 else { return }
        let now = Date()
        for (alias, word) in aliases.sorted(by: { $0.key < $1.key }) {
            let card = try ReviewCardRecord(id: alias + ":" + LearningAbility.meaningRecall.rawValue, senseID: alias,
                                            ability: .meaningRecall, state: ReviewScheduleState(now: now))
            card.isWeakCard = true
            context.insert(card)
            context.insert(LearningAttemptRecord(
                reviewAttemptID: UUID(), senseID: alias, ability: .meaningRecall, firstAnswer: "x",
                evaluation: AnswerEvaluation(outcome: .incorrect, normalizedAnswer: "x", usedAssistance: false, isIndependentEvidence: true),
                wasShownAnswer: false, answeredAt: now))
            // help was also learned as the family word: the two cards become one.
            if alias == "basic.help" { _ = try CourseReview.seed(word, in: context, now: now) }
        }
        try context.save()
        guard try context.fetch(FetchDescriptor<ReviewCardRecord>()).count == 4 else { throw BackupError.invalidSnapshot }
    }

    private static func checkMergedCards(in context: ModelContext) throws {
        let cards = try context.fetch(FetchDescriptor<ReviewCardRecord>())
        let attempts = try context.fetch(FetchDescriptor<LearningAttemptRecord>())
        guard Set(cards.map(\.senseID)) == Set(aliases.values), cards.count == 3, cards.allSatisfy(\.isWeakCard),
              cards.allSatisfy({ $0.id == $0.senseID + ":" + $0.abilityRawValue }),
              Set(attempts.map(\.senseID)) == Set(aliases.values), attempts.count == 3 else {
            throw BackupError.invalidSnapshot
        }
    }
}
#endif
