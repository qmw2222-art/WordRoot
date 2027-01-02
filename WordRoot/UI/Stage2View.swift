import SwiftData
import SwiftUI

/// The lessons of the second stage, one part at a time.
struct Stage2ListView: View {
    @Query private var records: [CourseDayRecord]
    /// The part the learner chose to look at. Until they choose, the list shows the part they are studying.
    @State private var chosenPart: Int?
    let course: Stage2Course
    let lexicon: Lexicon

    init(course: Stage2Course, lexicon: Lexicon) {
        self.course = course
        self.lexicon = lexicon
        let first = Stage2Course.records.lowerBound, last = Stage2Course.records.upperBound
        _records = Query(filter: #Predicate<CourseDayRecord> { $0.day >= first && $0.day <= last })
    }

    private var finished: Set<Int> {
        Set(records.filter { $0.completedAt != nil }.compactMap { course.lesson(forRecord: $0.day)?.lesson })
    }

    /// The part of the lesson studied last, or the next part once that one is finished. A new learner starts in the first.
    private func studiedPart(_ parts: [Stage2Course.Part], done: Set<Int>) -> Int {
        guard let latest = records.max(by: { $0.updatedAt < $1.updatedAt }).flatMap({ course.lesson(forRecord: $0.day)?.lesson }),
              let index = parts.firstIndex(where: { part in part.lessons.contains { $0.lesson == latest } }) else { return 0 }
        let finished = parts[index].lessons.allSatisfy { done.contains($0.lesson) }
        return finished ? min(index + 1, parts.count - 1) : index
    }

    var body: some View {
        let done = finished
        let parts = course.parts
        let shown = chosenPart.flatMap { parts.indices.contains($0) ? $0 : nil } ?? studiedPart(parts, done: done)
        let lessons = parts.indices.contains(shown) ? parts[shown].lessons : course.lessons
        let finishedHere = lessons.filter { done.contains($0.lesson) }.count
        List {
            if parts.count > 1 {
                Picker("部分", selection: Binding(get: { shown }, set: { chosenPart = $0 })) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        Text(part.shortTitle).tag(index)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("stage2.parts")
            }
            Section {
                ForEach(lessons) { lesson in
                    NavigationLink(value: CourseView.Route.stage2Lesson(lesson.lesson)) {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("第 \(lesson.lesson) 课 · \(lesson.title)",
                                  systemImage: done.contains(lesson.lesson) ? "checkmark.circle.fill" : "circle")
                                .font(.headline).foregroundStyle(MapStyle.pine)
                            Text(lesson.words(in: lexicon).prefix(4).map(\.word).joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(MapStyle.secondary)
                        }
                        .padding(.vertical, 7)
                    }
                    .listRowBackground(MapStyle.surface)
                    .accessibilityValue(done.contains(lesson.lesson) ? "已完成" : "")
                    .accessibilityIdentifier("stage2.lesson.\(lesson.lesson)")
                }
            } header: {
                Text("已完成 \(finishedHere) / \(lessons.count) 课").accessibilityIdentifier("stage2.completedCount")
            }
        }
        .scrollContentBackground(.hidden)
        .background(MapStyle.page)
        .navigationTitle("第二阶段 · 常用词")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One lesson: the word cards, a round of listening cards, the dialogue, then the record.
struct Stage2LessonView: View {
    @Environment(\.modelContext) private var context
    @Environment(SpeechPlayer.self) private var speaker
    @Query private var records: [CourseDayRecord]
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var stage: Stage?
    @State private var saveFailed = false
    let lesson: Stage2Lesson
    let words: [Word]
    let lexicon: Lexicon
    let hasNext: Bool
    let nextLesson: () -> Void
    let backToList: () -> Void

    private enum Stage: Equatable {
        case card(Int), practice, listening, done
    }

    init(lesson: Stage2Lesson, lexicon: Lexicon, hasNext: Bool,
         nextLesson: @escaping () -> Void, backToList: @escaping () -> Void) {
        self.lesson = lesson
        self.lexicon = lexicon
        self.hasNext = hasNext
        self.nextLesson = nextLesson
        self.backToList = backToList
        words = lesson.words(in: lexicon)
        let id = lesson.recordID
        _records = Query(filter: #Predicate<CourseDayRecord> { $0.day == id })
    }

    private var record: CourseDayRecord? { records.first }

    /// Where the saved record leaves off. A finished lesson opens on its summary.
    private var current: Stage {
        if let stage { return stage }
        guard let record else { return .card(0) }
        if record.completedAt != nil { return .done }
        return record.step < words.count ? .card(max(0, record.step)) : .practice
    }

    var body: some View {
        Group {
            switch current {
            case .card(let index): card(at: min(index, words.count - 1))
            case .practice:
                MemoryCardsView(words: words, lexicon: lexicon, finishTitle: "听对话", onFinish: { stage = .listening })
            case .listening:
                ListeningView(dialogue: lesson.dialogue, stage2: true, onFinish: finish)
            case .done: summary
            }
        }
        .background(MapStyle.page.ignoresSafeArea()).foregroundStyle(MapStyle.ink)
        .navigationTitle("第 \(lesson.lesson) 课 · \(lesson.title)").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar).toolbar(.hidden, for: .tabBar)
        // Studying the second stage keeps the daily streak going.
        .onAppear { journalData = StudyJournal.decode(journalData).marking(.now).encoded }
        .onDisappear(perform: stopAudio)
        .alert("这一步暂时没有保存", isPresented: $saveFailed) {
            Button("好") {}
        } message: { Text("请再点一次。") }
    }

    private func card(at index: Int) -> some View {
        let word = words[index]
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("第 \(index + 1) 个 · 共 \(words.count) 个").font(.footnote).foregroundStyle(MapStyle.secondary)
                        .accessibilityIdentifier("stage2.position")
                    StudyCard(word: word, prefix: "stage2", soundID: "stage2.\(lesson.lesson).\(index)").id(word.id)
                }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
                .frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 12) {
                if index > 0 {
                    Button { stopAudio(); stage = .card(index - 1) } label: {
                        Text("上一个").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.bordered).accessibilityIdentifier("stage2.previous")
                }
                Button { study(word, at: index) } label: {
                    Text(index + 1 < words.count ? "下一个" : "开始练习").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent).tint(MapStyle.accent).foregroundStyle(MapStyle.onAccent)
                    .accessibilityIdentifier("stage2.next")
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
    }

    private var summary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("第 \(lesson.lesson) 课学完了", systemImage: "checkmark.circle.fill")
                    .font(.title2.weight(.bold)).foregroundStyle(MapStyle.pine)
                    .accessibilityIdentifier("stage2.done")
                Text(words.map(\.word).joined(separator: " · ")).font(.body).foregroundStyle(MapStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if hasNext {
                    Button(action: nextLesson) {
                        Text("学下一课").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent).tint(MapStyle.accent).foregroundStyle(MapStyle.onAccent)
                    .accessibilityIdentifier("stage2.nextLesson")
                }
                Button(action: backToList) {
                    Text("回到课程列表").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered).accessibilityIdentifier("stage2.backToList")
                Button { stage = .card(0) } label: { Text("再学一遍").frame(minHeight: 44) }
                    .accessibilityIdentifier("stage2.again")
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func stopAudio() {
        if let id = speaker.activeID, id.hasPrefix("stage2.\(lesson.lesson).") { speaker.stop(id: id) }
    }

    private func study(_ word: Word, at index: Int) {
        stopAudio()
        let next = index + 1
        guard save(step: next, studied: word.id, finished: false) else { return }
        stage = next < words.count ? .card(next) : .practice
    }

    private func finish() {
        guard save(step: words.count, studied: nil, finished: true) else { return }
        stage = .done
    }

    /// The record keeps the furthest card reached. Going through a finished lesson again leaves it finished.
    private func save(step: Int, studied: String?, finished: Bool) -> Bool {
        let row = record ?? CourseDayRecord(day: lesson.recordID)
        if row.modelContext == nil { context.insert(row) }
        var covered = Set((row.studiedIDs ?? []).map(WordSense.canonical))
        if let studied { covered.insert(studied) }
        if finished { covered.formUnion(lesson.wordIDs) }
        row.studiedIDs = lesson.wordIDs.filter(covered.contains)
        row.step = max(row.step, step)
        row.updatedAt = .now
        if finished { row.completedAt = row.completedAt ?? .now }
        do {
            if let studied { _ = try CourseReview.seed(studied, in: context) }
            try context.save()
            return true
        } catch {
            context.rollback()
            saveFailed = true
            return false
        }
    }
}
