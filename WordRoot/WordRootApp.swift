import SwiftData
import SwiftUI

@main
struct WordRootApp: App {
    @State private var subscription: SubscriptionService
    fileprivate static let learningModels: [any PersistentModel.Type] = [
        LearningAttemptRecord.self, ReviewCardRecord.self, CourseDayRecord.self, FamilyPracticeRecord.self
    ]
    #if DEBUG
    private let testRun: TestRun?
    #endif

    init() {
        #if DEBUG
        let run = TestRun()
        testRun = run
        _subscription = State(initialValue: SubscriptionService(defaults: run?.defaults ?? .standard))
        #else
        _subscription = State(initialValue: SubscriptionService())
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let testRun {
                if let container = testRun.container, let defaults = testRun.defaults {
                    root(using: defaults).defaultAppStorage(defaults).modelContainer(container)
                } else {
                    ContentUnavailableView("测试数据无法载入", systemImage: "exclamationmark.circle")
                }
            } else {
                root(using: .standard).modelContainer(for: Self.learningModels)
            }
            #else
            root(using: .standard).modelContainer(for: Self.learningModels)
            #endif
        }
    }

    private func root(using defaults: UserDefaults) -> some View {
        RootView(studyDefaults: defaults)
            .environment(subscription)
            .task { await subscription.monitor() }
    }
}

#if DEBUG
@MainActor
private struct TestRun {
    let defaults: UserDefaults?
    let container: ModelContainer?

    init?() {
        guard let id = ProcessInfo.processInfo.environment["WORDROOT_UI_TEST_RUN"],
              UUID(uuidString: id) != nil else { return nil }
        let name = "wordroot-ui-\(id)"
        defaults = UserDefaults(suiteName: name)
        let schema = Schema(WordRootApp.learningModels)
        let configuration = ModelConfiguration(
            schema: schema, url: URL.temporaryDirectory.appendingPathComponent(name + ".store"),
            cloudKitDatabase: .none
        )
        let isolated = try? ModelContainer(for: schema, configurations: [configuration])
        if let fixture = ProcessInfo.processInfo.environment["WORDROOT_TEST_COURSE30"], let isolated, let defaults {
            do { try CourseUpgradeFixture.prepare(fixture, container: isolated, defaults: defaults) }
            catch { print("Invalid isolated course fixture: \(error)"); container = nil; return }
        }
        if let fixture = ProcessInfo.processInfo.environment["WORDROOT_TEST_TRIM"], let isolated, let defaults {
            do { try TrimmedCourseFixture.prepare(fixture, container: isolated, defaults: defaults) }
            catch { print("Invalid trimmed course fixture: \(error)"); container = nil; return }
        }
        if ProcessInfo.processInfo.environment["WORDROOT_TEST_LEGACY_DAY"] == "wash-v22",
           let isolated, let defaults {
            do { try Self.restoreMixedCourse(in: isolated, defaults: defaults) }
            catch { container = nil; return }
        }
        if let fixture = ProcessInfo.processInfo.environment["WORDROOT_TEST_LEGACY_DAY"],
           ["port-start-v24", "port-finished-v24", "port-backup-v24", "drink-backup-v25"].contains(fixture), let isolated, let defaults {
            let context = ModelContext(isolated)
            do {
                if try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 {
                    let current = try DailyCourse.bundled.get()
                    let returning = fixture != "drink-backup-v25"
                    let course = returning ? current.preservingLegacyRecords([2001]) : current
                    guard let first = course[1] else { throw CocoaError(.fileReadCorruptFile) }
                    let done = fixture == "port-finished-v24"
                    let isBackup = fixture.contains("-backup-")
                    let step = done ? first.lastStep : isBackup ? (returning ? 4 : 2) : 0
                    let studied = done ? first.lessonIDs : Array(first.lessonIDs.prefix(max(0, step - 1)))
                    if isBackup {
                        let day = CourseDaySnapshot(day: first.recordID, step: step, updatedAt: .now, completedAt: nil, studiedIDs: studied)
                        // A lesson of the current edition needs the current format; the build-24 one came in format 6.
                        let version = returning ? 6 : BackupService.formatVersion
                        let snapshot = LearningSnapshot(formatVersion: version, exportedAt: .now, reviewCards: [], attempts: [], courseDays: [day])
                        try BackupService.restore(JSONEncoder().encode(snapshot), into: context, defaults: defaults)
                        let exported = try BackupService.export(from: context, defaults: defaults)
                        let target = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
                        let other = ModelContext(target)
                        try BackupService.restore(exported, into: other, defaults: defaults)
                        let rows = try other.fetch(FetchDescriptor<CourseDayRecord>())
                        guard rows.count == 1, let restored = rows.first, restored.day == day.day,
                              restored.step == step, restored.studiedIDs == studied else { throw BackupError.invalidSnapshot }
                    } else {
                        let row = CourseDayRecord(day: first.recordID, step: step, completedAt: done ? .now : nil)
                        row.studiedIDs = studied
                        context.insert(row)
                        try context.save()
                    }
                }
            } catch { container = nil; return }
        }
        if ProcessInfo.processInfo.environment["WORDROOT_TEST_STAGE2"] == "finished-1", let isolated, let defaults {
            do { try Self.restoreStage2Backup(in: isolated, defaults: defaults) }
            catch { container = nil; return }
        }
        container = isolated
        if let container, let due = ProcessInfo.processInfo.environment["WORDROOT_TEST_DUE_WORD"],
           ["basic.new", "basic.now", "basic.present", "basic.like", "book.book", "drink.drinkable"].contains(due) {
            let context = ModelContext(container)
            _ = try? CourseReview.seed(due, in: context)
            try? context.save()
        }
        if let container, let fixture = ProcessInfo.processInfo.environment["WORDROOT_TEST_LEGACY_DAY"],
           ["1", "completed-v11"].contains(fixture) {
            let context = ModelContext(container)
            if (try? context.fetchCount(FetchDescriptor<CourseDayRecord>())) == 0 {
                let row = CourseDayRecord(day: 1001, step: 5, completedAt: .now)
                if fixture == "completed-v11" {
                    row.studiedIDs = ["sense.import.goods", "sense.export.goods", "sense.transport.carry", "sense.portable.easy-carry",
                                      "basic.i", "basic.take", "basic.this", "basic.bag", "basic.you", "basic.please",
                                      "basic.give", "basic.of", "basic.small"]
                    row.step = 14
                }
                context.insert(row)
                try? context.save()
            }
        }
    }

    // A finished second-stage lesson goes through a backup round trip. Records outside the stage are refused.
    @MainActor
    private static func restoreStage2Backup(in container: ModelContainer, defaults: UserDefaults) throws {
        let context = ModelContext(container)
        guard try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 else { return }
        guard let lesson = Stage2Course.bundled?[1] else { throw CocoaError(.fileReadCorruptFile) }
        func backup(version: Int? = nil, day: Int = lesson.recordID, step: Int = lesson.wordIDs.count,
                    studied: [String] = lesson.wordIDs, dueReview: Data? = nil) throws -> Data {
            let row = CourseDaySnapshot(day: day, step: step, updatedAt: .now, completedAt: .now, studiedIDs: studied)
            var snapshot = LearningSnapshot(formatVersion: version ?? BackupService.formatVersion, exportedAt: .now,
                                            reviewCards: [], attempts: [], courseDays: [row])
            snapshot.dueReview = dueReview
            return try JSONEncoder().encode(snapshot)
        }
        // A due-review round left halfway may hold second-stage words. Such a backup still restores.
        let options = Array(lesson.wordIDs.prefix(4))
        let round = FamilyPracticeProgress(questions: [ListeningQuestion(wordID: options[0], options: options)],
                                           nextIndex: 0, missed: [], spelling: false)
        guard (try? BackupService.validate(try backup(dueReview: JSONEncoder().encode(round)))) != nil else {
            throw BackupError.invalidSnapshot
        }
        let refused = [try backup(version: 7), try backup(day: Stage2Course.records.upperBound),
                       try backup(day: Stage2Course.records.upperBound + 1), try backup(studied: ["basic.come"]), try backup(step: 0)]
        guard refused.allSatisfy({ (try? BackupService.validate($0)) == nil }) else { throw BackupError.invalidSnapshot }
        try BackupService.restore(try backup(), into: context, defaults: defaults)
        let exported = try BackupService.export(from: context, defaults: defaults)
        let schema = Schema(WordRootApp.learningModels)
        let target = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        try BackupService.restore(exported, into: ModelContext(target), defaults: defaults)
        let rows = try ModelContext(target).fetch(FetchDescriptor<CourseDayRecord>())
        guard rows.count == 1, rows[0].day == lesson.recordID, rows[0].completedAt != nil,
              rows[0].studiedIDs == lesson.wordIDs else { throw BackupError.invalidSnapshot }
        try adoptBritishRecords(schema: schema, defaults: defaults)
    }

    // A backup from build 55, which taught lorry, railway and underground in lesson 45, restores under the American words.
    @MainActor
    private static func adoptBritishRecords(schema: Schema, defaults: UserDefaults) throws {
        guard let course = Stage2Course.bundled, let lesson = course[45],
              lesson.wordIDs.contains("stage2.truck"), lesson.wordIDs.contains("stage2.railroad") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let old = lesson.wordIDs.flatMap { id -> [String] in
            switch id {
            case "stage2.truck": ["stage2.truck", "stage2.lorry"]
            case "stage2.railroad": ["stage2.railway"]
            case "stage2.subway": ["stage2.underground"]
            default: [id]
            }
        }
        let state = try JSONEncoder().encode(ReviewScheduleState(now: .now))
        let cards = ["stage2.truck", "stage2.lorry", "stage2.railway"].map {
            ReviewCardSnapshot(id: $0 + ":" + LearningAbility.meaningRecall.rawValue, senseID: $0,
                               abilityRawValue: LearningAbility.meaningRecall.rawValue, isWeakCard: $0 == "stage2.lorry",
                               stateData: state, updatedAt: .now)
        }
        let row = CourseDaySnapshot(day: lesson.recordID, step: old.count, updatedAt: .now, completedAt: .now, studiedIDs: old)
        let snapshot = LearningSnapshot(formatVersion: BackupService.formatVersion, exportedAt: .now,
                                        reviewCards: cards, attempts: [], courseDays: [row])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = ModelContext(store)
        try BackupService.restore(JSONEncoder().encode(snapshot), into: context, defaults: defaults)
        try CourseReview.mergeLegacySenses(in: context)
        try course.adoptRenamedWords(in: context)
        try context.save()
        let rows = try context.fetch(FetchDescriptor<CourseDayRecord>())
        let kept = try context.fetch(FetchDescriptor<ReviewCardRecord>())
        guard rows.count == 1, rows[0].studiedIDs == lesson.wordIDs, rows[0].step == lesson.wordIDs.count,
              rows[0].completedAt != nil,
              Set(kept.map(\.senseID)) == ["stage2.truck", "stage2.railroad"], kept.count == 2,
              kept.first(where: { $0.senseID == "stage2.truck" })?.isWeakCard == true,
              old.allSatisfy({ (try? Lexicon.bundled.get())?.word(id: $0) != nil }) else { throw BackupError.invalidSnapshot }
    }

    // Exercise a real old backup and a mixed-version round trip in the isolated UI-test store.
    @MainActor
    private static func restoreMixedCourse(in container: ModelContainer, defaults: UserDefaults) throws {
        let context = ModelContext(container)
        guard try context.fetchCount(FetchDescriptor<CourseDayRecord>()) == 0 else { return }
        let wash = CourseDaySnapshot(day: 1003, step: 5, updatedAt: .now, completedAt: nil,
            studiedIDs: ["wash.wash", "wash.washer", "wash.dishwasher", "basic.wash"])
        let old = LearningSnapshot(formatVersion: 5, exportedAt: .now, reviewCards: [], attempts: [], courseDays: [wash])
        try BackupService.restore(JSONEncoder().encode(old), into: context, defaults: defaults)
        let first = CourseDayRecord(day: 2001, step: 1, updatedAt: .distantPast)
        first.studiedIDs = []
        context.insert(first)
        try context.save()
        let data = try BackupService.export(from: context, defaults: defaults)
        let other = ModelContext(container)
        try BackupService.restore(data, into: other, defaults: defaults)
        let restored = try other.fetch(FetchDescriptor<CourseDayRecord>())
        guard restored.count == 2, restored.contains(where: { $0.day == 1003 && $0.studiedIDs == wash.studiedIDs }),
              restored.contains(where: { $0.day == 2001 && $0.step == 1 && $0.studiedIDs == [] }) else {
            throw BackupError.invalidSnapshot
        }
    }
}
#endif
