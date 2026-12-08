import SwiftUI

struct WeeklyPracticePair {
    let target: String
    let meaning: TransferPrompt
    let expression: TransferPrompt
}
enum WeeklyPracticeCatalog {
    static var units: Set<Int> { Set(pairs.keys) }
    static let pairs: [Int: WeeklyPracticePair] = [
        4: .init(target: "drink.drinkable",
            meaning: .init(prompt: "Is the milk still drinkable?", answer: "可以喝的；能喝的；可以饮用的；还能喝", translation: "这牛奶还能喝吗？"),
            expression: .init(prompt: "你在陌生的营地，想确认水龙头里的水能不能喝。你会怎么问？", answer: "Is this water drinkable?", translation: "Can I drink this water? 也表达了这个意思。")),
        8: .init(target: "help.helpful",
            meaning: .init(prompt: "Was this map helpful?", answer: "有帮助的；有用的；帮得上忙的", translation: "这张地图帮上忙了吗？"),
            expression: .init(prompt: "同伴把路线写给了你。你想告诉对方这张便条帮上了忙，会怎么说？", answer: "Your note was really helpful.", translation: "Your note helped me. 也能表达谢意。")),
        5: .init(target: "eat.eat",
            meaning: .init(prompt: "Can we eat on the train?", answer: "吃；吃饭", translation: "我们能在火车上吃东西吗？"),
            expression: .init(prompt: "你和同伴饿了，想提议在公园吃饭，怎么说？", answer: "Let's eat in the park.", translation: "也可以说 How about lunch in the park?")),
        9: .init(target: "shop.shop",
            meaning: .init(prompt: "We shop near the station.", answer: "购物；买东西", translation: "我们在车站附近购物。"),
            expression: .init(prompt: "朋友在找地方买菜，你想说你常在附近的市场买东西。", answer: "I shop at the market near here.", translation: "I buy food at the market. 也说清楚了。")),
        10: .init(target: "pay.pay",
            meaning: .init(prompt: "Can we pay at the door?", answer: "支付；付款", translation: "我们可以到门口再付款吗？"),
            expression: .init(prompt: "在咖啡店，你想替朋友付这次的钱。", answer: "Let me pay this time.", translation: "It's on me. 也能表达请客。")),
        3: .init(target: "wash.wash",
            meaning: .init(prompt: "Where can I wash this cup?", answer: "洗；清洗", translation: "我在哪儿能洗这个杯子？"),
            expression: .init(prompt: "进门后想找个地方洗手，你会怎么问？", answer: "Where can I wash my hands?", translation: "也可以先问洗手间在哪里。")),
        6: .init(target: "read.read",
            meaning: .init(prompt: "Did you read my note?", answer: "阅读；读；看", translation: "你看了我写的便条吗？"),
            expression: .init(prompt: "朋友送你一本书，告诉他你打算今晚读。", answer: "I'll read it tonight.", translation: "也可以说 I want to start it tonight.")),
        23: .init(target: "write.write",
            meaning: .init(prompt: "Could you write the price here?", answer: "写；写下", translation: "你能把价格写在这里吗？"),
            expression: .init(prompt: "你没有听清楚街道名字，想请对方写下来。", answer: "Could you write the street name down?", translation: "也可以请对方把地址发给你。")),
        58: .init(target: "room.room",
            meaning: .init(prompt: "Our room is on the left.", answer: "房间；屋子", translation: "我们的房间在左边。"),
            expression: .init(prompt: "在旅馆问还有没有能住两人的房间。", answer: "Do you have a room for two?", translation: "也可以直接询问能否住两个人。")),
        17: .init(target: "phon.phone.1",
            meaning: .init(prompt: "My phone is in the blue bag.", answer: "电话；手机", translation: "我的手机在蓝色包里。"),
            expression: .init(prompt: "你找不到手机，想问同伴见过没有。", answer: "Have you seen my phone?", translation: "也可以请同伴打给你，帮你找到它。")),
        27: .init(target: "pack.pack",
            meaning: .init(prompt: "Can you pack these cups for me?", answer: "打包；包装", translation: "你能帮我把这些杯子包起来吗？"),
            expression: .init(prompt: "要出门了，提醒同伴把外套放进行李。", answer: "Don't forget to pack your coat.", translation: "Bring your coat. 也能传达提醒。")),
        41: .init(target: "book.book",
            meaning: .init(prompt: "Can I book a seat on the bus?", answer: "预订；预定；订位", translation: "我可以预订一个巴士座位吗？"),
            expression: .init(prompt: "想在餐厅给三个人订位，你会怎么问？", answer: "Can I book a table for three?", translation: "A table for three, please. 也能完成沟通。")),
        46: .init(target: "gate.gate",
            meaning: .init(prompt: "We are waiting at gate four.", answer: "登机口；大门；门口", translation: "我们在四号登机口等。"),
            expression: .init(prompt: "在机场找不到登机口，想向工作人员确认去哪儿。", answer: "Which gate should I go to?", translation: "Where do I go for my flight? 也说明了需要。")),
        59: .init(target: "key.key",
            meaning: .init(prompt: "Your key is under the blue cup.", answer: "钥匙", translation: "你的钥匙在蓝色杯子下面。"),
            expression: .init(prompt: "房门锁住了，告诉前台你把钥匙落在房间里了。", answer: "I left my key in the room.", translation: "也可以请前台帮你开门。")),
        60: .init(target: "serve.serve",
            meaning: .init(prompt: "They serve tea in the garden.", answer: "供应；提供；端上", translation: "他们在花园里供应茶。"),
            expression: .init(prompt: "你来得有点晚，想问餐厅现在还有没有午餐。", answer: "Do you still serve lunch?", translation: "Can I still get lunch here? 也可以。")),
        55: .init(target: "fer.transfer",
            meaning: .init(prompt: "Could you transfer me to the front desk?", answer: "转接；转；转交", translation: "你能帮我转接前台吗？"),
            expression: .init(prompt: "给酒店打电话，想让接电话的人把电话转到餐厅。", answer: "Can you transfer me to the restaurant?", translation: "Can I speak to someone at the restaurant? 也说清了。")),
        65: .init(target: "spect.inspect",
            meaning: .init(prompt: "We need to inspect the roof after the storm.", answer: "检查；查看", translation: "暴风雨后我们得检查一下屋顶。"),
            expression: .init(prompt: "你刚收到一个破损的箱子，请送货员一起看看。", answer: "Could we inspect the box together?", translation: "Can we look at it together? 也能沟通。")),
        72: .init(target: "cred.credit",
            meaning: .init(prompt: "Can I buy this chair on credit?", answer: "赊购；信用；赊购机会", translation: "我能赊购这把椅子吗？"),
            expression: .init(prompt: "一次付清有困难，询问商家能否赊购这台冰箱。", answer: "Can I buy the fridge on credit?", translation: "也可以直接询问能不能以后付款。")),
    ]
}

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
            guard let pair = WeeklyPracticeCatalog.pairs[day.unitID],
                  row.credited(in: day).contains(pair.target), let target = lexicon.word(id: pair.target) else { continue }
            for isMeaning in [true, false] {
                let task = WeeklyTransferTask(day: day, target: target, question: isMeaning ? pair.meaning : pair.expression, isMeaning: isMeaning)
                if !isMeaning {
                    guard let reading = completed["\(day.unitID).week47.meaning"],
                          let stamp = reading.completedAt ?? reading.practicedAt,
                          Calendar.current.startOfDay(for: stamp) < today else { continue }
                }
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
        .onAppear {
            // Legacy oral and written entries normally have practicedAt. An undated
            // completion starts its waiting period today without inventing a historical date.
            let rows = TransferJournal.decode(data)
            for unit in WeeklyPracticeCatalog.units {
                let key = "\(unit).week47.meaning"
                if let old = rows[key], old.completed, old.completedAt == nil, old.practicedAt == nil,
                   let updated = try? TransferJournal.updating(data, key: key, change: { $0.completedAt = .now }) { data = updated }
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
