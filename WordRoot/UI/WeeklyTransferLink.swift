import SwiftUI

/// These prompts are reserved for follow-up and never appear in the teaching cards.
private struct WeeklyTransferTask: Identifiable {
    let day: CourseDay
    let target: Word
    let question: TransferPrompt
    let isMeaning: Bool
    var id: String { "\(day.unitID).week47." + (isMeaning ? "meaning" : "expression") }
}

struct WeeklyTransferLink: View {
    let lessons: [CourseDayRecord]
    let course: DailyCourse
    let lexicon: Lexicon
    @AppStorage(TransferJournal.storageKey) private var data = Data()
    @State private var presenting: WeeklyTransferTask?

    private func next(at now: Date) -> WeeklyTransferTask? {
        let completed = TransferJournal.decode(data)
        let today = Calendar.current.startOfDay(for: now)
        for row in lessons.sorted(by: { ($0.completedAt ?? .distantFuture) < ($1.completedAt ?? .distantFuture) }) {
            guard let date = row.completedAt,
                  let age = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: today).day,
                  age >= 7, let day = course.day(forRecord: row.day) else { continue }
            let id: String
            let meaning: TransferPrompt
            let expression: TransferPrompt
            switch day.unitID {
            case 4:
                id = "drink.drinkable"
                meaning = .init(prompt: "Is the milk still drinkable?", answer: "可以喝的；能喝的；可以饮用的；还能喝",
                                translation: "这牛奶还能喝吗？")
                expression = .init(prompt: "你在陌生的营地，想确认水龙头里的水能不能喝。你会怎么问？",
                                   answer: "Is this water drinkable?", translation: "Can I drink this water? 也表达了这个意思。")
            case 8:
                id = "help.helpful"
                meaning = .init(prompt: "Was this map helpful?", answer: "有帮助的；有用的；帮得上忙的",
                                translation: "这张地图帮上忙了吗？")
                expression = .init(prompt: "同伴把路线写给了你。你想告诉对方这张便条帮上了忙，会怎么说？",
                                   answer: "Your note was really helpful.", translation: "Your note helped me. 也能表达谢意。")
            default: continue
            }
            guard row.credited(in: day).contains(id), let target = lexicon.word(id: id) else { continue }
            for isMeaning in [true, false] {
                let task = WeeklyTransferTask(day: day, target: target, question: isMeaning ? meaning : expression, isMeaning: isMeaning)
                if completed[task.id]?.completed != true { return task }
            }
        }
        return nil
    }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            if let task = next(at: clock.date) {
                Button {
                    presenting = task
                } label: {
                    Label(task.isMeaning ? "隔周回想 · 读一句新话" : "隔周回想 · 试着自己说",
                          systemImage: "text.bubble").frame(minHeight: 44)
                }.accessibilityIdentifier("home.weeklyTransfer")
            }
        }
        .sheet(item: $presenting) { task in
            NavigationStack {
                TransferPracticeView(day: task.day, later: true, meaningWord: task.isMeaning ? task.target : nil,
                                     promptOverride: task.question, journalKeyOverride: task.id,
                                     expressionTarget: task.isMeaning ? nil : task.target)
            }
        }
    }
}
