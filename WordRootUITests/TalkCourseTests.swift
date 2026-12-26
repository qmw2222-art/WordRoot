import XCTest

/// The listening talks: listen without the text, answer three questions, read what was said, then write a few sentences.
@MainActor
final class TalkCourseTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testTalksAreListedByLevelAndTheTextWaitsForTheAnswers() {
        app.launch()
        openTalks()
        XCTAssertEqual(element("talks.completedCount.B1").label, "B1 · 已完成 0 / 10 段")
        XCTAssertTrue(element("talks.talk.1").label.contains("关于厨房水槽的一条留言"), element("talks.talk.1").label)
        XCTAssertEqual(element("talks.talk.1").value as? String, "")
        XCTAssertEqual(element("talks.talk.2").value as? String, "")
        snapshot("list")

        element("talks.talk.2").tap()
        let title = app.staticTexts["talks.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.label, "The Late Train to London")
        XCTAssertTrue(app.buttons["talks.play"].exists)
        XCTAssertTrue(app.buttons["talks.q0.option0"].exists)
        XCTAssertFalse(app.buttons["talks.check"].isEnabled)
        // What was said and the writing task stay hidden until the questions are answered.
        XCTAssertFalse(app.staticTexts["talks.sentence.0"].exists)
        XCTAssertFalse(app.staticTexts["talks.prompt"].exists)
        snapshot("questions")
    }

    func testFirstTalkIsAnsweredReadAndWrittenAbout() {
        app.launch()
        openTalks()
        element("talks.talk.1").tap()
        XCTAssertTrue(app.staticTexts["talks.title"].waitForExistence(timeout: 8))
        for question in 0..<3 { tap("talks.q\(question).option0") }
        tap("talks.check")
        // The three right answers sit at three different positions, so the first option is right once.
        let score = app.staticTexts["talks.score"]
        XCTAssertTrue(score.waitForExistence(timeout: 4))
        XCTAssertEqual(score.label, "答对 1 / 3 题")
        XCTAssertTrue(app.staticTexts["talks.sentence.0"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["talks.prompt"].exists)
        snapshot("transcript")

        // The sample waits until the learner has written something.
        XCTAssertFalse(app.staticTexts["talks.sample"].exists)
        XCTAssertFalse(app.buttons["talks.submit"].isEnabled)
        let draft = element("talks.draft")
        XCTAssertTrue(draft.waitForExistence(timeout: 4))
        XCTAssertTrue(app.bringUp(draft))
        draft.tap()
        draft.typeText("I will be home at nine thirty tomorrow.")
        // The keyboard covers the button under the draft, and Return only starts a new line:
        // a bar above the keyboard counts the words and puts the keyboard away.
        XCTAssertEqual(app.staticTexts["talks.typing"].label, "已写 8 个词")
        tap("talks.keyboardDone")

        // Sentences that were begun are still in the box after leaving the talk and coming back.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("talks.talk.1").waitForExistence(timeout: 6))
        XCTAssertEqual(element("talks.talk.1").value as? String, "听过，还没写")
        element("talks.talk.1").tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "I will be home at nine thirty tomorrow.")
        tap("talks.submit")
        let count = app.staticTexts["talks.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 4))
        XCTAssertEqual(count.label, "你写了 8 个词")
        XCTAssertEqual(app.staticTexts["talks.written"].label, "I will be home at nine thirty tomorrow.")
        XCTAssertTrue(app.staticTexts["talks.sample"].exists)
        snapshot("writing")
        tap("talks.done")

        XCTAssertTrue(element("talks.talk.1").waitForExistence(timeout: 6))
        XCTAssertEqual(element("talks.talk.1").value as? String, "已完成")
        XCTAssertEqual(element("talks.completedCount.B1").label, "B1 · 已完成 1 / 10 段")

        // What was written is shown again beside the sample, and can be written once more.
        element("talks.talk.1").tap()
        let kept = app.staticTexts["talks.written"]
        XCTAssertTrue(kept.waitForExistence(timeout: 8))
        XCTAssertEqual(kept.label, "I will be home at nine thirty tomorrow.")
        XCTAssertTrue(app.staticTexts["talks.sample"].exists)
        XCTAssertTrue(app.buttons["talks.rewrite"].exists)
    }

    /// Nothing is typed here, so this also runs on a phone.
    func testHeardTalkOpensWithItsTextAndWritingTheSecondTime() {
        app.launch()
        openTalks()
        element("talks.talk.2").tap()
        XCTAssertTrue(app.staticTexts["talks.title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["talks.play"].label, "听一遍")
        for question in 0..<3 { tap("talks.q\(question).option0") }
        tap("talks.check")
        XCTAssertTrue(app.staticTexts["talks.score"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("talks.talk.2").waitForExistence(timeout: 6))
        XCTAssertEqual(element("talks.talk.2").value as? String, "听过，还没写")

        // The questions were answered once: what was said and the writing do not wait for them again.
        element("talks.talk.2").tap()
        let earlier = app.staticTexts["talks.earlier"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 8))
        XCTAssertTrue(earlier.label.hasPrefix("这一段听过了，上次答对 "), earlier.label)
        XCTAssertEqual(app.buttons["talks.play"].label, "再听一遍")
        XCTAssertTrue(app.staticTexts["talks.sentence.0"].exists)
        XCTAssertTrue(app.staticTexts["talks.prompt"].exists)
        XCTAssertTrue(app.buttons["talks.check"].exists)
        snapshot("second-visit")
    }

    private func openTalks() {
        let entry = app.buttons["course.talks"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        XCTAssertTrue(app.bringUp(entry))
        entry.tap()
        XCTAssertTrue(element("talks.talk.1").waitForExistence(timeout: 8))
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        XCTAssertTrue(app.bringUp(button), id, file: file, line: line)
        button.tap()
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
