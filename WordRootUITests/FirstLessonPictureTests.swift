import XCTest

final class FirstLessonPictureTests: XCTestCase {
    func testFirstLessonDrinkExampleShowsSceneImageWithoutLeakingIntoRecall() {
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()

        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.label.contains("跟我学第一课"))
        start.tap()

        let next = app.buttons["course.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        XCTAssertTrue(next.label.localizedCaseInsensitiveContains("drink"))
        next.tap()

        let example = app.staticTexts["course.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 8))
        XCTAssertEqual(example.label, "I drink water.")

        let scene = app.images["course.exampleScene"]
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        XCTAssertTrue(scene.isHittable)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "第一课-drink-例句与动作图"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Reveal the example before continuing into the recall card.
        app.tapCoordinate(x: 0.5, y: 0.45)
        next.tap()
        XCTAssertFalse(app.images["course.exampleScene"].exists)
    }
}

private extension XCUIApplication {
    func tapCoordinate(x: CGFloat, y: CGFloat) {
        coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    }
}
