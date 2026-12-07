import XCTest

@MainActor
final class OverviewGroupingTests: XCTestCase {
    func testFirstLessonSeparatesFamilyFromOtherWordsAndPreservesJumps() {
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let family = app.staticTexts["course.overview.family"]
        let other = app.staticTexts["course.overview.other"]
        XCTAssertTrue(family.waitForExistence(timeout: 8))
        XCTAssertEqual(family.label, "drink 词族")
        XCTAssertEqual(other.label, "本课还会用到")
        let derivative = app.buttons["course.branch.drink.drinkable"]
        let pronoun = app.buttons["course.branch.basic.i"]
        XCTAssertTrue(derivative.exists && pronoun.exists)
        XCTAssertGreaterThan(derivative.frame.minY, family.frame.minY)
        XCTAssertLessThan(derivative.frame.minY, other.frame.minY)
        XCTAssertGreaterThan(pronoun.frame.minY, other.frame.minY)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "第一课分开词族和日常用词"
        shot.lifetime = .keepAlways
        add(shot)
        pronoun.tap()
        XCTAssertEqual(app.staticTexts["course.word"].label, "I")
    }
}
