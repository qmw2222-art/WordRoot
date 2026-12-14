import SwiftData
import SwiftUI

/// The rest of today's session after the word lesson: pattern, listening, speaking, and the stage test.
struct DailyPlanSection: View {
    /// The lesson whose pattern and dialogue are offered.
    let day: Int
    /// Whether the words of that lesson are finished.
    let wordsFinished: Bool
    let completedDayCount: Int
    /// Nothing opened yet: offer the placement check.
    let newLearner: Bool
    let content: DailyContent

    @Query private var cards: [ReviewCardRecord]
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()

    var body: some View {
        let journal = StudyJournal.decode(journalData)
        let log = journal.days[day]
        VStack(alignment: .leading, spacing: 0) {
            if let away = journal.daysAway(at: .now), journal.isRecoveryDay(at: .now) {
                Text("隔了 \(away) 天。今天先把到期的词复习完，新内容可以明天再学。")
                    .font(.subheadline).foregroundStyle(MapStyle.ink)
                    .padding(.vertical, 8).accessibilityIdentifier("plan.recovery")
            }
            if let stage = journal.pendingStageTest(completedDays: completedDayCount), !cards.isEmpty {
                row(.test(stage), title: stage >= 100 ? "结业测" : "第 \(stage) 天阶段测", detail: "约 5 分钟 · 看看哪些词要回炉",
                    symbol: "checklist", done: false, identifier: "plan.test")
            }
            if newLearner, !journal.tests.contains(where: { $0.day == 0 }) {
                row(.test(0), title: "入学测（可跳过）", detail: "约 3 分钟 · 看看已经认识多少词",
                    symbol: "checklist", done: false, identifier: "plan.entryTest")
            }
            Text(wordsFinished ? "第 \(day) 天还剩" : "学完新词后").font(.subheadline.weight(.semibold))
                .foregroundStyle(MapStyle.secondary).padding(.top, 8).padding(.bottom, 2)
                .accessibilityIdentifier("plan.heading")
            if let pattern = content.patterns[day] {
                row(.pattern(day), title: "句型 · " + pattern.pattern, detail: pattern.meaning,
                    symbol: "text.bubble", done: log?.patternDoneAt != nil, identifier: "plan.pattern")
            }
            if let dialogue = content.dialogues[day] {
                row(.listening(day), title: "听对话 · " + dialogue.title, detail: "先听，再答 \(dialogue.questions.count) 道题",
                    symbol: "headphones", done: log?.listeningDoneAt != nil, identifier: "plan.listening")
            }
            if !cards.isEmpty {
                row(.speaking(day), title: "开口说", detail: "看中文，说出 \(min(cards.count, SpeakingRoundView.roundSize(minutes: journal.dailyMinutes))) 个学过的词",
                    symbol: "mic", done: log?.speakingDoneAt != nil, identifier: "plan.speaking")
            }
        }
    }

    private func row(_ route: CourseView.Route, title: String, detail: String, symbol: String, done: Bool,
                     identifier: String) -> some View {
        NavigationLink(value: route) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: done ? "checkmark.circle.fill" : symbol)
                        .font(.title3).frame(width: 32)
                        .foregroundStyle(done ? MapStyle.accent : MapStyle.pine).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline).foregroundStyle(MapStyle.ink).multilineTextAlignment(.leading)
                        Text(done ? "已完成 · 可以再做一遍" : detail).font(.footnote).foregroundStyle(MapStyle.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        .foregroundStyle(MapStyle.secondary).accessibilityHidden(true)
                }
                .padding(.vertical, 9).frame(minHeight: 52)
                Divider()
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(done ? "已完成" : "未完成")
    }
}
