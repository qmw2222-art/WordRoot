import XCTest

@MainActor
final class ReplayExistingProgressTests: XCTestCase {
    func testContinueExistingThirdDayWithoutCreditingOrConsumingAWord() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = "$id"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 3 天")
        XCTAssertTrue(start.label.contains("drinking water"))
        start.tap()
        let current = app.staticTexts["course.word"]
        XCTAssertTrue(current.waitForExistence(timeout: 8))
        XCTAssertEqual(current.label, "drinking water")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "第3天续学 · 真机数据副本"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
        app.launch()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.label.contains("drinking water"))
    }
}
