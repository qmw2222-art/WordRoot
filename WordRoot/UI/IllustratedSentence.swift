import SwiftUI

// Match the sentence actually being shown. A lesson can use the same word in a different scene.
private enum SentenceScene: String {
    case drinking = "DrinkingAction", ice = "IcedWater", fullBottle = "FullBottle"
    case emptyBottle = "EmptyBottle", requestWater = "RequestWater"
    case askingHelp = "AskingHelp", liftingBox = "LiftingBox"

    init?(sentence: String) {
        switch sentence {
        case "I drink water.": self = .drinking
        case "A glass of cold water with ice, please.": self = .ice
        case "Is this bottle full?": self = .fullBottle
        case "This bottle is empty.": self = .emptyBottle
        case "May I have some water?", "Can I have some water?", "Water, please.": self = .requestWater
        case "Can you help me?", "I need a little help.", "I need some help.": self = .askingHelp
        case "Help me lift this box.", "I help you.": self = .liftingBox
        default: return nil
        }
    }

    var description: String {
        switch self {
        case .drinking: "一个人举起玻璃杯，正在喝水"
        case .ice: "一杯凉水，水面上浮着几块冰"
        case .fullBottle: "透明水瓶里装着水，水面接近瓶口"
        case .emptyBottle: "透明水瓶是空的"
        case .requestWater: "服务员递来一杯水，客人伸手去接"
        case .askingHelp: "旅客向工作人员求助，两人一起看地图"
        case .liftingBox: "两个人一起抬起一个箱子"
        }
    }
}

struct IllustratedSentence<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let text: String
    let imageID: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let scene = SentenceScene(sentence: text) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 8, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(scene.rawValue).resizable().scaledToFit()
                    .frame(width: typeSize.isAccessibilitySize ? 160 : 112)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel(Text(verbatim: scene.description))
                    .accessibilityIdentifier(imageID)
            }
        } else {
            content()
        }
    }
}
