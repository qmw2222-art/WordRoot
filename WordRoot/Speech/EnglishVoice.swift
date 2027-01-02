/// The English voices a learner can choose. Heart is the one every lesson was first made with, and the only one
/// whose sentences are recorded. The words of the others are recorded too; the phone makes their sentences itself.
enum EnglishVoice: String, CaseIterable, Identifiable {
    case heart = "af_heart", bella = "af_bella", sarah = "af_sarah", kore = "af_kore", aoede = "af_aoede"
    case nova = "af_nova", alloy = "af_alloy"
    case michael = "am_michael", fenrir = "am_fenrir", puck = "am_puck"

    static let storageKey = "wordroot.lessonVoice"
    static let standard = EnglishVoice.heart
    /// Recorded in every voice, so the settings page can play it at once.
    static let sample = "Hello. It’s nice to meet you. How are you today?"

    var id: String { rawValue }
    var label: String { rawValue.hasPrefix("am_") ? name + " · 美式男声" : name + " · 美式女声" }

    private var name: String {
        switch self {
        case .heart: "Heart"
        case .bella: "Bella"
        case .sarah: "Sarah"
        case .kore: "Kore"
        case .aoede: "Aoede"
        case .nova: "Nova"
        case .alloy: "Alloy"
        case .michael: "Michael"
        case .fenrir: "Fenrir"
        case .puck: "Puck"
        }
    }
}
