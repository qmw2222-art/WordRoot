import XCTest

/// The reading passages: read, answer three questions, then talk about the topic.
@MainActor
final class ReadingCourseTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testLaterPassageOpensWithoutUnlocking() {
        app.launch()
        openReading()
        XCTAssertEqual(element("reading.completedCount.B1").label, "B1 · 已完成 0 / 10 篇")
        XCTAssertEqual(element("reading.passage.1").value as? String, "")
        XCTAssertEqual(element("reading.passage.2").value as? String, "")
        snapshot("list")
        element("reading.passage.2").tap()
        XCTAssertTrue(app.staticTexts["reading.title"].waitForExistence(timeout: 12))
    }

    func testFirstPassageIsReadAnsweredAndTalkedAbout() {
        app.launch()
        openReading()
        element("reading.passage.1").tap()
        XCTAssertTrue(app.staticTexts["reading.title"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["reading.paragraph.0"].exists)
        XCTAssertFalse(app.staticTexts["reading.translation.0"].exists)
        tap("reading.chinese")
        XCTAssertTrue(app.staticTexts["reading.translation.0"].waitForExistence(timeout: 4))
        snapshot("passage")

        // The topic waits until the questions are answered.
        XCTAssertFalse(app.staticTexts["reading.topic"].exists)
        for question in 0..<3 { tap("reading.q\(question).option0") }
        tap("reading.check")
        // The three right answers sit at three different positions, so the first option is right once.
        let score = app.staticTexts["reading.score"]
        XCTAssertTrue(score.waitForExistence(timeout: 4))
        XCTAssertEqual(score.label, "答对 1 / 3 题")

        let topic = app.staticTexts["reading.topic"]
        XCTAssertTrue(topic.waitForExistence(timeout: 4))
        tap("reading.reveal")
        XCTAssertTrue(app.staticTexts["reading.sample"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["reading.attempt"].exists)

        // Looking at the sample is not speaking. Saying something is, typed here.
        let field = app.textFields["speak.typed"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        for _ in 0..<6 where !field.isHittable { app.swipeUp() }
        field.tap()
        field.typeText("Last year I moved to a new city.\n")
        let attempt = app.staticTexts["reading.attempt"]
        XCTAssertTrue(attempt.waitForExistence(timeout: 4))
        XCTAssertTrue(attempt.label.hasPrefix("你说了 8 个词"), attempt.label)
        snapshot("topic")
        tap("reading.done")

        XCTAssertTrue(element("reading.passage.1").waitForExistence(timeout: 6))
        XCTAssertEqual(element("reading.passage.1").value as? String, "已完成")
        XCTAssertEqual(element("reading.completedCount.B1").label, "B1 · 已完成 1 / 10 篇")
    }

    /// Nothing is typed here, so this also runs on a phone.
    func testReadPassageOpensWithItsTopicTheSecondTime() {
        app.launch()
        openReading()
        element("reading.passage.2").tap()
        XCTAssertTrue(app.staticTexts["reading.title"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["reading.topic"].exists)
        for question in 0..<3 { tap("reading.q\(question).option0") }
        tap("reading.check")
        XCTAssertTrue(app.staticTexts["reading.score"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("reading.passage.2").waitForExistence(timeout: 6))
        XCTAssertEqual(element("reading.passage.2").value as? String, "已读，还没说")

        // The questions were answered once: the topic does not wait for them again.
        element("reading.passage.2").tap()
        let earlier = app.staticTexts["reading.earlier"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 8))
        XCTAssertTrue(earlier.label.hasPrefix("这一篇读过了，上次答对 "), earlier.label)
        XCTAssertTrue(app.staticTexts["reading.topic"].exists)
        XCTAssertTrue(app.buttons["reading.check"].exists)
        snapshot("second-visit")
    }

    private func openReading() {
        let entry = app.buttons["course.reading"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        for _ in 0..<8 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(element("reading.passage.1").waitForExistence(timeout: 8))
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
