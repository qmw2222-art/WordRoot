import Foundation

enum CoursePhase: String, CaseIterable, Identifiable {
    case daily, travel
    case everyday = "other"

    var id: Self { self }

    var days: ClosedRange<Int> {
        switch self {
        case .daily: 1...40
        case .travel: 41...75
        case .everyday: 76...100
        }
    }

    var title: String {
        switch self {
        case .daily: "日常开口"
        case .travel: "实用旅行"
        case .everyday: "生活与工作"
        }
    }

    var topics: String {
        switch self {
        case .daily: "做饭、购物、出门和日常表达"
        case .travel: "订票、出行、住店和游览"
        case .everyday: "沟通、阅读、学习和工作"
        }
    }

    var symbol: String {
        switch self {
        case .daily: "sun.max"
        case .travel: "airplane"
        case .everyday: "bubble.left.and.bubble.right"
        }
    }
}

struct DailyCourse {
    static let freeDays = 1...10
    let days: [CourseDay]
    let firstDayByFamily: [String: Int]
    let firstDayBySense: [String: Int]

    private let displayDayByRecord: [Int: Int]

    private let previousDays: [CourseDay]?
    // The build-50 edition. A lesson the learner already opened there keeps its cards and saved step.
    private let dailyStartDays: [CourseDay]?
    // The build-51 edition, before the first two weeks were evened out.
    private let coreDays: [CourseDay]?
    // The build-53 edition, before days 16-100 were brought down to 13 new words a day.
    private let pacedDays: [CourseDay]?

    init(days: [CourseDay], previousDays: [CourseDay]? = nil, dailyStartDays: [CourseDay]? = nil,
         coreDays: [CourseDay]? = nil, pacedDays: [CourseDay]? = nil) {
        self.previousDays = previousDays
        self.dailyStartDays = dailyStartDays
        self.coreDays = coreDays
        self.pacedDays = pacedDays
        displayDayByRecord = Dictionary(uniqueKeysWithValues: days.map { ($0.recordID, $0.id) })
        self.days = days
        var firstDay: [String: Int] = [:]
        for day in days {
            for id in day.lessonIDs where firstDay[id] == nil { firstDay[id] = day.id }
        }
        firstDayBySense = firstDay
        firstDayByFamily = Dictionary(days.map { ($0.familyID, $0.id) }, uniquingKeysWith: min)
    }

    func day(forRecord record: Int) -> CourseDay? {
        displayDayByRecord[record].flatMap { self[$0] }
    }

    // A saved lesson keeps its original cards, their order, and the meaning of its saved step.
    func preservingLegacyRecords(_ records: Set<Int>) -> Self {
        let started = Set(records.filter { CourseDay.legacyRecords.contains($0) })
        let returning = !started.isEmpty || records.contains(where: CourseDay.plannedRecords.contains)
        guard returning, let previousDays else { return preservingOpenedLessons(records) }
        guard !started.isEmpty else { return Self(days: previousDays) }
        var lessons = previousDays
        for i in lessons.indices where started.contains(CourseDay.recordOffset + lessons[i].unitID) {
            lessons[i].plannedBasicIDs = nil
        }
        // If a frozen lesson would have introduced a newly assigned word, teach it
        // in its original topic. Every mixed course still covers the full vocabulary.
        var scheduled = Set(lessons.flatMap(\.lessonIDs))
        for i in lessons.indices where lessons[i].plannedBasicIDs != nil {
            let missing = lessons[i].basicIDs.filter { scheduled.insert(WordSense.canonical($0)).inserted }
            lessons[i].plannedBasicIDs?.append(contentsOf: missing)
        }
        return Self(days: lessons)
    }

    // A lesson opened in an earlier edition stays exactly as it was. Unopened lessons follow the
    // newest plan. A word that no remaining lesson would teach joins the next ones.
    private func preservingOpenedLessons(_ records: Set<Int>) -> Self {
        guard let pacedDays, let coreDays, pacedDays.count == days.count, coreDays.count == days.count else { return self }
        // The course as builds 53-56 showed it to this learner.
        let shown = Self(days: pacedDays, dailyStartDays: dailyStartDays, coreDays: coreDays).preservingCoreLessons(records).days
        let opened = days.indices.filter { records.contains(shown[$0].recordID) }
        return keeping(Dictionary(uniqueKeysWithValues: opened.map { ($0, shown[$0]) })) {
            Set(pacedDays[$0].lessonIDs).intersection(coreDays[$0].lessonIDs)
        }
    }

    // Build 53: lessons opened before the first two weeks were evened out stay as they were.
    private func preservingCoreLessons(_ records: Set<Int>) -> Self {
        let earlierRecords = records.filter { CourseDay.dailyStartRecords.contains($0) || CourseDay.coreRecords.contains($0) }
        guard !earlierRecords.isEmpty, let coreDays, coreDays.count == days.count else { return self }
        let earlier = Self(days: coreDays, dailyStartDays: dailyStartDays).preservingDailyStartRecords(records).days
        let opened = days.indices.filter { earlierRecords.contains(earlier[$0].recordID) }
        return keeping(Dictionary(uniqueKeysWithValues: opened.map { ($0, earlier[$0]) })) { Set(coreDays[$0].lessonIDs) }
    }

    // `opened` replaces the lessons at its indices. `revisited` gives the words a lesson already had
    // before the plan changed: they are meant to come up again there and stay.
    private func keeping(_ opened: [Int: CourseDay], revisited: (Int) -> Set<String>) -> Self {
        let kept = Set(opened.keys)
        guard !kept.isEmpty else { return self }
        var lessons = days
        for (i, lesson) in opened { lessons[i] = lesson }
        let taught = Set(opened.values.flatMap(\.lessonIDs))
        // A word that moved into an unopened lesson is not taught twice.
        for i in lessons.indices where !kept.contains(i) {
            let before = revisited(i)
            let bridge = WordSense.canonical(lessons[i].bridge.basicID)
            lessons[i].plannedBasicIDs?.removeAll {
                let id = WordSense.canonical($0)
                return taught.contains(id) && !before.contains(id) && id != bridge
            }
            let remaining = Set(lessons[i].lessonIDs)
            lessons[i].starterExamples = lessons[i].starterExamples?.compactMap { phrase in
                var copy = phrase
                copy.ids = copy.ids.filter(remaining.contains)
                return copy.ids.isEmpty ? nil : copy
            }
        }
        var scheduled = taught.union(lessons.indices.filter { !kept.contains($0) }.flatMap { lessons[$0].lessonIDs })
        var carried: [String] = []
        for i in lessons.indices {
            if kept.contains(i) {
                carried += days[i].lessonIDs.filter { scheduled.insert($0).inserted }
            } else {
                let moved = carried.prefix(Self.carriedCoreWordsPerDay)
                lessons[i].plannedBasicIDs?.append(contentsOf: moved)
                carried.removeFirst(moved.count)
            }
        }
        // Words left over after the last unopened lesson go to the first ones.
        for i in lessons.indices where !carried.isEmpty && !kept.contains(i) {
            let moved = carried.prefix(Self.carriedCoreWordsPerDay)
            lessons[i].plannedBasicIDs?.append(contentsOf: moved)
            carried.removeFirst(moved.count)
        }
        // No word may drop out of the course: whatever is still left joins the last unopened lesson.
        if !carried.isEmpty, let last = lessons.indices.last(where: { !kept.contains($0) }) {
            lessons[last].plannedBasicIDs?.append(contentsOf: carried)
        }
        return Self(days: lessons)
    }

    // Opened build-50 lessons stay as they were. Their new core words move to the next unopened lessons.
    private func preservingDailyStartRecords(_ records: Set<Int>) -> Self {
        let opened = records.filter(CourseDay.dailyStartRecords.contains)
        guard !opened.isEmpty, let dailyStartDays, dailyStartDays.count == days.count else { return self }
        var lessons = days
        var carried: [String] = []
        for i in lessons.indices {
            if opened.contains(dailyStartDays[i].recordID) {
                carried += lessons[i].coreIDs ?? []
                lessons[i] = dailyStartDays[i]
            } else {
                let moved = carried.prefix(Self.carriedCoreWordsPerDay)
                lessons[i].plannedBasicIDs?.append(contentsOf: moved)
                carried.removeFirst(moved.count)
            }
        }
        return Self(days: lessons)
    }
    private static let carriedCoreWordsPerDay = 3

    func isFree(wordID: String) -> Bool {
        firstDayBySense[WordSense.canonical(wordID)].map(Self.freeDays.contains) ?? false
    }

    func isFree(familyID: String) -> Bool {
        firstDayByFamily[familyID].map(Self.freeDays.contains) ?? false
    }

    func loadDescription(for day: CourseDay) -> String {
        let newCount = day.lessonIDs.filter { firstDayBySense[$0] == day.id }.count
        let revisited = day.lessonIDs.count - newCount
        if revisited == 0 { return "这一组学 \(newCount) 个用法" }
        return "新学 \(newCount) 个用法，再用一遍 \(revisited) 个旧用法"
    }

    subscript(day: Int) -> CourseDay? {
        guard CourseDay.dayRange.contains(day) else { return nil }
        return days[day - 1]
    }

    static let bundled: Result<Self, Error> = Result {
        try load(from: .main, lexicon: Lexicon.bundled.get())
    }

    static func load(from bundle: Bundle, lexicon: Lexicon) throws -> Self {
        var days: [CourseDay] = []
        for phase in CoursePhase.allCases {
            guard let url = bundle.url(forResource: "course-" + phase.rawValue, withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let units = try JSONDecoder().decode([CourseDay].self, from: Data(contentsOf: url))
            guard units.map(\.id) == Array(phase.days), units.allSatisfy({ $0.isValid(in: lexicon) }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            days += units
        }
        guard Set(days.flatMap(\.wordIDs)) == lexicon.familySenseIDs else { throw CocoaError(.fileReadCorruptFile) }
        var introduced = Set<String>()
        for index in days.indices where introduced.insert(days[index].familyID).inserted {
            let scheduled = Set(days[index].lessonIDs)
            let family = lexicon.family(id: days[index].familyID)!
            days[index].addedFamilyIDs = family.words.map(\.id).filter { !scheduled.contains($0) }
        }
        struct PathEntry: Decodable {
            let unit: Int
            let basicIDs: [String]
            let familyIDs: [String]?
            let examples: [LessonPhrase]?
            let previousDay: Int?
            let previousBasicIDs: [String]?
            let previousFamilyIDs: [String]?
            let coreIDs: [String]?
            let pacedIDs: [String]?
            let pacedExamples: [LessonPhrase]?
            let trimmedIDs: [String]?
        }
        guard let url = bundle.url(forResource: "learning-path", withExtension: "json"),
              let advancedURL = bundle.url(forResource: "advanced-words", withExtension: "json"),
              let trimmedURL = bundle.url(forResource: "advanced-words-trimmed", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let path = try JSONDecoder().decode([PathEntry].self, from: Data(contentsOf: url))
        // Rare derivatives stay in the map. The 100-day lessons skip them.
        let advanced = Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: advancedURL)))
        let coreIDs = path.flatMap { $0.coreIDs ?? [] }
        let build50Basics = Set(lexicon.basicWords.keys).subtracting(coreIDs)
        guard path.count == days.count, Set(path.map(\.unit)) == Set(days.map(\.id)),
              advanced.isSubset(of: lexicon.familySenseIDs),
              Set(coreIDs).count == coreIDs.count, coreIDs.allSatisfy({ lexicon.basicWords[$0] != nil }),
              Set(days.flatMap(\.lessonIDs)).isDisjoint(with: coreIDs),
              Set(days.flatMap(\.lessonIDs)).isSuperset(of: build50Basics) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let originalIDs = Set(days.flatMap(\.lessonIDs))
        var seenFamilies = Set<String>()
        let ordered = try path.enumerated().map { index, entry -> CourseDay in
            var unit = days[entry.unit - 1]
            unit.dailyStart = true
            unit.sourceUnit = entry.unit
            unit.id = index + 1
            let originalFamily = unit.taughtFamilyIDs
            if let familyIDs = entry.familyIDs {
                guard familyIDs.count == originalFamily.count, Set(familyIDs) == Set(originalFamily) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
            unit.plannedFamilyIDs = entry.familyIDs
            unit.plannedBasicIDs = entry.basicIDs
            // Two ids that became one word (help) each had a sentence. The word keeps the first.
            var targeted = Set<String>()
            unit.starterExamples = entry.examples?.compactMap { phrase in
                var copy = phrase
                copy.ids = WordSense.distinct(phrase.ids).filter { targeted.insert($0).inserted }
                return copy.ids.isEmpty ? nil : copy
            }
            let ids = unit.lessonIDs
            if let examples = unit.starterExamples {
                let targets = examples.flatMap(\.ids)
                guard Set(targets).count == targets.count, Set(ids).isSuperset(of: targets),
                      examples.allSatisfy(\.isValid) else { throw CocoaError(.fileReadCorruptFile) }
            }
            guard entry.basicIDs.allSatisfy({ lexicon.basicWords[WordSense.canonical($0)] != nil }),
                  Set(ids).count == ids.count, ids.contains(WordSense.canonical(unit.bridge.basicID)) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            if seenFamilies.insert(unit.familyID).inserted,
               Set(unit.taughtFamilyIDs) != Set(lexicon.family(id: unit.familyID)!.words.map(\.id)) {
                throw CocoaError(.fileReadCorruptFile)
            }
            return unit
        }
        guard Set(ordered.flatMap(\.lessonIDs)) == originalIDs else { throw CocoaError(.fileReadCorruptFile) }
        // Restore the exact order of earlier editions for learners who already started.
        let previous = zip(path, ordered).map { entry, current -> CourseDay in
            var day = current
            day.id = entry.previousDay ?? current.id
            day.dailyStart = false
            if let ids = entry.previousBasicIDs { day.plannedBasicIDs = ids }
            if let ids = entry.previousFamilyIDs { day.plannedFamilyIDs = ids }
            let taught = Set(day.lessonIDs)
            day.starterExamples = day.starterExamples?.compactMap { phrase in
                var copy = phrase
                copy.ids = copy.ids.filter(taught.contains)
                return copy.ids.isEmpty ? nil : copy
            }
            return day
        }.sorted { $0.id < $1.id }
        guard previous.map(\.id) == Array(CourseDay.dayRange),
              Set(previous.flatMap(\.lessonIDs)) == originalIDs else { throw CocoaError(.fileReadCorruptFile) }
        let current = zip(path, ordered).map { entry, build50 -> CourseDay in
            var day = build50
            day.coreEdition = true
            day.coreIDs = entry.coreIDs
            day.plannedFamilyIDs = build50.taughtFamilyIDs.filter { !advanced.contains($0) }
            day.plannedBasicIDs = entry.basicIDs + (entry.coreIDs ?? [])
            return day
        }
        guard Set(current.flatMap(\.lessonIDs)) == originalIDs.subtracting(advanced).union(coreIDs),
              current.allSatisfy({ Set($0.lessonIDs).count == $0.lessonIDs.count
                  && $0.lessonIDs.contains($0.bridge.familyID)
                  && Set($0.lessonIDs).isSuperset(of: $0.starterExamples?.flatMap(\.ids) ?? []) }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Build 53 on: at most 8 new words on day 1 and 12 on days 2-15. The rest moved to days 76-100,
        // and every word of days 1-10 has a sentence built only from words taught so far.
        var met = Set<String>()
        let paced = try zip(path, current).map { entry, core -> CourseDay in
            var day = core
            day.pacedEdition = true
            if let ids = entry.pacedIDs {
                guard ids.allSatisfy({ lexicon.basicWords[WordSense.canonical($0)] != nil }) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                day.plannedBasicIDs = ids
            }
            let ids = day.lessonIDs
            let examples = entry.pacedExamples ?? day.starterExamples ?? []
            let phrases = examples.compactMap { phrase -> LessonPhrase? in
                var copy = phrase
                copy.ids = WordSense.distinct(phrase.ids).filter(ids.contains)
                return copy.ids.isEmpty ? nil : copy
            }
            day.starterExamples = entry.pacedExamples == nil && day.starterExamples == nil ? nil : phrases
            met.formUnion(ids)
            let targets = phrases.flatMap(\.ids)
            guard Set(ids).count == ids.count, ids.contains(day.bridge.familyID),
                  met.contains(WordSense.canonical(day.bridge.basicID)),
                  Set(targets).count == targets.count, phrases.allSatisfy(\.isValid),
                  entry.pacedExamples.map({ $0.count == phrases.count }) ?? true else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return day
        }
        guard Set(paced.flatMap(\.lessonIDs)) == Set(current.flatMap(\.lessonIDs)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Build 57 on: days 16-100 teach at most 13 new words. More derivatives and second senses stay in
        // the map only, and the everyday words that still do not fit wait for a later day with room.
        // The editions above keep their own lists: a saved step counts the cards of the list it was made with.
        let trimmedWords = Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: trimmedURL)))
        guard trimmedWords.isSubset(of: lexicon.familySenseIDs), trimmedWords.isDisjoint(with: advanced) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        met = []
        let trimmed = try zip(path, paced).map { entry, earlier -> CourseDay in
            var day = earlier
            day.trimmedEdition = true
            day.plannedFamilyIDs = earlier.taughtFamilyIDs.filter { !trimmedWords.contains($0) }
            if let ids = entry.trimmedIDs {
                guard ids.allSatisfy({ lexicon.basicWords[WordSense.canonical($0)] != nil }) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                day.plannedBasicIDs = ids
            }
            let ids = day.lessonIDs
            day.starterExamples = day.starterExamples?.compactMap { phrase in
                var copy = phrase
                copy.ids = copy.ids.filter(ids.contains)
                return copy.ids.isEmpty ? nil : copy
            }
            met.formUnion(ids)
            guard Set(ids).count == ids.count, ids.contains(day.bridge.familyID),
                  met.contains(WordSense.canonical(day.bridge.basicID)) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return day
        }
        guard Set(trimmed.flatMap(\.lessonIDs)) == Set(paced.flatMap(\.lessonIDs)).subtracting(trimmedWords) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return Self(days: trimmed, previousDays: previous, dailyStartDays: ordered, coreDays: current, pacedDays: paced)
    }
}

struct LessonPhrase: Decodable {
    struct Piece: Decodable {
        let text: String
        let meaning: String
    }

    var ids: [String]
    let translation: String
    let pieces: [Piece]
    var text: String { pieces.map(\.text).joined(separator: " ") }
    fileprivate var isValid: Bool {
        !ids.isEmpty && !translation.isEmpty && pieces.count >= 2 &&
        pieces.allSatisfy { !$0.text.isEmpty && !$0.meaning.isEmpty }
    }
}

struct CourseDay: Decodable, Identifiable {
    static let dayRange = 1...100
    // Days 1–100 in existing stores belong to the original conversation course.
    static let recordOffset = 1000
    static let legacyRecords = 1001...1100
    static let plannedRecords = 2001...2100
    static let dailyStartRecords = 3001...3100
    // Build 51 on: frequent core words join the lessons and rare derivatives leave them.
    static let coreRecords = 4001...4100
    // Build 53 on: the first two weeks teach fewer new words a day.
    static let pacedRecords = 5001...5100
    // Build 57 on: days 16-100 teach at most 13 new words a day.
    static let trimmedRecords = 6001...6100
    var trimmedEdition: Bool?
    var pacedEdition: Bool?
    var coreEdition: Bool?
    var coreIDs: [String]?
    var dailyStart: Bool?
    var starterExamples: [LessonPhrase]?
    var sourceUnit: Int?
    var plannedBasicIDs: [String]?
    var plannedFamilyIDs: [String]?
    var unitID: Int { sourceUnit ?? id }
    var recordID: Int {
        if trimmedEdition == true { return 6000 + unitID }
        if pacedEdition == true { return 5000 + unitID }
        if coreEdition == true { return 4000 + unitID }
        if dailyStart == true { return 3000 + unitID }
        return (plannedBasicIDs == nil ? Self.recordOffset : 2000) + unitID
    }
    private var rawBasicIDs: [String] { plannedBasicIDs ?? basicIDs }
    var studyBasicIDs: [String] {
        let family = Set(taughtFamilyIDs)
        return WordSense.distinct(rawBasicIDs).filter { !family.contains($0) }
    }
    var speakingMission: SpeakingMission { plannedBasicIDs == nil ? mission : beginnerMission ?? mission }
    var lastStep: Int { lessonIDs.count + 1 }
    var addedFamilyIDs: [String]?   // Derived on loading the first encounter with a family.
    var taughtFamilyIDs: [String] {
        if plannedBasicIDs != nil, let plannedFamilyIDs { return plannedFamilyIDs }
        return wordIDs + (addedFamilyIDs ?? [])
    }
    var lessonIDs: [String] { taughtFamilyIDs + studyBasicIDs }
    var originalLessonIDs: [String] { plannedBasicIDs == nil ? WordSense.distinct(wordIDs + basicIDs) : lessonIDs }

    func starterExample(for id: String) -> LessonPhrase? {
        starterExamples?.first { $0.ids.contains(id) }
    }

    // Pair neighboring words. Give an odd final word two companions in its own section.
    func studyGroup(at position: Int) -> ClosedRange<Int>? {
        let familyCount = taughtFamilyIDs.count
        let total = familyCount + studyBasicIDs.count
        guard position > 0, position <= total else { return nil }
        let section = position <= familyCount ? 1...familyCount : (familyCount + 1)...total
        if section.count >= 3, !section.count.isMultiple(of: 2), position >= section.upperBound - 2 {
            return (section.upperBound - 2)...section.upperBound
        }
        let first = section.lowerBound + (position - section.lowerBound) / 2 * 2
        return first...min(first + 1, section.upperBound)
    }

    // The integer cursor is an on-disk format. Keep both old slots for a merged word.
    private var storageSlots: [String?] {
        if plannedBasicIDs != nil { return (taughtFamilyIDs + rawBasicIDs).map(Optional.some) + [nil] }
        return (wordIDs + basicIDs).map(Optional.some) + [nil] + (addedFamilyIDs ?? []).map(Optional.some)
    }

    var maxStoredStep: Int { storageSlots.count }
    func storedStep(for position: Int) -> Int {
        guard position > 0 else { return 0 }
        let target: String? = position < lastStep ? lessonIDs[position - 1] : nil
        return storageSlots.firstIndex { $0.map(WordSense.canonical) == target }.map { $0 + 1 } ?? 0
    }

    func displayPosition(for step: Int) -> Int {
        guard step > 0 else { return 0 }
        let slots = storageSlots
        guard step <= slots.count, let id = slots[step - 1],
              let index = lessonIDs.firstIndex(of: WordSense.canonical(id)) else { return lastStep }
        return index + 1
    }

    func teachingPosition(for storagePosition: Int) -> Int {
        guard (1...lessonIDs.count).contains(storagePosition),
              let offset = teachingOrder.firstIndex(of: lessonIDs[storagePosition - 1]) else { return storagePosition }
        return offset + 1
    }

    func previousPosition(from position: Int) -> Int {
        let current = teachingPosition(for: position)
        guard current > 1, current - 2 < teachingOrder.count else { return 0 }
        return lessonIDs.firstIndex(of: teachingOrder[current - 2]).map { $0 + 1 } ?? 0
    }

    var firstBoundRoot: Bool { familyID == "family.port" && unitID == 1 }

    // The saved positions above stay stable. The teaching path starts with a useful phrase
    // and the everyday words the learner needs to understand it.
    var teachingOrder: [String] {
        guard dailyStart == true, id > DailyCourse.freeDays.upperBound,
              let focus = starterExamples?.first else { return lessonIDs }
        return WordSense.distinct(focus.ids + lessonIDs)
    }

    var id: Int
    let familyID: String
    let title: String
    let guide: String
    let wordIDs: [String]
    let basicIDs: [String]
    let legacyWordCount: Int
    let bridge: LessonBridge
    let mission: SpeakingMission
    let beginnerMission: SpeakingMission?
    let speakingRevision: Int?
    let transfer: TransferPrompt
    let nextTransfer: TransferPrompt
    let scene: String
    let roles: [String]
    let dialogue: [Line]
    let recallDay: Int?

    struct Line: Decodable {
        let text: String
        let translation: String
    }

    func words(in lexicon: Lexicon) -> [Word] {
        lessonIDs.compactMap { lexicon.word(id: $0) }
    }

    fileprivate func isValid(in lexicon: Lexicon) -> Bool {
        let ids = lessonIDs
        return [title, guide, scene].allSatisfy { !$0.isEmpty }
            && (3...4).contains(legacyWordCount) && wordIDs.count >= legacyWordCount
            && Set(ids).count == ids.count
            && wordIDs.allSatisfy { lexicon.entry(id: $0)?.family.id == familyID }
            && wordIDs.contains(bridge.familyID) && ids.contains(WordSense.canonical(bridge.basicID)) && lexicon.basicWords[WordSense.canonical(bridge.basicID)] != nil
            && !bridge.text.isEmpty && !bridge.translation.isEmpty
            && basicIDs.allSatisfy { lexicon.basicWords[WordSense.canonical($0)] != nil } && mission.isValid && (beginnerMission?.isValid ?? true)
            && transfer.isValid && nextTransfer.isValid && transfer.prompt != nextTransfer.prompt
            && roles.count == 2 && roles.allSatisfy { !$0.isEmpty }
            && dialogue.count == 2 && dialogue.allSatisfy { !$0.text.isEmpty && !$0.translation.isEmpty }
            && (recallDay.map { (1..<id).contains($0) } ?? (id == 1))
    }
}


struct LessonBridge: Decodable {
    let familyID: String
    let basicID: String
    let text: String
    let translation: String
}

struct TransferPrompt: Decodable {
    let prompt: String
    let answer: String
    let translation: String
    var isValid: Bool { !prompt.isEmpty && !answer.isEmpty && !translation.isEmpty }
}

struct SpeakingMission: Decodable {
    let goal: String
    let turns: [Turn]
    var isValid: Bool {
        !goal.isEmpty && turns.count == 2 && turns.allSatisfy { turn in
            [turn.partner, turn.partnerZH, turn.reply, turn.replyZH].allSatisfy { !$0.isEmpty }
        }
    }

    struct Turn: Codable {
        let partner: String
        let partnerZH: String
        let reply: String
        let replyZH: String
    }
}
