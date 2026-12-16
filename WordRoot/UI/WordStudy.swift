import SwiftData
import SwiftUI

/// The sound of a word on one line: IPA, its speaker, the part of speech and the reading aid.
struct WordPronunciationRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let word: Word
    let prefix: String
    let audioID: String
    var note: String? = nil
    @State private var hintOpen = false

    var body: some View {
        let hint = WordReadingAid.lookup(word.word, ipa: word.pronunciation)
        VStack(alignment: .leading, spacing: 2) {
            if typeSize.isAccessibilitySize {
                sound
                if let note { noteText(note) }
                if hint != nil { hintToggle }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        sound
                        if let note { noteText(note) }
                        Spacer(minLength: 4)
                        if hint != nil { hintToggle }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            sound
                            Spacer(minLength: 4)
                            if hint != nil { hintToggle }
                        }
                        if let note { noteText(note) }
                    }
                }
            }
            if let hint, hintOpen {
                Text(hint.sound).font(.headline).accessibilityIdentifier(prefix + ".readingSound")
                Text(hint.tip).font(.footnote).foregroundStyle(MapStyle.secondary)
            }
        }
    }

    private var sound: some View {
        HStack(spacing: 6) {
            Text(verbatim: "/\(word.pronunciation ?? "")/")
                .font(.system(.title3, design: .serif)).foregroundStyle(MapStyle.secondary)
                .accessibilityIdentifier(prefix + ".ipa")
            listen
        }
    }

    @ViewBuilder private var listen: some View {
        let button = SpeechButton(id: audioID, text: word.word, pronunciation: word.pronunciation,
                                  label: "听发音", identifier: prefix + ".audio.word")
        if typeSize.isAccessibilitySize { button } else { button.labelStyle(.iconOnly) }
    }

    private func noteText(_ note: String) -> some View {
        Text(note).font(.subheadline).foregroundStyle(MapStyle.secondary)
    }

    private var hintToggle: some View {
        Button { hintOpen.toggle() } label: {
            Label("中文谐音", systemImage: hintOpen ? "chevron.up" : "chevron.down")
                .font(.subheadline).fixedSize().frame(minHeight: 44)
        }
        .buttonStyle(.plain).foregroundStyle(MapStyle.pine)
        .accessibilityIdentifier(prefix + ".readingAid")
    }
}

struct StudyCard<Usage: View>: View {
    @Environment(SpeechPlayer.self) private var speaker
    @AppStorage("wordroot.course.autoGuide") private var autoGuide = true
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var firstWord = FirstWordListen()
    @State private var expanded = false
    @State private var failed = false
    let word: Word
    let prefix: String
    let soundID: String
    let showsExample: Bool
    let inferenceRevealed: Bool?
    let usage: Usage

    init(word: Word, prefix: String, soundID: String, showsExample: Bool = true,
         inferenceRevealed: Bool? = nil, @ViewBuilder usage: () -> Usage = { EmptyView() }) {
        self.word = word; self.prefix = prefix; self.soundID = soundID
        self.showsExample = showsExample; self.usage = usage(); self.inferenceRevealed = inferenceRevealed
    }

    /// Lesson cards read themselves aloud; cards opened elsewhere wait for a tap.
    private var guided: Bool { ["course", "family", "stage2"].contains(prefix) }

    private var firstListen: Bool {
        guided && firstWord.waiting(automatic: autoGuide, screenReader: voiceOver)
    }

    var body: some View {
        Group {
            if firstListen {
                VStack(alignment: .leading, spacing: 10) {
                    Label("先听一遍完整的词", systemImage: "ear").font(.headline)
                    Button("看拼写和音标") { firstWord.show() }
                        .frame(minHeight: 44).accessibilityIdentifier(prefix + ".showSpelling")
                }
            } else if let inferenceRevealed { discovery(revealed: inferenceRevealed) }
            else { teaching }
        }
        .onChange(of: firstListen, initial: true) { _, waiting in
            LessonPlaybackTrace.note("card \(soundID) \(word.id) " + (waiting ? "listening" : "visible"))
        }
        .onChange(of: speaker.segmentIndex, initial: true) { _, index in
            firstWord.segmentChanged(isCurrentWord: speaker.activeID == soundID, index: index)
        }
        .onChange(of: speaker.activeID) { old, new in
            if old == soundID, new != soundID { firstWord.show() }
        }
        .task(id: soundID) {
            guard guided, autoGuide else { firstWord.show(); return }
            if speaker.activeID != soundID { failed = !speaker.toggleGuide(id: soundID, lines: inferenceRevealed == false ? word.clueNarration : word.studyNarration) }
            if failed { firstWord.show() }
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private func discovery(revealed: Bool) -> some View {
        let parts = word.parts ?? []
        var spelling = AttributedString(word.word)
        spelling.foregroundColor = MapStyle.ink
        let amber = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? .systemYellow : UIColor(red: 0.52, green: 0.30, blue: 0.08, alpha: 1)
        })
        if let stem = parts.first(where: { !$0.text.hasPrefix("-") && !$0.text.hasSuffix("-") }),
           let range = spelling.range(of: stem.text) {
            spelling[range].foregroundColor = MapStyle.pine
            for affix in parts where affix.text.hasPrefix("-") || affix.text.hasSuffix("-") {
                let letters = affix.text.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                if let affixRange = spelling.range(of: letters), affixRange != range {
                    spelling[affixRange].foregroundColor = amber
                }
            }
        }
        return VStack(alignment: .leading, spacing: 16) {
            Text(spelling).font(.system(.largeTitle, design: .serif, weight: .bold))
                .accessibilityIdentifier(prefix + ".word")
            WordPronunciationRow(word: word, prefix: prefix, audioID: soundID + ".word")
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
            layout {
                ForEach(parts.indices, id: \.self) { index in
                    let part = parts[index]
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Text(part.text).font(.system(.title3, design: .serif, weight: .semibold))
                            SpeechButton(id: soundID + ".part.\(index)", wordPart: (word.id, index),
                                         label: "听 \(part.text) 的读音", identifier: prefix + ".partAudio.\(index)")
                                .labelStyle(.iconOnly)
                        }
                        Text(part.meaning).font(.body).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Divider().accessibilityHidden(true)
            if revealed {
                Text(word.meaning).font(.title2.bold()).accessibilityIdentifier(prefix + ".meaning")
                if word.id == "drink.drinkable" {
                    Image("DrinkableWater").resizable().scaledToFill()
                        .frame(maxWidth: .infinity).frame(height: 125).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
                }
                usage
            } else {
                Text("合起来是什么意思？").font(.title3.weight(.medium))
            }
        }
    }

    @ViewBuilder private var meaningPicture: some View {
        let image: String? = switch word.id {
        case "drink.drinkable": "DrinkableWater"
        case "basic.train": "WordTrain"
        default: nil
        }
        if let image {
            Image(image).resizable().scaledToFit().frame(maxHeight: 125)
                .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var exampleText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(word.example).font(.system(.title3, design: .serif, weight: .medium))
                .foregroundStyle(MapStyle.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(prefix + ".example")
            Spacer(minLength: 2)
            SpeechButton(id: soundID + ".example", text: word.example, label: "听例句",
                         identifier: prefix + ".audio.example")
                .labelStyle(.iconOnly)
        }
        Text(word.translation).font(.body).foregroundStyle(MapStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var partOfSpeechNote: String? {
        // Second-stage cards stay plain: no part of speech and no formation line.
        if word.isStage2 { return nil }
        let shown = !word.id.hasPrefix("basic.") || ["名词", "动词", "介词", "形容词", "副词"].contains(word.partOfSpeech)
        return shown ? word.partOfSpeech : nil
    }

    private var guideButton: some View {
        let active = speaker.activeID == soundID
        // Voice Control hears the words on screen as well as the fuller spoken label.
        let spokenNames: [String] = active ? ["停止", "停止讲解"] : ["讲解", "听老师讲记法"]
        return Button {
            failed = !speaker.toggleGuide(id: soundID, lines: word.studyNarration)
        } label: {
            Label(active ? "停止" : "讲解", systemImage: active ? "pause.circle.fill" : "play.circle.fill")
                .font(.subheadline.weight(.semibold)).fixedSize().frame(minHeight: 44)
        }
        .buttonStyle(.plain).foregroundStyle(MapStyle.pine)
        .accessibilityLabel(active ? "停止讲解" : "听老师讲记法")
        .accessibilityInputLabels(spokenNames)
        .accessibilityIdentifier(prefix + ".demo")
        .accessibilityValue(active ? "带读中" : "可播放")
    }

    private var spelling: some View {
        Text(word.word).font(.system(.largeTitle, design: .serif, weight: .bold))
            .foregroundStyle(MapStyle.ink).accessibilityIdentifier(prefix + ".word")
    }

    /// The guide button sits beside the word. A word too long for that keeps its size and the button drops below.
    @ViewBuilder private var wordLine: some View {
        let stacked = VStack(alignment: .leading, spacing: 0) {
            spelling.fixedSize(horizontal: false, vertical: true)
            guideButton
        }
        if typeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    spelling.lineLimit(1)
                    Spacer(minLength: 4)
                    guideButton
                }
                stacked
            }
        }
    }

    /// Word, sound and meaning first, then how it is built and one sentence: all on one screen.
    private var teaching: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                wordLine
                WordPronunciationRow(word: word, prefix: prefix, audioID: soundID + ".word", note: partOfSpeechNote)
                Text(word.meaning).font(.title2.weight(.semibold)).foregroundStyle(MapStyle.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(prefix + ".meaning")
            }
            meaningPicture
            if let parts = word.parts, let combined = word.combined {
                WordPartsView(word: word, parts: parts, combined: combined, formation: word.formation, soundID: soundID, prefix: prefix)
            }
            if word.parts == nil && !word.id.hasPrefix("basic.") && !word.isStage2 {
                Text(word.formation).font(.title3.weight(.medium)).foregroundStyle(MapStyle.pine)
                    .accessibilityIdentifier(prefix + ".formation")
            }
            if word.parts == nil {
                Text(word.plainCue ?? word.memoryCue).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(prefix + ".coach.word")
            }
            if failed { Text("声音暂时无法播放，请再点一次。").font(.footnote) }
            usage
            if showsExample, !word.example.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    IllustratedSentence(text: word.example, imageID: prefix + ".exampleScene") { exampleText }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
                .overlay(alignment: .top) { Rectangle().fill(MapStyle.line).frame(height: 1) }
            }
        }
        .onDisappear { if let id = speaker.activeID, id.hasPrefix(soundID) { speaker.stop(id: id) } }
    }
}

struct WordOverviewGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let words: [Word]
    let prefix: String
    var learned: Set<String> = []
    var concealNewDerivatives = false
    /// Three columns even for a short list, when it shares a full screen with another list.
    var dense = false
    let select: (Word) -> Void

    private var columnCount: Int {
        if typeSize.isAccessibilitySize { return 1 }
        return (dense || words.count > 18) && typeSize <= .large ? 3 : 2
    }

    var body: some View {
        let repeated = Set(Dictionary(grouping: words, by: \.word).filter { $0.value.count > 1 }.keys)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 6),
                                 count: columnCount), alignment: .leading, spacing: columnCount == 3 ? 2 : 4) {
            ForEach(words) { word in
                Button { select(word) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 2) {
                            Text(verbatim: word.word)
                                .font(.system(.callout, design: .serif, weight: .semibold))
                                .foregroundStyle(MapStyle.pine)
                            if learned.contains(word.id) {
                                Image(systemName: "checkmark").font(.caption2).foregroundStyle(MapStyle.pine)
                            }
                        }
                        let concealed = concealNewDerivatives && word.inferenceStemID != nil && !learned.contains(word.id)
                        let gloss = concealed ? "拆词学" : word.primaryMeaning
                        Text(repeated.contains(word.word) ? "\(word.partOfSpeech) · \(gloss)" : gloss)
                            .font(.footnote).foregroundStyle(MapStyle.ink)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(MapStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(concealNewDerivatives ? word.lessonLabel(credited: learned) : "\(word.word)，\(word.partOfSpeech)，\(word.meaning)")
                .accessibilityValue(learned.contains(word.id) ? "已学" : "")
                .accessibilityIdentifier(prefix + word.id)
            }
        }
    }
}

struct StudiedWordsList: View {
    @State private var selected: Word?
    let words: [Word]
    let prefix: String

    var body: some View {
        WordOverviewGrid(words: words, prefix: prefix + ".word.") { selected = $0 }
            .sheet(item: $selected) { word in
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(word.word).font(.system(.largeTitle, design: .serif, weight: .bold))
                                .foregroundStyle(MapStyle.pine)
                            WordPronunciationRow(word: word, prefix: prefix + "." + word.id,
                                                 audioID: prefix + ".listen." + word.id)
                            Text(word.meaning).font(.title3)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding()
                    }
                    .background(MapStyle.page)
                    .navigationTitle("读音和词义").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { selected = nil }.accessibilityIdentifier(prefix + ".closeWord")
                    } }
                }
                .presentationDetents([.medium, .large])
            }
    }
}

struct FamilyStudyView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(SpeechPlayer.self) private var speaker
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage private var cursor: String
    @State private var revealedID: String?
    @State private var cardsOpen = false
    @State private var earlierRound: ReviewRound?
    @State private var saveFailed = false
    let family: WordFamily
    let lexicon: Lexicon

    init(family: WordFamily, lexicon: Lexicon) {
        self.family = family
        self.lexicon = lexicon
        _cursor = AppStorage(wrappedValue: "", "wordroot.familyStudy." + family.id)
    }

    private var done: Bool { cursor == "finished" }
    private var index: Int { family.words.firstIndex { $0.id == cursor } ?? 0 }
    private var word: Word { family.words[index] }
    private var soundID: String { "family.study." + word.id }
    private var canInfer: Bool {
        guard let stem = word.inferenceStemID else { return false }
        return family.words.prefix(index).contains { $0.id == stem }
    }
    private var isHidden: Bool { canInfer && revealedID != word.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                if done {
                    Text("\(family.root) 词族学完了").font(.title.bold()).accessibilityIdentifier("family.done")
                    Text("这一组学过的 \(family.words.count) 个用法").font(.headline)
                    StudiedWordsList(words: family.words, prefix: "family.recap")
                    Button("从第一个词再看") { cursor = family.words[0].id }
                    Button("回到上一页") { dismiss() }
                } else {
                    Text("第 \(index + 1) / \(family.words.count) 个用法").font(.headline)
                        .foregroundStyle(MapStyle.secondary).accessibilityIdentifier("family.position")
                    StudyCard(word: word, prefix: "family", soundID: soundID,
                              inferenceRevealed: canInfer ? !isHidden : nil) {
                        if canInfer {
                            Text(word.example).font(.headline).accessibilityIdentifier("family.context.line")
                            Text(word.translation).foregroundStyle(MapStyle.secondary)
                        }
                    }
                    .id(word.id)
                    if !isHidden, index >= 2, (index + 1).isMultiple(of: 3) {
                        Button {
                            stopFamilyAudio()
                            earlierRound = ReviewRound(words: Array(family.words.prefix(index - 1).suffix(2)))
                        } label: {
                            Label("回想前面学过的词", systemImage: "ear").frame(minHeight: 44)
                        }.accessibilityIdentifier("family.recallEarlier")
                    }
                    if isHidden {
                        Button("看词义") { revealedID = word.id }
                            .frame(minHeight: 44).accessibilityIdentifier("family.revealMeaning")
                    } else if typeSize.isAccessibilitySize {
                        sentenceLink
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
        .id(cursor)
        .onChange(of: cursor) { _, _ in revealedID = nil }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !done { LessonRootReminder(family: family, prefix: "family", soundID: soundID + ".reminder") }
        }
        .background(MapStyle.page.ignoresSafeArea()).navigationTitle("学完整个词族")
        .navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if done {
                Button {
                    stopFamilyAudio()
                    cardsOpen = true
                } label: {
                    Label("练 \(family.root) 词族听音卡", systemImage: "ear").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }.buttonStyle(.borderedProminent).tint(MapStyle.accent).foregroundStyle(MapStyle.onAccent)
                    .padding(.horizontal).padding(.vertical, 5).background(MapStyle.page)
                    .accessibilityIdentifier("family.recapCards")
            } else {
                VStack(spacing: 0) {
                    if !typeSize.isAccessibilitySize, !isHidden { sentenceLink }
                    HStack {
                        if index > 0 { Button("上一词") { cursor = family.words[index - 1].id } }
                        Button(index + 1 < family.words.count ? "下一词 · \(family.words[index + 1].word)" : "学完整组") {
                            do {
                                if !isHidden { _ = try CourseReview.seed(word.id, in: context) }
                                try context.save()
                                cursor = index + 1 < family.words.count ? family.words[index + 1].id : "finished"
                            } catch {
                                context.rollback()
                                saveFailed = true
                            }
                        }.buttonStyle(.borderedProminent).accessibilityIdentifier("family.next")
                    }
                }.frame(maxWidth: .infinity).padding(8).background(MapStyle.page)
            }
        }
        .sheet(item: $earlierRound) { MemoryCardsSheet(words: $0.words, lexicon: lexicon) }
        .sheet(isPresented: $cardsOpen) { MemoryCardsSheet(words: family.words, lexicon: lexicon, family: family) }
        .alert("这个词的学习记录还没保存", isPresented: $saveFailed) {
            Button("知道了", role: .cancel) {}
        }
        .onDisappear { stopFamilyAudio() }
    }

    @ViewBuilder private var sentenceLink: some View {
        if let course = try? DailyCourse.bundled.get(),
           let number = course.firstDayBySense[word.id], let day = course[number] {
            NavigationLink { TransferPracticeView(day: day, later: false, meaningWord: word) } label: {
                Label("合上词卡，在句子里试试", systemImage: "text.bubble")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(MapStyle.pine)
                .accessibilityIdentifier("family.trySentence")
        }
    }

    private func stopFamilyAudio() {
        if let id = speaker.activeID, id.hasPrefix("family.") { speaker.stop(id: id) }
    }
}
