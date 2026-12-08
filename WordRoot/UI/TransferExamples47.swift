import Foundation

enum TransferExamples47 {
    static let expanded: [String: TransferPrompt] = {
        guard let url = Bundle.main.url(forResource: "transfer-examples-50", withExtension: "json"),
              let bytes = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([String: TransferPrompt].self, from: bytes) else { return [:] }
        return rows
    }()
    static let prompts: [String: TransferPrompt] = [
        "drink.drink": .init(prompt: "I drink tea with breakfast.", answer: "喝", translation: "我早餐时喝茶。"),
        "drink.drinking-water": .init(prompt: "Please bring drinking water.", answer: "饮用水", translation: "请带些饮用水来。"),
        "drink.drinkable": .init(prompt: "The tap water here is drinkable.", answer: "能喝的；可以饮用的", translation: "这里的自来水可以喝。"),
        "basic.i": .init(prompt: "I can carry the cup.", answer: "我", translation: "我能拿这个杯子。"),
        "basic.water": .init(prompt: "The water is warm.", answer: "水", translation: "水是温的。"),
        "basic.no": .init(prompt: "No sugar, please.", answer: "不；没有", translation: "请不要加糖。"),
        "basic.some": .init(prompt: "We need some cups.", answer: "一些", translation: "我们需要一些杯子。"),
        "basic.have": .init(prompt: "Can I have a cup?", answer: "有；得到；吃喝", translation: "我能拿一个杯子吗？"),
        "basic.get": .init(prompt: "Can I get a clean cup?", answer: "得到；拿到", translation: "我能拿一个干净的杯子吗？"),
        "basic.ice": .init(prompt: "The ice is melting.", answer: "冰", translation: "冰正在融化。"),
        "basic.cold": .init(prompt: "My hands are cold.", answer: "冷的", translation: "我的手很冷。"),
        "basic.may": .init(prompt: "May we sit here?", answer: "可以；可能", translation: "我们可以坐这里吗？"),
        "basic.glass": .init(prompt: "The glass is clean.", answer: "玻璃杯", translation: "玻璃杯是干净的。"),
        "basic.bottle": .init(prompt: "Please fill this bottle.", answer: "瓶子", translation: "请把这个瓶子装满。"),
        "basic.out": .init(prompt: "We are out of cups.", answer: "用完了；没有了", translation: "我们的杯子用完了。"),
        "basic.please": .init(prompt: "Please wait here.", answer: "请；麻烦了", translation: "请在这里等。"),
        "help.help": .init(prompt: "Can you help me carry this bag?", answer: "帮助", translation: "你能帮我拿这个包吗？"),
        "help.helper": .init(prompt: "The helper is at the door.", answer: "帮手", translation: "帮手在门口。"),
        "help.helpful": .init(prompt: "Your note was helpful.", answer: "有帮助的", translation: "你的便条很有帮助。"),
        "help.helpless": .init(prompt: "Without a map, I felt helpless.", answer: "无助的", translation: "没有地图，我觉得很无助。"),
        "help.help-desk": .init(prompt: "Ask the help desk for a map.", answer: "服务台", translation: "向服务台要一张地图。"),
        "help.self-help": .init(prompt: "She reads a self-help book.", answer: "自助的", translation: "她在读一本自助书。"),
        "basic.need": .init(prompt: "I need a map.", answer: "需要", translation: "我需要一张地图。"),
        "basic.yes": .init(prompt: "Yes, I can carry it.", answer: "是；好的", translation: "好的，我能拿它。"),
        "basic.go": .init(prompt: "Go to the main desk.", answer: "去", translation: "去前台。"),
        "basic.to": .init(prompt: "Walk to the door.", answer: "到；向", translation: "走到门口。"),
        "basic.again": .init(prompt: "Please try again.", answer: "再一次", translation: "请再试一次。"),
        "basic.little": .init(prompt: "I need a little water.", answer: "一点", translation: "我需要一点水。"),
        "basic.box": .init(prompt: "The box is too heavy.", answer: "箱子", translation: "箱子太重了。"),
        "basic.help": .init(prompt: "I need help with this bag.", answer: "帮助", translation: "我需要有人帮我拿这个包。")
    ]
}


enum TransferAnswerEvaluation {
    static func outcome(answer: String, expected: String) -> String? {
        let accepted = expected
            .components(separatedBy: CharacterSet(charactersIn: "；;，,、/"))
            .map(normalize)
            .filter { !$0.isEmpty }
        let submitted = normalize(answer)
        guard !submitted.isEmpty else { return nil }
        if accepted.contains(submitted) { return "verified_correct" }
        return nil
    }

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .filter { !$0.isWhitespace && !$0.isPunctuation }
    }
}


extension TransferExamples47 {
    static func reviewPrompt(for word: Word, currentDay: CourseDay) -> TransferPrompt? {
        guard let days = try? DailyCourse.bundled.get().days else { return nil }
        let alreadyShown = Set(currentDay.starterExamples?.map(\.text) ?? [])
            .union([word.example, currentDay.bridge.text, currentDay.transfer.prompt, currentDay.nextTransfer.prompt])
            .union(currentDay.dialogue.map(\.text))
        for otherDay in days where otherDay.unitID != currentDay.unitID {
            guard let phrase = otherDay.starterExample(for: word.id),
                  !alreadyShown.contains(phrase.text) else { continue }
            return TransferPrompt(prompt: phrase.text, answer: word.primaryMeaning, translation: phrase.translation)
        }
        return nil
    }
}
