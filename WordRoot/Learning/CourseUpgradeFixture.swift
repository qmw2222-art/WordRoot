#if DEBUG
import Foundation
import SwiftData

/// Only called from the isolated UI-test container. Fixture records never enter the learner's database.
@MainActor
enum CourseUpgradeFixture {
    static func prepare(_ name: String, container: ModelContainer, defaults: UserDefaults) throws {
        let context = ModelContext(container)
        let course = try DailyCourse.bundled.get()
        if name == "weekly-expression50" {
            guard try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 else { return }
            try prepare("aged7", container: container, defaults: defaults)
            let previous = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
            var entry = TransferEntry()
            entry.completed = true
            entry.practicedAt = previous
            defaults.set(try JSONEncoder().encode(["4.week47.meaning": entry]), forKey: TransferJournal.storageKey)
            return
        }
        if ["aged7", "aged30", "missed7"].contains(name) {
            guard try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0,
                  let day = course[1] else { return }
            let age = name == "aged7" ? -7 : -30
            let completed = Calendar.current.date(byAdding: .day, value: age, to: .now)!
            let row = CourseDayRecord(day: day.recordID, step: day.storedStep(for: day.lastStep),
                                      updatedAt: completed, completedAt: completed)
            row.studiedIDs = day.lessonIDs
            context.insert(row)
            if name == "aged7" {
                defaults.set(try JSONEncoder().encode(["\(day.unitID).drink.drinkable": false]), forKey: DelayedRecallJournal.baselineKey)
            }
            if name == "missed7", let first = day.lessonIDs.first {
                var journal = DelayedRecallJournal()
                journal.entries[DelayedRecallSchedule.key(day: day, stage: 7, wordID: first)] =
                    DelayedRecallEntry(completedAt: .now, result: "skipped", answer: nil)
                defaults.set(journal.encoded(), forKey: DelayedRecallJournal.storageKey)
            }
            try context.save()
            return
        }
        if name == "nextday-expression" || name == "washable7" {
            guard try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 else { return }
            let dayNumber = name == "nextday-expression" ? 1 : 7
            guard let day = course[dayNumber] else { throw BackupError.invalidSnapshot }
            let age = name == "nextday-expression" ? -1 : -7
            let completed = Calendar.current.date(byAdding: .day, value: age, to: .now)!
            let row = CourseDayRecord(day: day.recordID, step: day.storedStep(for: day.lastStep),
                                      updatedAt: completed, completedAt: completed)
            row.studiedIDs = day.lessonIDs
            context.insert(row)
            if name == "nextday-expression" {
                let target = day.lessonIDs.first(where: { $0 == "drink.drinkable" }) ?? day.lessonIDs[0]
                context.insert(LearningAttemptRecord(
                    reviewAttemptID: UUID(), senseID: target, ability: .meaningRecall,
                    firstAnswer: "可饮用的",
                    evaluation: AnswerEvaluation(outcome: .correct, normalizedAnswer: "可饮用的",
                                                 usedAssistance: false, isIndependentEvidence: true),
                    wasShownAnswer: false, answeredAt: completed
                ))
            }
            try context.save()
            return
        }
        if name == "reset-from-v7" {
            let data = try BackupService.export(from: context, defaults: defaults)
            let current = try BackupService.validate(data)
            // An earlier backup holds no spoken practice. A lesson of the build-57 edition never came in a format before 9.
            let trimmed = (current.courseDays ?? []).contains { CourseDay.trimmedRecords.contains($0.day) }
            let earlier = LearningSnapshot(formatVersion: trimmed ? BackupService.formatVersion : 7, exportedAt: .now, reviewCards: current.reviewCards,
                                          attempts: current.attempts, courseDays: current.courseDays)
            try BackupService.restore(JSONEncoder().encode(earlier), into: context, defaults: defaults)
            return
        }
        if name == "recall-backlog" || name == "expired-retry" {
            guard try context.fetchCount(FetchDescriptor<ReviewCardRecord>()) == 0,
                  try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 else { return }
            if name == "recall-backlog" {
                for day in course.days.prefix(2) {
                    let age = day.id == 1 ? -4 : -1
                    let finished = Calendar.current.date(byAdding: .day, value: age, to: .now)!
                    let row = CourseDayRecord(day: day.recordID, step: day.storedStep(for: day.lastStep),
                                              updatedAt: finished, completedAt: finished)
                    row.studiedIDs = day.lessonIDs
                    context.insert(row)
                }
            } else {
                let word = "drink.drink"
                let original = ListeningQuestion(wordID: word, options: [word, "basic.water"])
                let due = try CourseReview.grade(word, as: .again, attemptID: original.id, in: context,
                                                 now: Date.now.addingTimeInterval(-3600))
                let retry = ListeningQuestion(wordID: word, options: original.options, retryDate: due)
                let round = FamilyPracticeProgress(questions: [original, retry], nextIndex: 1,
                                                   missed: [word], spelling: false)
                context.insert(FamilyPracticeRecord(key: FamilyPracticeProgress.homeReviewKey,
                                                    payload: try JSONEncoder().encode(round)))
            }
            try context.save()
            return
        }

        if name == "talk-backup" || name == "meaning-backup" {
            guard let day = course[1] else { throw BackupError.invalidSnapshot }
            let key = name == "meaning-backup" ? TransferJournal.storageKey : "wordroot.talk.\(day.unitID)"
            guard let before = defaults.data(forKey: key) else { throw BackupError.invalidSnapshot }
            let backup = try BackupService.export(from: context, defaults: defaults)
            defaults.removeObject(forKey: key)
            try BackupService.restore(backup, into: context, defaults: defaults)
            guard defaults.data(forKey: key) == before else { throw BackupError.invalidSnapshot }
            return
        }
        guard try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 else { return }
        if name == "resume-please" {
            // Build 53 teaches please on day 3.
            guard let day = course.days.first(where: { $0.lessonIDs.contains("basic.please") }),
                  let index = day.lessonIDs.firstIndex(of: "basic.please") else { throw BackupError.invalidSnapshot }
            let row = CourseDayRecord(day: day.recordID, step: day.storedStep(for: index + 1))
            row.studiedIDs = Array(day.lessonIDs.prefix(index))
            context.insert(row)
            try context.save()
            return
        }
        if name == "alias-backup" {
            // The backup comes from build 50, whose wash lesson (unit 3) was stored as record 3003.
            try exerciseMigration(context: context, course: course.preservingLegacyRecords([3003]), defaults: defaults)
            return
        }
        if name.hasPrefix("core52-") {
            // A learner who finished the first lessons in build 51/52, before the first two weeks were evened out.
            guard let count = Int(name.dropFirst("core52-".count)), (1...CourseDay.dayRange.count).contains(count) else {
                throw BackupError.invalidSnapshot
            }
            let records = Set(course.days.prefix(count).map { 4000 + $0.unitID })
            let earlier = course.preservingLegacyRecords(records)
            for day in earlier.days.prefix(count) {
                guard CourseDay.coreRecords.contains(day.recordID) else { throw BackupError.invalidSnapshot }
                let finished = Calendar.current.date(byAdding: .hour, value: -(count - day.id + 1), to: .now)!
                let row = CourseDayRecord(day: day.recordID, step: day.storedStep(for: day.lastStep),
                                          updatedAt: finished, completedAt: finished)
                row.studiedIDs = day.lessonIDs
                context.insert(row)
                for id in day.lessonIDs { _ = try CourseReview.seed(id, in: context, now: finished.addingTimeInterval(86_400)) }
            }
            // Every word of the course is still taught by some lesson, and no kept lesson changed.
            let upgraded = course.preservingLegacyRecords(records)
            guard Set(upgraded.days.flatMap(\.lessonIDs)).isSuperset(of: course.days.flatMap(\.lessonIDs)),
                  upgraded.days.dropFirst(count).allSatisfy({ CourseDay.trimmedRecords.contains($0.recordID) }) else {
                throw BackupError.invalidSnapshot
            }
            try context.save()
            return
        }
        let parts = name.split(separator: "-")
        guard parts.count == 2, let number = Int(parts[1]), let day = course[number] else { throw BackupError.invalidSnapshot }
        if parts[0] == "legacytalk" {
            let key = day.speakingRevision.map { "v\($0).0" } ?? "0"
            defaults.set(try JSONEncoder().encode([key: "Hot tea, please."]), forKey: "wordroot.talk.\(day.unitID)")
        }
        let finished = ["finished", "yesterday", "replay", "legacytalk"].contains(parts[0])
        let date = parts[0] == "yesterday" ? Calendar.current.date(byAdding: .day, value: -1, to: Date())! : Date()
        let row = CourseDayRecord(day: day.recordID, step: finished && parts[0] != "replay" ? day.storedStep(for: day.lastStep) : 0,
                                  updatedAt: date, completedAt: finished ? date : nil)
        row.studiedIDs = finished ? day.lessonIDs : []
        context.insert(row)
        if parts[0] == "yesterday", let first = day.taughtFamilyIDs.first {
            context.insert(LearningAttemptRecord(reviewAttemptID: UUID(), senseID: first, ability: .choiceRecognition,
                firstAnswer: "喝", evaluation: AnswerEvaluation(outcome: .correct, normalizedAnswer: "喝",
                usedAssistance: false, isIndependentEvidence: false), wasShownAnswer: false, answeredAt: date))
        }
        try context.save()
    }

    private static func exerciseMigration(context: ModelContext, course: DailyCourse, defaults: UserDefaults) throws {
        guard let wash = course[7] else { throw BackupError.invalidSnapshot }
        let now = Date()
        let uuids = [UUID(), UUID()]
        let ids = ["basic.wash", "wash.wash", "basic.form", "form.form.0"]
        var cards: [ReviewCardSnapshot] = []
        for (i, id) in ids.enumerated() {
            var schedule = ReviewScheduleState(now: now)
            schedule.card.due = now.addingTimeInterval(Double(i + 1) * -3600)
            schedule.lastAttemptID = uuids[i % 2]
            cards.append(ReviewCardSnapshot(id: id + ":" + LearningAbility.meaningRecall.rawValue, senseID: id, abilityRawValue: LearningAbility.meaningRecall.rawValue,
                                            isWeakCard: i == 0, stateData: try JSONEncoder().encode(schedule), updatedAt: now))
        }
        let attempts = uuids.enumerated().map { i, uuid in
            AttemptSnapshot(id: uuid, reviewAttemptID: UUID(), senseID: ids[i], abilityRawValue: LearningAbility.meaningRecall.rawValue,
                            firstAnswer: i == 0 ? "清洗" : "洗", normalizedAnswer: "洗", outcomeRawValue: "correct",
                            usedAssistance: false, independentEvidence: false, wasShownAnswer: false,
                            answeredAt: now.addingTimeInterval(Double(i)), timeZoneIdentifier: "Asia/Shanghai")
        }
        // Build 29 stored wash twice, then soap at position 5.
        let oldPosition = CourseDaySnapshot(day: wash.recordID, step: 5, updatedAt: now, completedAt: nil,
                                            studiedIDs: ["wash.wash", "wash.washer", "wash.dishwasher", "basic.wash"])
        let original = LearningSnapshot(formatVersion: 7, exportedAt: now, reviewCards: cards, attempts: attempts,
                                        courseDays: [oldPosition])
        let originalBytes = try JSONEncoder().encode(original)
        try BackupService.restore(originalBytes, into: context, defaults: defaults)
        let migrated = try BackupService.validate(BackupService.export(from: context, defaults: defaults))
        try BackupService.restore(try JSONEncoder().encode(migrated), into: context, defaults: defaults)
        let restored = try BackupService.validate(BackupService.export(from: context, defaults: defaults))
        let known = try Lexicon.bundled.get()
        let cook = course[6]!.words(in: known).filter { $0.word.lowercased() == "cook" }
        func rows(_ s: LearningSnapshot) -> [[String: Any]] {
            s.attempts.sorted { $0.answeredAt < $1.answeredAt }.map { row in
                ["id": row.id.uuidString, "reviewAttemptID": row.reviewAttemptID.uuidString,
                 "firstAnswer": row.firstAnswer, "assisted": row.usedAssistance, "answeredAt": row.answeredAt.timeIntervalSince1970]
            }
        }
        func schedule(_ card: ReviewCardSnapshot) throws -> ReviewScheduleState {
            try JSONDecoder().decode(ReviewScheduleState.self, from: card.stateData)
        }
        func object(_ state: ReviewScheduleState) throws -> Any {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(state))
        }
        let before = try cards.prefix(2).map(schedule)
        let selected = before.min { $0.card.due < $1.card.due }!
        guard let after = migrated.reviewCards.first(where: { $0.senseID == "wash.wash" }),
              let roundTrip = restored.reviewCards.first(where: { $0.senseID == "wash.wash" }),
              let record = try context.fetch(FetchDescriptor<CourseDayRecord>()).first,
              let nextWord = wash.words(in: known).dropFirst(record.position(in: wash) - 1).first,
              let sourceBasic = wash.plannedBasicIDs?.dropFirst().first else { throw BackupError.invalidSnapshot }
        let output: [String: Any] = [
            "beforeDue": before.map { $0.card.due.timeIntervalSince1970 }, "afterDue": try schedule(after).card.due.timeIntervalSince1970,
            "roundTripDue": try schedule(roundTrip).card.due.timeIntervalSince1970, "afterCards": migrated.reviewCards.filter { $0.senseID.contains("wash") }.map(\.senseID),
            "roundTripCards": restored.reviewCards.filter { $0.senseID.contains("wash") }.map(\.senseID),
            "formCards": restored.reviewCards.filter { $0.senseID.contains("form") }.map(\.senseID),
            "cookSpellings": cook.map(\.word), "cookIDs": cook.map(\.id), "wasWeak": cards[0].isWeakCard, "isWeak": roundTrip.isWeakCard,
            "oldCurrent": sourceBasic, "restoredCurrent": nextWord.id, "beforeAttempts": rows(original),
            "afterAttempts": rows(migrated), "roundTripAttempts": rows(restored), "selectedSchedule": try object(selected),
            "restoredSchedule": try object(schedule(after)), "roundTripSchedule": try object(schedule(roundTrip))
        ]
        try JSONSerialization.data(withJSONObject: output).write(to: URL.temporaryDirectory.appendingPathComponent("native-migration.json"), options: .atomic)
    }
}
#endif
