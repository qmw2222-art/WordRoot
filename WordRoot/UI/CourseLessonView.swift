import SwiftData
import SwiftUI

struct CourseLessonView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(SpeechPlayer.self) private var speaker
    @Query private var records: [CourseDayRecord]
    @AppStorage(StudyJournal.storageKey) private var planData = Data()
    @AppStorage("wordroot.course.autoGuide") private var autoGuide = true
    @AppStorage(ReviewLoad.newWordsKey) private var newWordsToday = ""
    @State private var step: Int?
    @State private var revealedWordID: String?
    @State private var entered = false
    @State private var checkingWordMeaning = false
    @State private var showingCards = false
    @State private var earlierRound: ReviewRound?
    @State private var showBaseline = false
    @State private var showingFamilyRecap = false
    @State private var failed = false
    @State private var audioFailed = false
    @State private var retry: PendingSave?
    let day: CourseDay
    let fromBeginning: Bool
    let isCurrentLesson: () -> Bool
    /// While many reviews are waiting, the lesson stops after this many new words a day.
    let newWordLimit: Int?
    /// Words this lesson teaches for the first time; words it only uses again do not count as new.
    let newWordIDs: Set<String>
    let nextFamily: WordFamily?
    let family: WordFamily
    let lexicon: Lexicon
    let openWord: (String) -> Void
    let returnToCourse: () -> Void
    let nextDay: () -> Void

    private struct PendingSave {
        let target: Int
        let add: String?
        let complete: Bool
        var reviewFamily = false
        var returnHome = false
    }

    init(day: CourseDay, fromBeginning: Bool, isCurrentLesson: @escaping () -> Bool, newWordLimit: Int? = nil,
         newWordIDs: Set<String>, nextFamily: WordFamily?, family: WordFamily,
         lexicon: Lexicon, openWord: @escaping (String) -> Void,
         returnToCourse: @escaping () -> Void, nextDay: @escaping () -> Void) {
        self.day = day; self.fromBeginning = fromBeginning; self.nextFamily = nextFamily
        self.isCurrentLesson = isCurrentLesson
        self.newWordLimit = newWordLimit
        self.newWordIDs = newWordIDs
        self.family = family; self.lexicon = lexicon
        self.openWord = openWord; self.returnToCourse = returnToCourse; self.nextDay = nextDay
        let id = day.recordID
        _records = Query(filter: #Predicate<CourseDayRecord> { $0.day == id })
    }

    private var record: CourseDayRecord? { records.first }
    private var position: Int { step ?? (fromBeginning ? 0 : record?.position(in: day) ?? 0) }
    private var teachingPosition: Int { day.teachingPosition(for: position) }
    private var finished: Bool { record?.isFinished(in: day) == true }
    /// Whether this day's pattern or dialogue is still waiting on the home screen.
    private var planOwed: Bool {
        let log = StudyJournal.decode(planData).days[day.id], content = DailyContent.bundled
        return (content.patterns[day.id] != nil && log?.patternDoneAt == nil)
            || (content.dialogues[day.id] != nil && log?.listeningDoneAt == nil)
    }
    private var learned: Set<String> { record?.credited(in: day) ?? [] }
    private var words: [Word] { day.words(in: lexicon) }
    private var studiedWords: [Word] { words.filter { learned.contains($0.id) } }
    private var studiedFamilyWords: [Word] {
        let familyIDs = Set(family.words.map(\.id))
        return studiedWords.filter { familyIDs.contains($0.id) }
    }
    private var missingFamilyIDs: [String] { day.taughtFamilyIDs.filter { !learned.contains($0) } }
    private var supplementTitle: String { "补学 " + family.root + " 剩下的 " + String(missingFamilyIDs.count) + " 个词" }
    private var word: Word? { (1...words.count).contains(position) ? words[position - 1] : nil }
    private var returnFromPracticeTitle: String {
        word.map { "继续学 \($0.studyLabel)" } ?? "回到本课小结"
    }
    private var usesInference: Bool {
        word?.canInferMeaning(credited: learned) == true
    }
    private var awaitingMeaning: Bool { usesInference && revealedWordID != word?.id }
    private var sound: String { "course.\(day.id).\(position)" }

    var body: some View {
        VStack(spacing: 0) {
            if !typeSize.isAccessibilitySize, word != nil, !usesInference {
                LessonRootReminder(family: family, prefix: "course", soundID: sound + ".reminder")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if position == 0 { opening }
                    else if let word {
                        if !family.words.contains(where: { $0.id == word.id }) {
                            if learned.isSuperset(of: day.wordIDs), !missingFamilyIDs.isEmpty {
                                Button(supplementTitle, action: openRemainingFamily)
                                    .accessibilityIdentifier("course.supplementFamily")
                            }
                        }
                        if !typeSize.isAccessibilitySize, day.studyGroup(at: teachingPosition) != nil {
                            courseWordHeader(word)
                        }
                        if !showingFamilyRecap { StudyCard(word: word, prefix: "course", soundID: sound,
                                                         showsExample: !repeatsCourseSentence(for: word),
                                                         inferenceRevealed: usesInference ? !awaitingMeaning : nil) {
                            if usesInference || hasDistinctCourseExample(for: word) {
                                sentence(for: word)
                            }
                        }.id(word.id) }
                        if typeSize.isAccessibilitySize {
                            if !usesInference {
                                LessonRootReminder(family: family, prefix: "course", soundID: sound + ".reminder")
                            }
                            if day.studyGroup(at: teachingPosition) != nil {
                                courseWordHeader(word)
                            }
                        }
                        if typeSize.isAccessibilitySize, !awaitingMeaning {
                            // Large text keeps the full labels, one under another, in the scrolling page.
                            if !earlierWords.isEmpty {
                                Button(action: recallEarlier) {
                                    Label("回想前面学过的词", systemImage: "ear").frame(minHeight: 44)
                                }.accessibilityIdentifier("course.recallEarlier")
                            }
                            if !word.example.isEmpty { tryNewSentenceButton(for: word) }
                        }
                        if typeSize.isAccessibilitySize, offersTalk(after: word) { talkLink }
                        if typeSize.isAccessibilitySize, !awaitingMeaning, lexicon.entry(id: word.id) != nil {
                            Button { openWord(word.id) } label: {
                                Label("沿 \(word.word) 看关联词", systemImage: "point.3.connected.trianglepath.dotted")
                                    .frame(minHeight: 44)
                            }.accessibilityIdentifier("course.related.\(word.id)")
                        }
                    } else { recap }
                }
                .padding(.horizontal, word == nil ? 16 : 20)
                .padding(.top, word == nil ? 8 : 12).padding(.bottom, word == nil ? 20 : 8)
                .frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(position)
            if typeSize.isAccessibilitySize {
                if justLearnedFamily && !awaitingMeaning {
                    Button { advance(practiceFamily: true) } label: {
                        Label("先不看词表，练听音", systemImage: "ear")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .foregroundStyle(MapStyle.pine)
                    .accessibilityIdentifier("course.practiceFamily")
                }
            } else if !awaitingMeaning, let word {
                sidePathRow(sidePaths(for: word))
            }
            controls
        }
        .background(MapStyle.page.ignoresSafeArea()).foregroundStyle(MapStyle.ink)
        .toolbar(.visible, for: .navigationBar).toolbarBackground(MapStyle.page, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { planData = StudyJournal.decode(planData).marking(.now).encoded }
        .navigationTitle("第 \(day.id) 天").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !studiedFamilyWords.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { stopAudio(); showingFamilyRecap = true } label: { Image(systemName: "list.bullet") }
                        .accessibilityLabel("查看学过的 \(family.root) 词表")
                        .accessibilityIdentifier("course.familyReview")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    autoGuide.toggle()
                    if autoGuide { playGuide() } else { stopAudio() }
                } label: { Image(systemName: autoGuide ? "speaker.wave.2" : "speaker.slash") }
                .accessibilityLabel(autoGuide ? "关闭自动讲解" : "开启自动讲解")
                .accessibilityIdentifier("course.lessonAutoVoice")
            }
        }
        .onAppear {
            guard !entered, isCurrentLesson() else { return }
            entered = true
            if records.isEmpty || fromBeginning { save(PendingSave(target: 0, add: nil, complete: false)) }
            if autoGuide && position == 0 { playGuide() }
        }
        .onChange(of: position) { _, next in revealedWordID = nil; if entered && autoGuide && next == 0 { playGuide() } }
        .onDisappear { stopAudio() }
        .accessibilityHidden(checkingWordMeaning)
        .navigationDestination(isPresented: $checkingWordMeaning) {
            if let word { TransferPracticeView(day: day, later: false, meaningWord: word) }
        }
        .sheet(isPresented: $showBaseline) { UnfamiliarWordPicker(day: day, words: words) }
        .sheet(item: $earlierRound) { MemoryCardsSheet(words: $0.words, lexicon: lexicon) }
        .sheet(isPresented: $showingCards) { MemoryCardsSheet(words: studiedFamilyWords, lexicon: lexicon, family: family) }
        .sheet(isPresented: $showingFamilyRecap) {
            NavigationStack {
                ScrollView {
                    StudiedWordsList(words: studiedFamilyWords, prefix: "course.familyRecap").padding()
                }
                .navigationTitle("\(family.root) · \(studiedFamilyWords.count) 个词")
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom) {
                    NavigationLink {
                        MemoryCardsView(words: studiedFamilyWords, lexicon: lexicon, family: family,
                                        finishTitle: returnFromPracticeTitle, onFinish: { showingFamilyRecap = false })
                    } label: {
                        Label("练 \(family.root) 词族听音卡", systemImage: "speaker.wave.2")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent).padding(.horizontal)
                    .accessibilityIdentifier("course.familyRecap.cards")
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) {
                    Button(returnFromPracticeTitle) { showingFamilyRecap = false }.accessibilityIdentifier("course.familyRecap.close")
                } }
            }
        }
        .alert("学习位置暂时没有保存", isPresented: $failed) {
            Button("重试") { if let retry { save(retry) } }
            Button("知道了", role: .cancel) {}
        }
    }

    private var familyLink: some View {
        NavigationLink { FamilyStudyView(family: family, lexicon: lexicon) } label: {
            Label("学完整个 \(family.root) 词族 · \(family.words.count) 个用法", systemImage: "point.3.connected.trianglepath.dotted")
                .frame(minHeight: 44)
        }.accessibilityIdentifier("course.family.all")
    }

    private func tryNewSentenceTitle(for word: Word) -> String {
        word.id == "drink.drinkable" ? "换一句试试" : "在句子里试试"
    }

    private func tryNewSentence() {
        stopAudio()
        checkingWordMeaning = true
    }

    private func recallEarlier() {
        stopAudio()
        earlierRound = ReviewRound(words: earlierWords)
    }

    private func tryNewSentenceButton(for word: Word) -> some View {
        Button(action: tryNewSentence) {
            Text("合上词卡，" + tryNewSentenceTitle(for: word))
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(MapStyle.pine)
            .accessibilityIdentifier("course.tryNewSentence")
    }

    /// Something a learner may do from a word card besides going on to the next word.
    private struct SidePath: Identifiable {
        enum Target {
            case action(() -> Void)
            case speaking
        }

        let id: String
        let title: String
        let spoken: String
        var icon: String? = nil
        let target: Target
    }

    /// The day's first everyday word, from day 11 on, leads to saying today's words aloud.
    private func offersTalk(after word: Word) -> Bool {
        guard day.dailyStart == true, day.id > DailyCourse.rootFirstDays.upperBound,
              let focus = day.starterExamples?.first else { return false }
        return focus.ids.first(where: { day.studyBasicIDs.contains($0) }) == word.id
    }

    private func sidePaths(for word: Word) -> [SidePath] {
        let sentence = tryNewSentenceTitle(for: word)
        let paths: [SidePath?] = [
            word.example.isEmpty ? nil : SidePath(id: "course.tryNewSentence", title: sentence,
                                                  spoken: "合上词卡，" + sentence, target: .action(tryNewSentence)),
            earlierWords.isEmpty ? nil : SidePath(id: "course.recallEarlier", title: "回想学过的词",
                                                  spoken: "回想前面学过的词", target: .action(recallEarlier)),
            offersTalk(after: word) ? SidePath(id: "course.talk", title: "开口说", spoken: "用今天的词开口",
                                               target: .speaking) : nil,
            lexicon.entry(id: word.id) == nil ? nil : SidePath(id: "course.related.\(word.id)", title: "关联词",
                                                               spoken: "沿 \(word.word) 看关联词",
                                                               target: .action { openWord(word.id) }),
            justLearnedFamily ? SidePath(id: "course.practiceFamily", title: "练听音", spoken: "先不看词表，练听音",
                                         icon: "ear", target: .action { advance(practiceFamily: true) }) : nil,
        ]
        return paths.compactMap { $0 }
    }

    /// The side paths on one line above the main button, so the card itself needs no scrolling.
    /// When the titles do not fit on one line they take two, at full size.
    private func sidePathRow(_ paths: [SidePath]) -> some View {
        let firstLine = (paths.count + 1) / 2
        return ViewThatFits(in: .horizontal) {
            sidePathLine(paths)
            VStack(spacing: 0) {
                sidePathLine(Array(paths.prefix(firstLine)))
                sidePathLine(Array(paths.dropFirst(firstLine)))
            }
        }
        .buttonStyle(.plain).foregroundStyle(MapStyle.pine)
        .padding(.horizontal, 20)
    }

    private func sidePathLine(_ paths: [SidePath]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(paths.enumerated()), id: \.element.id) { index, path in
                if index > 0 { Spacer(minLength: 12) }
                Group {
                    switch path.target {
                    case .action(let action): Button(action: action) { sidePathTitle(path) }
                    case .speaking: NavigationLink { DailySpeakingView(day: day) } label: { sidePathTitle(path) }
                    }
                }
                // Voice Control hears the short title on screen as well as the fuller spoken label.
                .accessibilityLabel(path.spoken).accessibilityInputLabels([path.title, path.spoken])
                .accessibilityIdentifier(path.id)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func sidePathTitle(_ path: SidePath) -> some View {
        HStack(spacing: 4) {
            if let icon = path.icon { Image(systemName: icon).accessibilityHidden(true) }
            Text(path.title).lineLimit(1).fixedSize()
        }
        .font(.subheadline.weight(.semibold))
        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    private var talkLink: some View {
        NavigationLink { DailySpeakingView(day: day) } label: {
            Label("用今天的词开口", systemImage: "bubble.left.and.bubble.right").frame(minHeight: 44)
        }.accessibilityIdentifier("course.talk")
    }

    /// The rows of two-column words that a lesson's two lists can show on one screen of the largest phones.
    private static let twoColumnOverviewRows = 11

    private func overviewGrid(_ entries: [Word], dense: Bool = false) -> some View {
        WordOverviewGrid(words: entries, prefix: "course.branch.", learned: learned, concealNewDerivatives: true,
                         dense: dense) { word in
            if let index = day.lessonIDs.firstIndex(of: word.id) { go(index + 1) }
        }
    }

    private var opening: some View {
        VStack(alignment: .leading, spacing: words.count > 18 ? 6 : 10) {
            Text(day.title).font(.headline).foregroundStyle(MapStyle.pine)
            if learned.isEmpty && !finished {
                Button("标记我原本不熟的词") {
                    stopAudio()
                    showBaseline = true
                }.accessibilityIdentifier("course.baseline")
            }
            HStack(spacing: 8) {
                Text(family.root).font(.system(.title, design: .serif, weight: .bold))
                    .accessibilityIdentifier("course.root")
                Text("\(family.rootKind) · \(family.meaning)").font(.headline)
                Spacer(minLength: 0)
                RootPronunciationRow(family: family, prefix: "course", soundID: sound + ".root", ink: MapStyle.onAccent)
            }
            .foregroundStyle(MapStyle.onAccent).padding(.horizontal, 12)
            .background(MapStyle.accent, in: RoundedRectangle(cornerRadius: 13))
            let familyIDs = Set(family.words.map(\.id))
            let related = words.filter { familyIDs.contains($0.id) }
            let other = words.filter { !familyIDs.contains($0.id) }
            if other.isEmpty {
                Text(day.firstBoundRoot ? WordFamily.firstIntroduction : family.rootIntro).font(.subheadline)
                overviewGrid(words)
            } else {
                // Past what two columns can show on one screen, both lists use three.
                let dense = (related.count + 1) / 2 + (other.count + 1) / 2 > Self.twoColumnOverviewRows
                if day.firstBoundRoot { Text(WordFamily.firstIntroduction).font(.subheadline) }
                if !related.isEmpty {
                    Text("\(family.root) 词族").font(.headline)
                        .accessibilityIdentifier("course.overview.family")
                    overviewGrid(related, dense: dense)
                }
                Text("本课还会用到").font(.headline)
                    .accessibilityIdentifier("course.overview.other")
                overviewGrid(other, dense: dense)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(day.guide).accessibilityIdentifier("course.guide")
                Button {
                    if speaker.activeID == sound { stopAudio() } else { playGuide() }
                } label: {
                    Label(speaker.activeID == sound ? "停止讲解" : "听老师讲记法", systemImage: "play.circle.fill")
                        .font(.headline).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("course.demo")
                    .accessibilityValue(speaker.activeID == sound ? "带读中" : "可播放")
                if audioFailed { Text("声音暂时无法播放，请再点一次。").font(.footnote) }
            }
            .foregroundStyle(MapStyle.onAccent).frame(maxWidth: .infinity, alignment: .leading)
            .padding(15).background(MapStyle.accent, in: RoundedRectangle(cornerRadius: 17))
            familyLink
            if let first = (day.starterExamples?.first?.ids.first ?? day.studyBasicIDs.first).flatMap({ lexicon.word(id: $0) }) {
                Text("今天用得上的一句").font(.headline).foregroundStyle(MapStyle.pine)
                sentence(for: first, overview: true)
            }
        }
    }

    // The first port lesson shows its dialogue, unless the lesson has a beginner sentence for the word.
    private func showsPortDialogue(for word: Word) -> Bool {
        day.unitID == 1 && word.id == "sense.portable.easy-carry"
            && !(day.pacedEdition == true && day.starterExample(for: word.id) != nil)
    }

    // Keep the course translation and its interactive phrases when only the translation differs.
    private func repeatsCourseSentence(for word: Word) -> Bool {
        guard let example = day.starterExample(for: word.id) else { return false }
        // From build 53 a lesson sentence also shows its glossed phrases, so it replaces the plain one.
        return example.text == word.example && (example.translation != word.translation || day.pacedEdition == true)
    }

    /// An authored example is shared only by senses explicitly taught with that same sentence.
    private func hasDistinctCourseExample(for word: Word) -> Bool {
        if showsPortDialogue(for: word) {
            return day.dialogue.contains { $0.text != word.example || $0.translation != word.translation }
        }
        if let example = day.starterExample(for: word.id) {
            return example.text != word.example || example.translation != word.translation || day.pacedEdition == true
        }
        if word.id == day.bridge.familyID {
            return day.bridge.text != word.example || day.bridge.translation != word.translation
        }
        return false
    }

    /// An authored example is shared only by senses explicitly taught with that same sentence.
    @ViewBuilder private func sentence(for word: Word, overview: Bool = false) -> some View {
        let everyday = day.studyBasicIDs.compactMap { lexicon.word(id: $0) }
        if showsPortDialogue(for: word) {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(day.dialogue.indices.filter {
                    day.dialogue[$0].text != word.example || day.dialogue[$0].translation != word.translation
                }, id: \.self) { index in
                    let line = day.dialogue[index]
                    SentenceInStudy(text: line.text, translation: line.translation,
                        neighbors: index == 0 ? [] : everyday.filter { $0.id == "basic.bag" },
                        current: word.id, soundID: sound + (index == 0 ? ".question" : ".reply"), open: openContextWord,
                        framed: overview)
                }
            }
        } else if let example = day.starterExample(for: word.id) {
            SentenceInStudy(text: example.text, translation: example.translation,
                            neighbors: example.ids.compactMap { lexicon.word(id: $0) },
                            current: overview ? nil : word.id, soundID: sound + ".use",
                            open: openContextWord, pieces: example.pieces, framed: overview)
        } else if word.id == day.bridge.familyID, let neighbor = lexicon.word(id: day.bridge.basicID) {
            SentenceInStudy(text: day.bridge.text, translation: day.bridge.translation, neighbors: [neighbor],
                            current: word.id, soundID: sound + ".use", open: openContextWord, framed: overview)
        } else {
            SentenceInStudy(text: word.example, translation: word.translation,
                            neighbors: everyday.filter { $0.example == word.example && $0.translation == word.translation },
                            current: overview ? nil : word.id, soundID: sound + ".use", open: openContextWord,
                            framed: overview)
        }
    }

    private func openContextWord(_ id: String) {
        guard let index = day.lessonIDs.firstIndex(of: id) else { return }
        go(index + 1)
    }

    private var recap: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(finished ? "第 \(day.id) 天学完了" : "第 \(day.id) 天小结")
                .font(.largeTitle.bold()).foregroundStyle(MapStyle.pine).accessibilityIdentifier("course.done")
            Text("本课学过的 \(studiedWords.count) 个用法").font(.headline)
            StudiedWordsList(words: studiedWords, prefix: "course.recap")
            if finished && !studiedFamilyWords.isEmpty {
                Button("复习 \(family.root) 词族听音卡") {
                    stopAudio()
                    showingCards = true
                }.frame(minHeight: 44).accessibilityIdentifier("course.recapCards")
            }
            talkLink
            NavigationLink { TransferPracticeView(day: day, later: false) } label: {
                Label("换个条件试一句", systemImage: "bubble.left.and.text.bubble.right").frame(minHeight: 44)
            }.accessibilityIdentifier("course.transfer")
            if let nextFamily { Text("下次从 \(nextFamily.root)（\(nextFamily.meaning)）开始。").accessibilityIdentifier("course.tomorrow") }
            Button("今天先到这里", action: returnToCourse).buttonStyle(.bordered).accessibilityIdentifier("course.rest")
            familyLink
        }
    }

    private var earlierWords: [Word] {
        guard teachingPosition >= 3, let group = day.studyGroup(at: teachingPosition),
              teachingPosition == group.upperBound else { return [] }
        // Exclude the current and immediately preceding word.
        return day.teachingOrder.prefix(teachingPosition - 2).reversed()
            .filter { learned.contains($0) }.prefix(2).compactMap { lexicon.word(id: $0) }
    }

    private var canPauseAfterWord: Bool {
        guard let group = day.studyGroup(at: teachingPosition), teachingPosition == group.upperBound,
              !finished, !justLearnedFamily, nextPosition < day.lastStep else { return false }
        return group.dropLast().allSatisfy { learned.contains(day.teachingOrder[$0 - 1]) }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if position > 0 {
                Button { go(day.previousPosition(from: position)) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 46) }
                    .accessibilityLabel("上一步").accessibilityIdentifier("course.previous")
            }
            if !awaitingMeaning, canPauseAfterWord, let word {
                Button("先学到这里") {
                    stopAudio()
                    save(PendingSave(target: nextPosition, add: word.id, complete: false, returnHome: true))
                }
                .font(.subheadline).frame(minHeight: 44)
                .accessibilityIdentifier("course.pause")
                .accessibilityHint("保存进度，回到首页")
            }
            if finished, position == day.lastStep, missingFamilyIDs.isEmpty, planOwed {
                Button("做句型和听力") {
                    stopAudio()
                    returnToCourse()
                }
                .font(.subheadline).frame(minHeight: 44)
                .accessibilityIdentifier("course.todayTasks")
                .accessibilityHint("回到首页，接着做今天的句型和听对话")
            }
            Button {
                if awaitingMeaning, let word {
                    stopAudio()
                    revealedWordID = word.id
                    if autoGuide {
                        audioFailed = !speaker.toggleGuide(id: sound + ".meaning", lines: [.mandarin("意思是" + word.primaryMeaning + "。"), .english(word.example)])
                    }
                } else if position == day.lastStep && !missingFamilyIDs.isEmpty {
                    openRemainingFamily()
                } else { advance() }
            } label: {
                Text(awaitingMeaning ? "看词义" : controlsTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 47)
                    .background(MapStyle.accent, in: RoundedRectangle(cornerRadius: 13)).foregroundStyle(MapStyle.onAccent)
            }.accessibilityIdentifier(awaitingMeaning ? "course.revealMeaning" : controlsID)
        }.buttonStyle(.plain).foregroundStyle(MapStyle.pine).padding(.horizontal, 20).padding(.vertical, 8).background(MapStyle.page)
    }

    /// The word on screen is the last new one for today; the rest of the lesson waits on the home screen.
    private var pausesForReviews: Bool {
        guard let newWordLimit, let word, !finished, !learned.contains(word.id), newWordIDs.contains(word.id),
              nextPosition != day.lastStep else { return false }
        // Only the word that reaches the limit pauses the lesson; one opened again from the lesson list goes on.
        return ReviewLoad.newWords(in: newWordsToday) + 1 == newWordLimit
    }

    private var controlsTitle: String {
        if pausesForReviews { return "今天的新词先学到这里" }
        guard position == day.lastStep else { return nextTitle }
        if !missingFamilyIDs.isEmpty { return supplementTitle }
        return nextTitle
    }

    private var controlsID: String {
        guard position == day.lastStep else { return "course.next" }
        if !missingFamilyIDs.isEmpty { return "course.supplementFamily" }
        return finished ? "course.followingDay" : "course.next"
    }

    private func openRemainingFamily() {
        if let first = missingFamilyIDs.first, let offset = day.lessonIDs.firstIndex(of: first) {
            go(offset + 1)
        }
    }

    private var nextMissing: Int? {
        var covered = learned
        if let word { covered.insert(word.id) }
        return day.lessonIDs.firstIndex { !covered.contains($0) }.map { $0 + 1 }
    }

    private var nextPosition: Int {
        if position == 0 {
            return day.teachingOrder.first.flatMap { day.lessonIDs.firstIndex(of: $0) }.map { $0 + 1 } ?? 1
        }
        if finished {
            if let word, missingFamilyIDs.contains(word.id) {
                guard let next = missingFamilyIDs.first(where: { $0 != word.id }),
                      let offset = day.lessonIDs.firstIndex(of: next) else { return day.lastStep }
                return offset + 1
            }
            let next = teachingPosition
            guard next < day.teachingOrder.count, let index = day.lessonIDs.firstIndex(of: day.teachingOrder[next]) else { return day.lastStep }
            return index + 1
        }
        if day.dailyStart == true && day.id > DailyCourse.rootFirstDays.upperBound {
            let covered = learned.union(word.map { [$0.id] } ?? [])
            return day.teachingOrder.first { !covered.contains($0) }
                .flatMap { day.lessonIDs.firstIndex(of: $0) }.map { $0 + 1 } ?? day.lastStep
        }
        let after = day.lessonIDs.dropFirst(position).firstIndex { !learned.contains($0) }
        return after.map { $0 + 1 } ?? nextMissing ?? day.lastStep
    }

    private var justLearnedFamily: Bool {
        guard let word, day.taughtFamilyIDs.contains(word.id), !learned.contains(word.id) else { return false }
        return Set(day.taughtFamilyIDs).isSubset(of: learned.union([word.id]))
    }

    private func courseWordHeader(_ word: Word) -> some View {
        HStack(spacing: 8) {
            Text(family.courseGroupLabel(for: word))
                .font(.subheadline.weight(.semibold)).foregroundStyle(MapStyle.pine)
                .accessibilityIdentifier("course.wordGroupName")
            Text("·").foregroundStyle(MapStyle.secondary).accessibilityHidden(true)
            Text("第 \(teachingPosition) / \(words.count) 个词")
                .font(.subheadline).foregroundStyle(MapStyle.secondary)
                .accessibilityIdentifier("course.group")
        }
    }

    private var nextTitle: String {
        if position == day.lastStep && finished {
            guard let nextFamily else { return "回到课程路线" }
            return "开始第 \(day.id + 1) 天 · \(nextFamily.root)（\(nextFamily.meaning)）"
        }
        let next = nextPosition
        if next == day.lastStep { return "学完第 \(day.id) 天" }
        let upcoming = words[next - 1]
        let action = learned.contains(upcoming.id) ? "重温" : "学"
        return "\(action) \(upcoming.lessonLabel(credited: learned.union(word.map { [$0.id] } ?? [])))"
    }

    private func advance(practiceFamily: Bool = false) {
        if position == day.lastStep && finished { nextDay(); return }
        let next = nextPosition
        stopAudio()
        if pausesForReviews {
            save(PendingSave(target: next, add: word?.id, complete: false, returnHome: true))
            return
        }
        save(PendingSave(target: next, add: word?.id, complete: next == day.lastStep, reviewFamily: practiceFamily && justLearnedFamily))
    }

    private func playGuide() {
        let lines: [GuideSpeech]
        if position == 0 { lines = family.openingSpeech(firstDay: day.firstBoundRoot, mnemonic: day.guide) }
        else if let word { lines = awaitingMeaning ? word.clueNarration : word.studyNarration }
        else { return }
        if speaker.activeID != sound { audioFailed = !speaker.toggleGuide(id: sound, lines: lines) }
    }

    private func stopAudio() {
        if let id = speaker.activeID, (id.hasPrefix("course.\(day.id).") || id.hasPrefix("course.recap.")) { speaker.stop(id: id) }
    }
    private func go(_ next: Int) { stopAudio(); save(PendingSave(target: next, add: nil, complete: false)) }

    private func save(_ pending: PendingSave) {
        let row = record ?? CourseDayRecord(day: day.recordID)
        let alreadyFinished = row.isFinished(in: day)
        var covered = row.credited(in: day)
        let addsNewWord = pending.add.map { covered.insert($0).inserted && newWordIDs.contains($0) } ?? false
        if row.modelContext == nil { context.insert(row) }
        row.studiedIDs = day.lessonIDs.filter(covered.contains)
        row.step = day.storedStep(for: pending.target)
        row.updatedAt = .now
        if pending.complete && covered.isSuperset(of: day.lessonIDs) { row.completedAt = row.completedAt ?? .now }
        else if !alreadyFinished { row.completedAt = nil }
        do {
            if let id = pending.add, !usesInference || revealedWordID == id {
                _ = try CourseReview.seed(id, in: context)
            }
            try context.save()
            if addsNewWord { newWordsToday = ReviewLoad.addingNewWord(to: newWordsToday) }
            step = pending.target
            if pending.reviewFamily { stopAudio(); showingCards = true }
            retry = nil
            if pending.returnHome { returnToCourse() }
        }
        catch { context.rollback(); retry = pending; failed = true }
    }
}

private struct UnfamiliarWordPicker: View {
    let day: CourseDay
    let words: [Word]
    @AppStorage("wordroot.baseline.v47") private var data = Data()
    @Environment(\.dismiss) private var dismiss
    @State private var saveError = false

    private var flags: [String: Bool] {
        (try? JSONDecoder().decode([String: Bool].self, from: data)) ?? [:]
    }

    var body: some View {
        NavigationStack {
            List {
                Section("点选你原本不熟的词，隔几天会优先抽查。") {
                    ForEach(words) { word in
                        let key = "\(day.unitID).\(word.id)"
                        let selected = flags[key] == false
                        Button {
                            do {
                                var next = data.isEmpty ? [:] : try JSONDecoder().decode([String: Bool].self, from: data)
                                next[key] = selected ? nil : false
                                data = try JSONEncoder().encode(next)
                            } catch { saveError = true }
                        } label: {
                            HStack {
                                Text(word.word)
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            }
                        }.accessibilityValue(selected ? "已标记" : "未标记")
                    }
                }
            }
            .navigationTitle("我原本不熟的词").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .alert("暂时无法保存标记", isPresented: $saveError) { Button("知道了") {} }
        }
    }
}
