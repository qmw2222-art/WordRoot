import SwiftUI

/// The grammar lessons, level by level.
struct GrammarListView: View {
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    let course: GrammarCourse

    var body: some View {
        let logs = StudyJournal.decode(journalData).days
        let done = Set(course.lessons.filter { logs[$0.day]?.patternDoneAt != nil }.map(\.day))
        List {
            ForEach(course.levels) { level in
                Section {
                    ForEach(level.lessons) { lesson in
                        let number = GrammarCourse.number(of: lesson)
                        NavigationLink(value: CourseView.Route.grammarLesson(number)) {
                            VStack(alignment: .leading, spacing: 5) {
                                Label("第 \(number) 课 · \(lesson.meaning)",
                                      systemImage: done.contains(lesson.day) ? "checkmark.circle.fill" : "circle")
                                    .font(.headline).foregroundStyle(MapStyle.pine)
                                Text(lesson.pattern).font(.subheadline).foregroundStyle(MapStyle.secondary)
                            }
                            .padding(.vertical, 7)
                        }
                        .listRowBackground(MapStyle.surface)
                        .accessibilityValue(done.contains(lesson.day) ? "已完成" : "")
                        .accessibilityIdentifier("grammar.lesson.\(number)")
                    }
                } header: {
                    Text("\(level.title) · 已完成 \(level.lessons.filter { done.contains($0.day) }.count) / \(level.lessons.count) 课")
                        .accessibilityIdentifier("grammar.completedCount.\(level.title)")
                } footer: {
                    if level.id == course.levels.last?.id { Text("每课先听 8 句例句，再把 10 句中文说成英文。") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(MapStyle.page)
        .navigationTitle("语法")
        .navigationBarTitleDisplayMode(.inline)
    }
}
