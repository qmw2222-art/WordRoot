import XCTest

@MainActor
final class DeviceProgressReplayTests: XCTestCase {
    func testResumeDayThreeFromIsolatedStoreCopy() throws {
        let id = try isolatedStoreID(ProcessInfo.processInfo.environment["WORDROOT_REPLAY_ID"])
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = id
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        continueAfterFailure = false
        app.launch()
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 3 天")
        XCTAssertTrue(start.label.contains("drinking water"))
        start.tap()
        let current = app.staticTexts["course.word"]
        XCTAssertTrue(current.waitForExistence(timeout: 8))
        XCTAssertEqual(current.label, "drinking water")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "第3天续学 · 真机数据副本"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.terminate()
        app.launch()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertTrue(start.label.contains("drinking water"))
    }

    func testEverydayWordIsDistinctFromLessonFamilyWithCurrentDeviceCopy() throws {
        let id = try isolatedStoreID(ProcessInfo.processInfo.environment["WORDROOT_REPLAY_ID"])
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = id
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 4 天")
        XCTAssertEqual(app.staticTexts["course.currentWord"].label, "food")
        XCTAssertEqual(app.staticTexts["course.currentGroupName"].label, "日常表达")
        app.buttons["course.start"].tap()
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["course.word"].label, "food")
        XCTAssertEqual(app.staticTexts["course.wordGroupName"].label, "日常表达")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "第4天 food 是日常表达"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["course.currentWord"].label, "food")
    }

    private func isolatedStoreID(_ value: String?) throws -> String {
        guard let value, UUID(uuidString: value) != nil else {
            throw XCTSkip("此项只在显式提供 iPhone 15 学习数据副本时运行。")
        }
        return value
    }
}
