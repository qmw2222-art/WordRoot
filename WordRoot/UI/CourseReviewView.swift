import SwiftData
import SwiftUI

struct ReviewRound: Identifiable {
    let id = UUID()
    let words: [Word]
    var family: WordFamily? = nil
}

struct HomeLearningProgress: View {
    @Query private var cards: [ReviewCardRecord]
    @Query(sort: \LearningAttemptRecord.answeredAt, order: .reverse) private var attempts: [LearningAttemptRecord]
    @State private var expression: ReviewRound?
    let lexicon: Lexicon
    let course: DailyCourse
    let lessons: [CourseDayRecord]
    let studyDefaults: UserDefaults
    let completedDayCount: Int
    let pendingReview: FamilyPracticeProgress?
    /// Due cards sit above the new lesson; the totals stay below it.
    var part = Part.progress
    let start: ([Word]) -> Void

    enum Part { case due, progress }

    private struct Item {
        let word: Word
        let due: Date
        let weak: Bool
        let day: Int
    }

    private var scheduledWords: [Item] {
        var studied = Set<String>()
        for row in lessons {
            if let day = course.day(forRecord: row.day) { studied.formUnion(row.credited(in: day)) }
        }
        // Earlier versions stored the last word of a family in preferences only.
        for family in lexicon.families {
            guard let cursor = studyDefaults.string(forKey: "wordroot.familyStudy." + family.id) else { continue }
            if cursor == "finished" { studied.formUnion(family.words.map(\.id)) }
            else if let position = family.words.firstIndex(where: { $0.id == cursor }) {
                studied.formUnion(family.words.prefix(position).map(\.id))
            }
        }
        let schedules = Dictionary(cards.filter { $0.ability == .meaningRecall }.map { (WordSense.canonical($0.senseID), $0) },
                                   uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
        return studied.union(schedules.keys).compactMap { id in
            guard let word = lexicon.word(id: id) else { return nil }
            let card = schedules[id]
            return Item(word: word, due: card?.state?.card.due ?? .distantPast,
                        weak: card?.isWeakCard == true, day: course.firstDayBySense[id] ?? 101)
        }.sorted {
            if $0.weak != $1.weak { return $0.weak }
            return ($0.due, $0.day, $0.word.id) < ($1.due, $1.day, $1.word.id)
        }
    }

    // Move a word from understanding to expression on a later day. A new listening
    // difficulty takes precedence, and an unfinished expression returns the next day.
    private func expressionWord(on date: Date) -> Word? {
        let startOfDay = Calendar.current.startOfDay(for: date)
        var latest: [String: LearningAttemptRecord] = [:]
        var expressionResults: [String: LearningAttemptRecord] = [:]
        for row in attempts {
            let id = WordSense.canonical(row.senseID)
            if row.abilityRawValue == LearningAbility.contextCuedProduction.rawValue {
                if expressionResults[id] == nil { expressionResults[id] = row }
            } else if latest[id] == nil && [LearningAbility.meaningRecall.rawValue, LearningAbility.choiceRecognition.rawValue].contains(row.abilityRawValue) {
                latest[id] = row
            }
        }
        return latest.values.filter { row in
            guard row.independentEvidence, !row.usedAssistance, row.outcomeRawValue == AnswerOutcome.correct.rawValue,
                  row.answeredAt < startOfDay else { return false }
            guard let last = expressionResults[WordSense.canonical(row.senseID)], last.answeredAt >= row.answeredAt else { return true }
            return last.outcomeRawValue == AnswerOutcome.needsReview.rawValue && last.answeredAt < startOfDay
        }.sorted { ($0.answeredAt, $0.senseID) < ($1.answeredAt, $1.senseID) }
            .compactMap { lexicon.word(id: $0.senseID) }.first
    }

    var body: some View {
        let items = scheduledWords
        let now = Date.now
        if part == .due { dueCards(items, now: now) } else { progress(items, now: now) }
    }

    @ViewBuilder private func dueCards(_ items: [Item], now: Date) -> some View {
        let dueDates = Set(items.map(\.due).filter { $0 > now })
        TimelineView(.explicit([now] + dueDates.sorted())) { clock in
            let due = items.filter { $0.due <= clock.date }
            if let pendingReview {
                Button {
                    start(pendingReview.targetIDs.compactMap { lexicon.word(id: $0) })
                } label: {
                    Label("继续到期听音卡 · 第 \(pendingReview.nextIndex + 1) 张，共 \(pendingReview.questions.count) 张", systemImage: "ear")
                        .font(.headline).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("home.due")
            } else if !due.isEmpty {
                let count = min(due.count, FamilyPracticeProgress.homeRoundLimit)
                let title = due.count > count
                    ? "到期听音卡 · 共 \(due.count) 个词，本轮练 \(count) 个"
                    : "练到期的听音卡 · \(count) 个词"
                Button { start(due.prefix(count).map(\.word)) } label: {
                    Label(title, systemImage: "ear").font(.headline).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("home.due")
                    .accessibilityValue("共有\(due.count)个词到期")
            }
        }
    }

    @ViewBuilder private func progress(_ items: [Item], now: Date) -> some View {
        WeeklyTransferLink(lessons: lessons, course: course, lexicon: lexicon)
        if let word = expressionWord(on: now) {
            Button {
                expression = ReviewRound(words: [word])
            } label: {
                Label("用学过的词说一句", systemImage: "bubble.left").frame(minHeight: 44)
            }.accessibilityIdentifier("home.expression")
        }
        Divider()
        Text("已完成 \(completedDayCount) / \(course.days.count) 天")
            .font(.footnote)
            .accessibilityIdentifier("course.completedCount")
        let total = Set(course.days.flatMap(\.lessonIDs)).count
        // The total counts the 100-day course only, so second-stage words stay out of both numbers.
        Text("已学 \(items.filter { !$0.word.isStage2 }.count) / \(total) 个词")
            .font(.footnote).accessibilityIdentifier("course.learnedSenses")
        ProgressView(value: Double(completedDayCount), total: Double(course.days.count))
            .tint(MapStyle.accent)
            .accessibilityHidden(true)
            .sheet(item: $expression) { round in
                if let word = round.words.first { ContextExpressionSheet(word: word) }
            }
    }
}

private func reviewDate(_ date: Date) -> String {
    date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "zh_CN")))
}

func nextRecallDescription(_ due: Date, now: Date = .now) -> String {
    if due <= now { return "已到复习时间（" + reviewDate(due) + "）" }
    let seconds = due.timeIntervalSince(now)
    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now),
                                               to: Calendar.current.startOfDay(for: due)).day ?? 0
    // Minutes first: a card that comes back in ten minutes at 23:55 is ten minutes away, not a day.
    let interval = seconds < 3600 ? "\(max(1, Int(ceil(seconds / 60)))) 分钟后" : days > 0 ? "\(days) 天后" : "今天稍后"
    return interval + "（" + reviewDate(due) + "）"
}
