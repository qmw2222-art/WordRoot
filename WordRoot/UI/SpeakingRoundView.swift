import SwiftData
import SwiftUI

/// See the Chinese, say the English word. Words that were said least recently come first.
struct SpeakingRoundView: View {
    let day: Int
    let lexicon: Lexicon

    /// A shorter plan asks for fewer words, a longer one for more.
    static func roundSize(minutes: Int) -> Int { minutes <= 30 ? 4 : (minutes >= 60 ? 10 : 6) }

    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @Query private var cards: [ReviewCardRecord]
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var words: [Word]?
    @State private var index = 0
    @State private var attempt: String?
    @State private var said = 0
    @State private var audioFailed = false

    private var word: Word? { words.flatMap { $0.indices.contains(index) ? $0[index] : nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let word { card(word) } else if let words { summary(count: words.count) }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 640).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(MapStyle.page.ignoresSafeArea())
        .navigationTitle("第 \(day) 天 · 说出来").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        .onAppear { if words == nil { words = Self.pick(from: cards, lexicon: lexicon, journal: StudyJournal.decode(journalData)) } }
        .onDisappear { if let id = speaker.activeID, id.hasPrefix("speaking.") { speaker.stop(id: id) } }
    }

    static func pick(from cards: [ReviewCardRecord], lexicon: Lexicon, journal: StudyJournal) -> [Word] {
        let learned = Set(cards.map(\.senseID)).compactMap { lexicon.word(id: $0) }
        return Array(learned.sorted {
            let a = journal.producedAt[$0.id] ?? .distantPast, b = journal.producedAt[$1.id] ?? .distantPast
            return a == b ? $0.id < $1.id : a < b
        }.prefix(roundSize(minutes: journal.dailyMinutes)))
    }

    private func card(_ word: Word) -> some View {
        Group {
            Text("第 \(index + 1) 个 · 共 \(words?.count ?? 0) 个").font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("用英语怎么说？").font(.subheadline).foregroundStyle(MapStyle.secondary)
                Text(word.primaryMeaning).font(.system(size: 40, weight: .bold)).foregroundStyle(MapStyle.ink)
                    .accessibilityIdentifier("speaking.prompt")
                Text(word.translation).font(.body).foregroundStyle(MapStyle.secondary)
            }
            if let attempt {
                let matched = SpokenText.coverage(of: word.word, in: attempt) == 1
                Label(matched ? "说对了" : "对照一下", systemImage: matched ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                    .font(.headline).foregroundStyle(matched ? MapStyle.accent : MapStyle.ink)
                    .accessibilityIdentifier("speaking.result")
                if !attempt.isEmpty { Text("你说的：" + attempt).foregroundStyle(MapStyle.secondary) }
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(word.word).font(.system(.title, design: .serif, weight: .bold)).foregroundStyle(MapStyle.ink)
                        Text(word.example).font(.system(.body, design: .serif)).foregroundStyle(MapStyle.ink)
                    }
                    Spacer(minLength: 0)
                    Button {
                        audioFailed = !speaker.toggleGuide(id: "speaking.answer", lines: [
                            .english(word.word, pronunciation: word.pronunciation), .english(word.example, pauseBefore: 0.3)
                        ])
                    } label: {
                        SoundIcon(id: "speaking.answer", idle: "speaker.wave.2.circle.fill", active: "stop.circle.fill")
                            .font(.title2).foregroundStyle(MapStyle.accent).frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("听单词和例句").soundState(of: "speaking.answer")
                        .prepares([word.example])
                }
                if audioFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote).foregroundStyle(MapStyle.secondary) }
                Button { advance(word, matched: matched) } label: {
                    Text(index + 1 < (words?.count ?? 0) ? "下一个" : "完成").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("speaking.next")
            } else {
                SpeakOrTypeField(prompt: "也可以打字") { attempt = $0 }
                Button("想不起来，看答案") { attempt = "" }.frame(minHeight: 44)
                    .accessibilityIdentifier("speaking.reveal")
            }
        }
    }

    private func summary(count: Int) -> some View {
        Group {
            if count == 0 {
                Text("学过几个词以后，这里会让你看中文说英文。").font(.body).foregroundStyle(MapStyle.secondary)
            } else {
                Label("说完了", systemImage: "checkmark.seal.fill").font(.title2.weight(.bold)).foregroundStyle(MapStyle.ink)
                Text("\(count) 个词里说对了 \(said) 个。").font(.body).foregroundStyle(MapStyle.secondary)
                    .accessibilityIdentifier("speaking.summary")
            }
            Button { dismiss() } label: { Text("回到今天的任务").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent)
                .accessibilityIdentifier("speaking.done")
        }
    }

    private func advance(_ word: Word, matched: Bool) {
        if let id = speaker.activeID { speaker.stop(id: id) }
        let total = said + (matched ? 1 : 0)
        said = total
        attempt = nil
        var journal = StudyJournal.decode(journalData).marking(.now)
        journal.producedAt[word.id] = .now
        let last = index + 1 >= (words?.count ?? 0)
        if last {
            journal = journal.updating(day: day) {
                $0.speakingDoneAt = $0.speakingDoneAt ?? .now
                $0.speakingSaid = max($0.speakingSaid ?? 0, total)
            }
        }
        journalData = journal.encoded
        index += 1
    }
}
