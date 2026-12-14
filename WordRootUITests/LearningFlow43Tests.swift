import XCTest

@MainActor
final class LearningFlow43Tests: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        // A derived word asks the learner to work out its meaning before moving on.
        if ["course.next", "course.practiceFamily"].contains(id), app.buttons["course.revealMeaning"].exists {
            app.buttons["course.revealMeaning"].tap()
        }
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), id, file: file, line: line)
        for _ in 0..<5 where !b.isHittable { app.swipeUp() }
        XCTAssertTrue(b.isHittable, id, file: file, line: line)
        b.tap()
    }

    private func reachGroupBoundary() {
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinkable")
        tap("course.revealMeaning")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinking water")
        XCTAssertEqual(app.staticTexts["course.wordGroupName"].label, "drink 词族")
        if app.buttons["course.revealMeaning"].exists { tap("course.revealMeaning") }
        XCTAssertTrue(app.buttons["course.practiceFamily"].isHittable)
        XCTAssertTrue(app.buttons["course.next"].isHittable)
        XCTAssertFalse(app.buttons["course.familyRecap.close"].exists)
    }

    func testFamilyBoundaryOffersPracticeWithoutShowingWordList() {
        reachGroupBoundary()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "词族末尾可先练或继续"; shot.lifetime = .keepAlways; add(shot)
        tap("course.practiceFamily")
        XCTAssertTrue(app.staticTexts["cards.prompt"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["course.familyRecap.close"].exists)
        XCTAssertFalse(app.staticTexts["cards.feedback"].exists)
        tap("cards.skip") // Free recall words this as "我想不起来".
        XCTAssertTrue(app.staticTexts["cards.feedback"].waitForExistence(timeout: 5))
        tap("cards.dismiss")
        let next = app.staticTexts["course.word"].label
        XCTAssertFalse(next.isEmpty)
        XCTAssertNotEqual(next, "drinking water")
        app.terminate(); app.launch(); tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, next)
    }

    func testContinueWithoutPracticeAndReadWordListOnRequest() {
        reachGroupBoundary()
        tap("course.next")
        XCTAssertFalse(app.staticTexts["cards.prompt"].exists)
        XCTAssertFalse(app.buttons["course.familyRecap.close"].exists)
        let next = app.staticTexts["course.word"].label
        XCTAssertFalse(next.isEmpty)
        XCTAssertNotEqual(next, "drinking water")
        tap("course.familyReview")
        XCTAssertTrue(app.buttons["course.familyRecap.word.drink.drinking-water"].waitForExistence(timeout: 6))
        tap("course.familyRecap.close")
        XCTAssertEqual(app.staticTexts["course.word"].label, next)
    }
}
