import XCTest

@MainActor
final class Recall47Tests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "expired-retry"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func openDueListeningCard() {
        app.launch()
        let due = app.buttons["home.due"]
        XCTAssertTrue(due.waitForExistence(timeout: 8))
        due.tap()
        XCTAssertTrue(app.buttons["cards.listen"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.textFields["cards.recallAnswer"].waitForExistence(timeout: 12))
    }

    func testDueListeningBeginsWithFreeRecallAndOffersChoiceHint() {
        openDueListeningCard()
        XCTAssertTrue(app.buttons["cards.recallSubmit"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.exists)

        app.buttons["cards.showChoices"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["cards.recallAnswer"].exists)
    }

    func testHintStateAndMeaningOrSpellingEntrySurviveRelaunch() {
        openDueListeningCard()
        app.buttons["cards.structureHint"].tap()
        XCTAssertTrue(app.staticTexts["cards.spellingHint"].waitForExistence(timeout: 3))
        app.buttons["cards.showChoices"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        let due = app.buttons["home.due"]
        XCTAssertTrue(due.waitForExistence(timeout: 8))
        due.tap()
        let prompt = app.staticTexts["cards.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["cards.spellingHint"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.waitForExistence(timeout: 12))

        let spellingMode = app.buttons["cards.mode.spelling"]
        XCTAssertTrue(spellingMode.exists)
        spellingMode.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.exists)
        XCTAssertFalse(app.textFields["cards.recallAnswer"].exists)
    }

    func testEditingAnUnmatchedRecallCanBeCheckedAgain() {
        openDueListeningCard()
        let field = app.textFields["cards.recallAnswer"]
        field.tap()
        field.typeText("x")
        app.buttons["cards.recallSubmit"].tap()
        XCTAssertTrue(app.buttons["cards.recallWrong"].waitForExistence(timeout: 4))
        field.tap()
        field.typeText("y")
        XCTAssertTrue(app.buttons["cards.recallSubmit"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["cards.recallWrong"].exists)
    }

    func testUncertainFirstAnswerRemainsUncertainInRoundSummaryAfterRelaunch() {
        app.launchEnvironment.removeValue(forKey: "WORDROOT_TEST_COURSE30")
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = "basic.new"
        openDueListeningCard()
        app.buttons["cards.uncertain"].tap()
        XCTAssertTrue(app.staticTexts["cards.feedback"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.buttons["home.due"].tap()
        XCTAssertTrue(app.buttons["cards.next"].waitForExistence(timeout: 6))
        app.buttons["cards.next"].tap()
        XCTAssertTrue(app.staticTexts["cards.round.unsure"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["cards.round.unsure"].label, "不确定 1 个，已安排再练。")
        XCTAssertEqual(app.staticTexts["cards.round.independent"].label, "共练了 1 个用法，首次独立想起 0 个。")
    }

    func testUncertainSelfReportShowsAnswerWithoutGradingWrong() {
        openDueListeningCard()
        app.buttons["cards.uncertain"].tap()
        XCTAssertTrue(app.staticTexts["cards.feedback"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("你这次选择了不确定"))
        XCTAssertTrue(app.buttons["cards.next"].exists)
        XCTAssertTrue(app.staticTexts["cards.nextDate"].label.contains("下次复习"))
        XCTAssertFalse(app.staticTexts["cards.feedback"].label.contains("答错"))
    }
}
