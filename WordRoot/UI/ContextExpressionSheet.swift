import SwiftData
import SwiftUI

struct ContextExpressionSheet: View {
    let word: Word
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var result: LearningAttemptRecord?
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("你想用英语表达这句话，会怎么说？").font(.headline)
                    Text(word.translation).font(.title2).accessibilityIdentifier("expression.prompt")
                    if result == nil {
                        TextField("先说出来，也可以写下来", text: $draft, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                        Button("和一种说法对照") { compare() }
                            .buttonStyle(.borderedProminent).accessibilityIdentifier("expression.compare")
                    } else {
                        if !draft.isEmpty { Text(draft) }
                        Text(word.example).font(.title3)
                        SpeechButton(id: "expression." + word.id, text: word.example,
                                     label: "听这种说法", identifier: "expression.listen")
                        Text("你的说法可以不同。回想一下，刚才说到了哪一步？")
                        Button("意思表达出来了，也用到了 " + word.word) { finish(usedTarget: true) }
                        Button("用别的说法表达出来了") { finish(usedTarget: false) }
                        Button("我还想再练一次") { dismiss() }
                    }
                }.frame(maxWidth: 620, alignment: .leading).padding()
            }
            .navigationTitle("用学过的词说一句").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .alert("没有保存这次练习", isPresented: $saveFailed) { Button("知道了") {} }
        }
    }

    private func compare() {
        let answer = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let evaluation = AnswerEvaluation(outcome: .needsReview, normalizedAnswer: answer, usedAssistance: false, isIndependentEvidence: false)
        let row = LearningAttemptRecord(reviewAttemptID: UUID(), senseID: word.id, ability: .contextCuedProduction,
                                        firstAnswer: answer, evaluation: evaluation, wasShownAnswer: true)
        context.insert(row)
        do { try context.save(); result = row } catch { context.rollback(); saveFailed = true }
    }

    private func finish(usedTarget: Bool) {
        guard let row = result else { return }
        // Both judgements are the learner's report after comparing with the model.
        row.outcomeRawValue = usedTarget ? AnswerOutcome.correct.rawValue : AnswerOutcome.needsReview.rawValue
        row.normalizedAnswer = usedTarget ? "self_reported_target_and_communication" : "self_reported_communication_only"
        do { try context.save(); dismiss() } catch { context.rollback(); saveFailed = true }
    }
}
