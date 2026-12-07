import XCTest

final class FirstLessonPictureTests: XCTestCase {
    func testFirstLessonDrinkExampleShowsSceneImageWithoutLeakingIntoRecall() {
        let app = openFirstCard()
        let example = app.staticTexts["course.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 8))
        XCTAssertEqual(example.label, "I drink water.")

        let scene = app.images["course.exampleScene"]
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        XCTAssertTrue(scene.isHittable)
        XCTAssertTrue(example.isHittable)
        XCTAssertTrue(scene.label.contains("喝水"))
        XCTAssertLessThan(abs(example.frame.midY - scene.frame.midY), 80)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "第一课-drink-例句与动作图"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.buttons["course.next"].tap()
        XCTAssertTrue(app.buttons["course.revealMeaning"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinkable")
        XCTAssertFalse(app.images["course.exampleScene"].exists)
        XCTAssertFalse(app.staticTexts["course.meaning"].exists)
    }
    func testAccessibilityTextPlacesPictureBelowSentence() {
        let app = openFirstCard(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let example = app.staticTexts["course.example"]
        let scene = app.images["course.exampleScene"]
        for _ in 0..<12 where !scene.isHittable { app.swipeUp() }
        XCTAssertTrue(scene.isHittable)
        XCTAssertEqual(example.label, "I drink water.")
        XCTAssertGreaterThan(scene.frame.minY, example.frame.maxY)
    }

    private func openFirstCard(arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launchArguments += arguments
        app.launch()

        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.label.contains("跟我学第一课"))
        for _ in 0..<6 where !start.isHittable { app.swipeUp() }
        start.tap()

        let next = app.buttons["course.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        XCTAssertTrue(next.label.localizedCaseInsensitiveContains("drink"))
        next.tap()

        return app
    }
}
