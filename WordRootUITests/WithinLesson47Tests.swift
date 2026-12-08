import XCTest

@MainActor
final class WithinLesson47Tests: XCTestCase {
    let app = XCUIApplication()

    private func tap(_ id: String) {
        let element = app.buttons[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8), id)
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, id)
        element.tap()
    }

    func testRecallEarlierWordAndResumeSameLessonCard() {
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        tap("course.start")
        tap("course.revealMeaning")
        tap("course.next")
        if app.buttons["course.revealMeaning"].exists { tap("course.revealMeaning") }
        let before = app.staticTexts["course.word"].label
        tap("course.recallEarlier")
        XCTAssertTrue(app.staticTexts["cards.prompt"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["cards.feedback"].exists)
        tap("cards.dismiss")
        XCTAssertEqual(app.staticTexts["course.word"].label, before)
    }
}
