import XCTest

@MainActor final class Expanded50Tests: XCTestCase {
    let app = XCUIApplication()
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }
    func card(_ word: String) {
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = word
        app.launch()
        XCTAssertTrue(app.buttons["home.due"].waitForExistence(timeout: 8))
        app.buttons["home.due"].tap()
        XCTAssertTrue(app.textFields["cards.recallAnswer"].waitForExistence(timeout: 15))
    }
    func type(_ answer: String) {
        let f = app.textFields["cards.recallAnswer"]; f.tap(); f.typeText(answer)
        app.buttons["cards.recallSubmit"].tap()
    }
    func testEquivalentMeaningWithoutOptions() {
        card("drink.drinkable"); type("能喝的")
        XCTAssertTrue(app.staticTexts["cards.feedback"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("独立回忆正确"))
    }
    func testAnotherSenseAfterHearingBook() {
        card("book.book"); type("书")
        XCTAssertTrue(app.staticTexts["cards.feedback"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("另一个意思"))
        XCTAssertFalse(app.staticTexts["cards.feedback"].label.contains("答错"))
    }
    func testWeeklyFailureArrangesARevisit() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "aged7"
        app.launch(); app.buttons["course.delayedRecall"].tap()
        app.buttons["delayed.reveal"].tap(); app.buttons["delayed.notRecalled"].tap()
        XCTAssertTrue(app.staticTexts["delayed.revisitStatus"].waitForExistence(timeout: 5))
    }
    func testFirstSubmissionSurvivesRelaunchAndCorrection() {
        card("drink.drinkable"); type("正在喝")
        XCTAssertTrue(app.buttons["cards.recallWrong"].waitForExistence(timeout: 4))
        app.terminate(); app.launch(); app.buttons["home.due"].tap()
        let field = app.textFields["cards.recallAnswer"]
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3))
        field.typeText("可以喝的")
        app.buttons["cards.recallSubmit"].tap()
        XCTAssertTrue(app.staticTexts["cards.feedback"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("订正"))
        if app.buttons["cards.next"].exists { app.buttons["cards.next"].tap() }
        XCTAssertTrue(app.staticTexts["cards.round.revised"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["cards.round.independent"].label.contains("想起 0 个"))
    }
}
