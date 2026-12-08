import XCTest

@MainActor
final class WeeklyTransfer47Tests: XCTestCase {
    let app = XCUIApplication()

    private func tap(_ id: String) {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), id)
        for _ in 0..<5 where !b.isHittable { app.swipeUp() }
        XCTAssertTrue(b.isHittable, id)
        b.tap()
    }

    func testAgedLessonOffersReservedSentenceThenSeparateCommunicationTask() {
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "aged7"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        tap("home.weeklyTransfer")
        XCTAssertEqual(app.staticTexts["transfer.prompt"].label, "Is the milk still drinkable?")
        tap("transfer.oral")
        XCTAssertFalse(app.buttons["home.weeklyTransfer"].exists, "同词的表达题今天不再提示")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["home.weeklyTransfer"].exists)
    }

    func testOnALaterDayExpressionReturnsWithoutShowingTheTarget() {
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "weekly-expression50"
        app.launch()
        tap("home.weeklyTransfer")
        XCTAssertTrue(app.staticTexts["transfer.prompt"].label.contains("营地"))
        XCTAssertFalse(app.staticTexts["transfer.prompt"].label.contains("drinkable"))
        tap("transfer.reveal")
        tap("意思说到了，用了别的说法")
        XCTAssertFalse(app.buttons["home.weeklyTransfer"].exists)
    }
}
