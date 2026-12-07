import XCTest

@MainActor
final class ResetProgressTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
    }

    func testResetClosesMapWordAndRemovesResumeBookmark() {
        app.tabBars.buttons["地图"].tap()
        let search = app.textFields["map.search"]
        search.tap()
        search.typeText("bag")
        app.buttons["search.basic.bag"].tap()
        XCTAssertEqual(app.staticTexts["word.word"].label, "bag")
        app.tabBars.buttons["设置"].tap()
        app.buttons["删除本机学习记录"].tap()
        app.alerts.buttons["删除"].tap()
        app.tabBars.buttons["地图"].tap()
        XCTAssertTrue(app.staticTexts["map.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["map.resume"].exists)
        XCTAssertFalse(app.staticTexts["word.word"].exists)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "WORDROOT_TEST_LEGACY_DAY")
        app.launch()
        app.tabBars.buttons["地图"].tap()
        XCTAssertTrue(app.staticTexts["map.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["map.resume"].exists)
    }

    func testCancelThenConfirmDeletionReturnsToDayOneAfterRelaunch() {
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        XCTAssertTrue(app.staticTexts["course.root"].waitForExistence(timeout: 5))
        app.buttons["course.next"].tap()
        XCTAssertEqual(app.staticTexts["course.word"].label, "import")

        app.tabBars.buttons["设置"].tap()
        let delete = app.buttons["删除本机学习记录"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let cancel = app.alerts.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()

        app.tabBars.buttons["课程"].tap()
        XCTAssertEqual(app.staticTexts["course.word"].label, "import")

        app.tabBars.buttons["设置"].tap()
        app.buttons["删除本机学习记录"].tap()
        let confirmation = app.alerts["删除本机学习记录？"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["删除"].tap()

        app.tabBars.buttons["课程"].tap()
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 1 天")
        XCTAssertEqual(app.staticTexts["course.completedCount"].label, "已完成 0 / 100 天")
        XCTAssertEqual(app.staticTexts["course.learnedSenses"].label.replacingOccurrences(of: ",", with: ""), "已学 0 / 1333 个用法")
        XCTAssertTrue(app.buttons["course.start"].label.contains("跟我学第一课"))

        app.tabBars.buttons["记录"].tap()
        XCTAssertTrue(app.staticTexts["还没有学习记录"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "WORDROOT_TEST_LEGACY_DAY")
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 1 天")
        XCTAssertEqual(app.staticTexts["course.currentWord"].label, "drink")
        XCTAssertEqual(app.staticTexts["course.currentGroupName"].label, "drink 词族")
        XCTAssertEqual(app.staticTexts["course.learnedSenses"].label.replacingOccurrences(of: ",", with: ""), "已学 0 / 1333 个用法")
    }
}
