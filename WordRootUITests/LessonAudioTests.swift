import XCTest

/// The recordings of the lessons added after the hundred days, and the sentences the phone makes in another voice.
/// A lesson that lacks a clip stays silent and says so under the button.
/// Nothing is typed and a test run plays at volume 0, so these also run on a phone without a sound.
@MainActor
final class LessonAudioTests: XCTestCase {
    private let app = XCUIApplication()
    private let failure = "声音暂时无法播放，请再点一次。"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testB2TalkPlaysFromItsRecordings() {
        app.launch()
        open("course.talks", showing: "talks.talk.1")
        reach("talks.talk.12").tap()
        XCTAssertTrue(app.staticTexts["talks.title"].waitForExistence(timeout: 8))
        let play = app.buttons["talks.play"]
        start(play)
        XCTAssertEqual(play.label, "停止")
        play.tap()
        XCTAssertEqual(play.label, "听一遍")
    }

    func testB2PassageIsReadAloudFromItsRecordings() {
        app.launch()
        open("course.reading", showing: "reading.passage.1")
        reach("reading.passage.12").tap()
        XCTAssertTrue(app.staticTexts["reading.title"].waitForExistence(timeout: 8))
        let play = app.buttons["reading.play"]
        start(play)
        XCTAssertEqual(play.label, "停止")
        play.tap()
        XCTAssertEqual(play.label, "听全文")
    }

    func testB2GrammarLessonIsExplainedAndItsExamplesAreRead() {
        app.launch()
        open("course.grammar", showing: "grammar.lesson.1")
        reach("grammar.lesson.12").tap()
        XCTAssertTrue(app.staticTexts["pattern.title"].waitForExistence(timeout: 8))
        // The explanation is in Mandarin, the examples in English: two voices, two sets of clips.
        let explain = app.buttons["听讲解"]
        start(explain)
        XCTAssertEqual(explain.value as? String, "播放中")
        start(app.buttons["听这句话"].firstMatch)
        XCTAssertEqual(explain.value as? String, "")
    }

    func testB1WordIsTaughtFromItsRecordings() { teachFirstWord(of: 75, part: "B1") }

    func testB2WordIsTaughtFromItsRecordings() { teachFirstWord(of: 122, part: "B2") }

    /// Lesson 80 opens with "sink", which Michael does not say clearly: Heart reads the word and Michael the example.
    /// The test sees that both play to their end. Which voice it was is in the app's playback trace.
    func testLessonPlaysToItsEndInAnotherVoice() {
        app.launchArguments += ["-wordroot.lessonVoice", "am_michael"]
        teachFirstWord(of: 80, part: "B1")
        waitForEnd(of: app.buttons["stage2.demo"], idle: "value == '可播放'")
        let example = app.buttons["stage2.audio.example"]
        start(example)
        XCTAssertEqual(example.label, "停止听例句")
        waitForEnd(of: example, idle: "label == '听例句'")
        XCTAssertFalse(app.alerts["暂时无法发音"].exists)
    }

    /// Michael's sentences are not recorded: the phone makes them, one after another while the talk plays.
    func testTalkIsMadeOnThePhoneInAnotherVoice() {
        app.launchArguments += ["-wordroot.lessonVoice", "am_michael"]
        app.launch()
        open("course.talks", showing: "talks.talk.1")
        reach("talks.talk.1").tap()
        XCTAssertTrue(app.staticTexts["talks.title"].waitForExistence(timeout: 8))
        let play = app.buttons["talks.play"]
        start(play)
        XCTAssertEqual(play.label, "停止")
        waitForEnd(of: play, idle: "label == '听一遍' OR label == '再听一遍'", timeout: 240)
        XCTAssertFalse(app.staticTexts[failure].exists)
    }

    /// Stopping while the phone is still making a sentence leaves the button ready for the next try.
    func testMakingASentenceCanBeStopped() {
        app.launchArguments += ["-wordroot.lessonVoice", "am_michael"]
        app.launch()
        open("course.talks", showing: "talks.talk.1")
        reach("talks.talk.2").tap()
        let play = app.buttons["talks.play"]
        for _ in 0..<3 {
            start(play)
            XCTAssertEqual(play.label, "停止")
            play.tap()
            XCTAssertEqual(play.label, "听一遍")
        }
        start(play)
        XCTAssertEqual(play.label, "停止")
    }

    private func waitForEnd(of button: XCUIElement, idle: String, timeout: TimeInterval = 60,
                            file: StaticString = #filePath, line: UInt = #line) {
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: idle), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: timeout), .completed, file: file, line: line)
    }

    private func teachFirstWord(of lesson: Int, part: String, file: StaticString = #filePath, line: UInt = #line) {
        app.launch()
        open("course.stage2", showing: "stage2.lesson.1")
        let segment = app.segmentedControls.buttons[part].firstMatch
        XCTAssertTrue(segment.waitForExistence(timeout: 6), part, file: file, line: line)
        // A phone can drop a tap that lands while the previous choice is still sliding into place.
        let chosen = NSPredicate(format: "isSelected == true")
        for _ in 0..<3 where !segment.isSelected {
            segment.tap()
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: chosen, object: segment)], timeout: 2)
        }
        reach("stage2.lesson.\(lesson)").tap()
        XCTAssertTrue(app.staticTexts["stage2.word"].waitForExistence(timeout: 8), file: file, line: line)
        // The teacher's voice says the word, its memory cue and its example: English and Mandarin clips.
        let teach = app.buttons["stage2.demo"]
        start(teach, file: file, line: line)
        XCTAssertEqual(teach.value as? String, "带读中", file: file, line: line)
    }

    /// Taps a play button and fails when the lesson reports a missing recording.
    private func start(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button.waitForExistence(timeout: 8), file: file, line: line)
        XCTAssertTrue(app.bringUp(button), file: file, line: line)
        button.tap()
        XCTAssertFalse(app.staticTexts[failure].waitForExistence(timeout: 1), "a recording is missing", file: file, line: line)
    }

    private func open(_ card: String, showing first: String) {
        let entry = app.buttons[card]
        XCTAssertTrue(entry.waitForExistence(timeout: 15), card)
        XCTAssertTrue(app.bringUp(entry), card)
        entry.tap()
        XCTAssertTrue(element(first).waitForExistence(timeout: 8), first)
    }

    /// A row further down a list exists only once it has been scrolled to.
    private func reach(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let row = element(id)
        XCTAssertTrue(app.bringUp(row, drags: 40), id, file: file, line: line)
        return row
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
}
