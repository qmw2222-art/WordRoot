import SwiftUI

struct RootPronunciationRow: View {
    let family: WordFamily
    let prefix: String
    let soundID: String
    let ink: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if !family.rootContext.isEmpty {
                Text("\(family.rootSpoken) · \(family.rootContext)").font(.footnote)
            }
            HStack(spacing: 4) {
                Text(verbatim: "/\(family.rootIPA)/").font(.system(.title3, design: .serif))
                    .accessibilityIdentifier(prefix + ".rootIPA")
                SpeechButton(id: soundID, text: family.rootSpoken, pronunciation: family.rootIPA,
                             label: "听 \(family.rootSpoken) 的读音", identifier: prefix + ".audio.root", ink: ink)
                    .labelStyle(.iconOnly)
            }
        }.foregroundStyle(ink)
    }
}

struct WordPartsView: View {
    @Environment(SpeechPlayer.self) private var speaker
    let word: Word
    let parts: [WordPart]
    let combined: String
    let formation: String
    let soundID: String
    let prefix: String

    private func isCurrent(_ index: Int) -> Bool {
        if speaker.activeID == soundID + ".part.\(index)" {
            return speaker.segmentIndex == 1 || speaker.highlightedPart == index
        }
        guard speaker.activeID == soundID, let line = speaker.segmentIndex, line >= 2 else { return false }
        let partStart = 2 + index * 2
        return line == partStart || line == partStart + 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(parts.map(\.text).joined(separator: "  +  ")).font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(MapStyle.pine).accessibilityLabel(formation).accessibilityIdentifier(prefix + ".formation")
            ForEach(parts.indices, id: \.self) { index in
                let part = parts[index]
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(part.text).font(.system(.headline, design: .serif))
                        Text(part.meaning).font(.subheadline)
                    }
                    Spacer(minLength: 4)
                    Text(verbatim: "/\(part.ipa)/").font(.system(.body, design: .serif))
                        .accessibilityIdentifier(prefix + ".partIPA.\(index)")
                    SpeechButton(id: soundID + ".part.\(index)", wordPart: (word.id, index),
                                 label: "听 \(part.text) 在 \(word.word) 里的读音", identifier: prefix + ".partAudio.\(index)")
                        .labelStyle(.iconOnly)
                }
                .padding(.horizontal, 8)
                .foregroundStyle(MapStyle.pine)
                .background(isCurrent(index) ? MapStyle.tintSurface : .clear, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .contain)
                .accessibilityValue(isCurrent(index) ? "正在讲这一段" : "")
                .accessibilityIdentifier(prefix + ".part.\(index)")
            }
            Text(combined).font(.body.weight(.medium)).padding(.top, 3)
                .accessibilityLabel(parts.map { "\($0.text)，\($0.meaning)" }.joined(separator: "。") + "。" + combined)
                .accessibilityIdentifier(prefix + ".coach.word")
        }
    }
}

/// How a sentence shows the meaning of each of its phrases. The learner chooses in the settings.
enum PhraseMeanings: String, CaseIterable, Identifiable {
    case shown, onTap

    static let storageKey = "wordroot.phraseMeanings"
    static let standard = PhraseMeanings.onTap

    var id: String { rawValue }
    var label: String {
        switch self {
        case .shown: "直接显示"
        case .onTap: "点击显示"
        }
    }
}

struct SentenceInStudy: View {
    let text: String
    let translation: String
    let neighbors: [Word]
    let current: String?
    let soundID: String
    let open: (String) -> Void
    var pieces: [LessonPhrase.Piece] = []
    /// A word card shows its sentence on the page itself; the lesson overview keeps the panel.
    var framed = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(PhraseMeanings.storageKey) private var phraseMeanings = PhraseMeanings.standard
    @State private var showingPieces = false

    /// Phrases that are always shown need no switch.
    private var hasSwitch: Bool { !pieces.isEmpty && phraseMeanings == .onTap }

    /// The phrase-by-phrase switch gets a line of its own in the panel and at the largest text sizes.
    private var togglesOnOwnLine: Bool { framed || typeSize.isAccessibilitySize }

    var body: some View {
        if framed {
            MapPanel { lines }
        } else {
            lines.padding(.top, 10)
                .overlay(alignment: .top) { Rectangle().fill(MapStyle.line).frame(height: 1) }
        }
    }

    private var piecesToggle: some View {
        Button { showingPieces.toggle() } label: {
            Label("逐段看意思", systemImage: showingPieces ? "chevron.up" : "chevron.down")
                .font(.subheadline).fixedSize().frame(minHeight: 44)
        }
        .buttonStyle(.plain).foregroundStyle(MapStyle.pine)
        .accessibilityIdentifier("course.context.pieces")
        .accessibilityValue(showingPieces ? "已展开" : "已收起")
    }

    private var translationText: some View {
        Text(translation).font(.subheadline).foregroundStyle(MapStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var others: [Word] { neighbors.filter { $0.id != current } }

    private var lines: some View {
        VStack(alignment: .leading, spacing: framed ? 6 : 2) {
            if togglesOnOwnLine || !hasSwitch || others.isEmpty {
                arrangement(switchBesideLinks: false)
            } else {
                // On a word card the phrase-by-phrase switch shares the line of links to the
                // sentence's other words when they leave it room, and the translation's line otherwise.
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 2) { arrangement(switchBesideLinks: true) }
                    VStack(alignment: .leading, spacing: 2) { arrangement(switchBesideLinks: false) }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func arrangement(switchBesideLinks: Bool) -> some View {
        let sentence = IllustratedSentence(text: text, imageID: "course.context.scene") {
            HStack(alignment: .firstTextBaseline) {
                Text(text).font(.system(.title3, design: .serif, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("course.context.line")
                Spacer(minLength: 2)
                SpeechButton(id: soundID, text: text, label: "听这句话", identifier: "course.context.audio")
                    .labelStyle(.iconOnly)
            }
            if togglesOnOwnLine || !hasSwitch || switchBesideLinks {
                translationText
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    translationText
                    Spacer(minLength: 4)
                    piecesToggle
                }
            }
        }
        if switchBesideLinks {
            // Wrapping text asks for no width here, so only the line of links and the switch
            // decides whether this arrangement fits.
            sentence.frame(idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 7) {
                wordLinks(others)
                Spacer(minLength: 4)
                piecesToggle
            }
            pieceLines.frame(idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        } else {
            sentence
            if hasSwitch, togglesOnOwnLine { piecesToggle }
            pieceLines
            if !others.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) { wordLinks(others) }
                    VStack(alignment: .leading, spacing: 3) { wordLinks(others) }
                }
            }
        }
    }

    @ViewBuilder private var pieceLines: some View {
        if showingPieces || phraseMeanings == .shown {
            ForEach(pieces.indices, id: \.self) { index in
                let piece = pieces[index]
                Text(piece.text.trimmingCharacters(in: CharacterSet(charactersIn: ".,?!")) + " · " + piece.meaning)
                    .font(.subheadline).accessibilityIdentifier("course.context.piece.\(index)")
            }
        }
    }

    private func formInSentence(_ word: Word) -> String {
        guard let form = word.exampleForm else { return word.word }
        let tokens = text.lowercased().split { !$0.isLetter }
        return tokens.contains(Substring(form.lowercased())) ? form : word.word
    }

    @ViewBuilder private func wordLinks(_ words: [Word]) -> some View {
        ForEach(words) { word in
            Button { open(word.id) } label: {
                HStack(spacing: 4) {
                    Text("\(formInSentence(word))（\(word.primaryMeaning)）").font(.system(.body, design: .serif, weight: .semibold))
                    Image(systemName: "arrow.up.right").font(.caption2)
                }.fixedSize(horizontal: false, vertical: true).padding(.horizontal, 7).frame(minHeight: 44)
            }.buttonStyle(.plain).foregroundStyle(MapStyle.pine)
                .accessibilityLabel("学 \(word.word)，\(word.primaryMeaning)")
                .accessibilityIdentifier("course.context." + word.id)
        }
    }
}

struct LessonRootReminder: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let family: WordFamily
    let prefix: String
    let soundID: String

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 3) {
                    Text(family.rootKind == "词根" ? "本课词根" : "本课熟词").font(.subheadline)
                    Text(family.root).font(.system(.headline, design: .serif))
                        .accessibilityIdentifier(prefix + ".reminder.root")
                    Text(family.meaning).font(.subheadline.weight(.medium))
                        .accessibilityIdentifier(prefix + ".reminder.meaning")
                    if !family.rootContext.isEmpty {
                        Text("\(family.rootContext)读 \(family.rootSpoken)")
                            .font(.caption).foregroundStyle(MapStyle.secondary)
                    }
                    HStack(spacing: 0) {
                        Text(verbatim: "/\(family.rootIPA)/").font(.system(.callout, design: .serif))
                        SpeechButton(id: soundID, text: family.rootSpoken, pronunciation: family.rootIPA,
                                     label: "听 \(family.rootSpoken) 的教学示范", identifier: prefix + ".reminder.audio")
                            .labelStyle(.iconOnly)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: 620).frame(maxWidth: .infinity)
                .background(MapStyle.tintSurface).foregroundStyle(MapStyle.pine)
            } else {
                HStack(alignment: .center, spacing: 5) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(family.rootKind == "词根" ? "本课词根" : "本课熟词").font(.subheadline)
                            Text(family.root).font(.system(.headline, design: .serif))
                                .accessibilityIdentifier(prefix + ".reminder.root")
                            Text(family.meaning).font(.subheadline.weight(.medium))
                                .accessibilityIdentifier(prefix + ".reminder.meaning")
                        }
                        if !family.rootContext.isEmpty {
                            Text("\(family.rootContext)读 \(family.rootSpoken)")
                                .font(.caption).foregroundStyle(MapStyle.secondary)
                        }
                    }
                    Spacer(minLength: 3)
                    HStack(spacing: 0) {
                        Text(verbatim: "/\(family.rootIPA)/").font(.system(.callout, design: .serif))
                        SpeechButton(id: soundID, text: family.rootSpoken, pronunciation: family.rootIPA,
                                     label: "听 \(family.rootSpoken) 的教学示范", identifier: prefix + ".reminder.audio")
                            .labelStyle(.iconOnly)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 2).frame(maxWidth: 620)
                .frame(maxWidth: .infinity).background(MapStyle.tintSurface).foregroundStyle(MapStyle.pine)
            }
        }
    }
}

