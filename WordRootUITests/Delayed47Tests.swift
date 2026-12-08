import XCTest

@MainActor
final class DelayedRecallHomeUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func launch(fixture: String? = nil) {
        if let fixture { app.launchEnvironment["WORDROOT_TEST_COURSE30"] = fixture }
        app.launch()
        XCTAssertTrue(app.staticTexts["course.title"].waitForExistence(timeout: 10))
    }

    private func openDelayed(stage: String) {
        let button = app.buttons["course.delayedRecall"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        XCTAssertTrue(button.label.contains(stage), button.label)
        button.tap()
    }

    private func skipRemainingWords() {
        for _ in 0..<12 {
            let skip = app.buttons["delayed.skip"]
            if !skip.waitForExistence(timeout: 1) {
                let done = app.buttons["delayed.done"]
                if done.exists { done.tap() }
                return
            }
            skip.tap()
        }
        XCTFail("Review round did not close after skipping its words")
    }

    func testFreshHomeLoadsCourseWithoutOldProgress() {
        launch()
        XCTAssertTrue(app.buttons["course.discovery"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["course.delayedRecall"].exists)
    }

    func testBaselineMarkingFlowIsReachableFromFirstLesson() {
        launch()
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()

        let baseline = app.buttons["course.baseline"]
        XCTAssertTrue(baseline.waitForExistence(timeout: 10))
        baseline.tap()
        XCTAssertTrue(app.navigationBars["我原本不熟的词"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "drinkable")).firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["course.baseline"].waitForExistence(timeout: 5))
    }

    func testAgedSevenDayReviewHidesSpellingUntilAnswerIsRevealed() {
        launch(fixture: "aged7")
        openDelayed(stage: "7")
        XCTAssertTrue(app.staticTexts["一周后回想"].waitForExistence(timeout: 5))
        let initialScreen = app.debugDescription
        let initialShot = XCTAttachment(screenshot: app.screenshot())
        initialShot.name = "一周复测未揭晓"
        initialShot.lifetime = .keepAlways
        add(initialShot)
        let delayedAudio = app.buttons["delayed.audio"]
        XCTAssertTrue(delayedAudio.exists)
        let delayedContainer = app.scrollViews.firstMatch
        XCTAssertTrue(delayedContainer.exists)
        XCTAssertFalse(delayedContainer.debugDescription.contains("drinkable"), initialScreen)
        XCTAssertFalse(app.staticTexts["delayed.word"].exists)
        let answer = app.descendants(matching: .any).matching(identifier: "delayed.answer").firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        answer.tap()
        answer.typeText("可饮用的")
        app.buttons["delayed.reveal"].tap()
        XCTAssertTrue(app.staticTexts["delayed.word"].waitForExistence(timeout: 5))
        XCTAssertTrue(delayedContainer.debugDescription.contains("drinkable"))
        app.buttons["delayed.independent"].tap()
        skipRemainingWords()
        XCTAssertFalse(app.buttons["course.delayedRecall"].exists)
    }

    func testAgedThirtyDaysWithoutWeeklyAttemptOpensMonthReviewDirectly() {
        launch(fixture: "aged30")
        openDelayed(stage: "30")
        XCTAssertTrue(app.staticTexts["一个月后回想"].waitForExistence(timeout: 5))
        skipRemainingWords()
        XCTAssertFalse(app.buttons["course.delayedRecall"].exists)
    }

    func testLateIncompleteWeeklyRoundDoesNotImmediatelyBecomeMonthReview() {
        launch(fixture: "missed7")
        openDelayed(stage: "7")
        XCTAssertTrue(app.staticTexts["一周后回想"].waitForExistence(timeout: 5))
        skipRemainingWords()
        XCTAssertFalse(app.buttons["course.delayedRecall"].exists)
    }

    func testNextDayPromptsForAnUnaidedUsefulExpression() {
        launch(fixture: "nextday-expression")
        let nextDay = app.buttons["home.expression"]
        XCTAssertTrue(nextDay.waitForExistence(timeout: 8))
        nextDay.tap()

        let prompt = app.staticTexts["expression.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Is this water drinkable?"].exists)
        let answer = app.textFields.firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        answer.tap()
        answer.typeText("Can I drink this?")
        app.buttons["expression.compare"].tap()
        XCTAssertTrue(app.staticTexts["Is this water drinkable?"].waitForExistence(timeout: 5))
        app.buttons["用别的说法表达出来了"].tap()
        XCTAssertFalse(app.buttons["home.expression"].exists)
    }

    func testWashableMigrationChecksKnownBaseAndUnseenDerivativeBeforeTeaching() {
        launch(fixture: "washable7")
        openDelayed(stage: "7")
        XCTAssertTrue(app.staticTexts["一周后回想"].waitForExistence(timeout: 5))

        for _ in 0..<12 {
            let skip = app.buttons["delayed.skip"]
            if !skip.waitForExistence(timeout: 1) { break }
            skip.tap()
        }

        XCTAssertTrue(app.staticTexts["你本来就认识 wash 吗？"].waitForExistence(timeout: 5))
        app.buttons["认识"].tap()
        XCTAssertTrue(app.staticTexts["你以前见过 washable 这个词吗？"].waitForExistence(timeout: 5))
        app.buttons["没见过"].tap()
        XCTAssertTrue(app.staticTexts["This bag is washable."].waitForExistence(timeout: 5))
        let answer = app.textFields.firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        answer.tap()
        answer.typeText("可清洗的")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "washable = 可洗的")).firstMatch.exists)
        app.buttons.matching(NSPredicate(format: "label == %@", "看解释")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "washable = 可洗的")).firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        openDelayed(stage: "7")
        XCTAssertTrue(app.staticTexts["你的解释：可清洗的"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.textFields["delayed.migration.answer"].exists)
        app.buttons["能根据构词解释"].tap()
        XCTAssertFalse(app.buttons["course.delayedRecall"].exists)
    }
}
