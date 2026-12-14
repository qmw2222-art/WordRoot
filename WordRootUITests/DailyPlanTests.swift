import XCTest

@MainActor
final class DailyPlanTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func tap(_ id: String, timeout: TimeInterval = 6, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout), id, file: file, line: line)
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    func testPatternLessonIsMarkedDoneOnHome() {
        app.launch()
        XCTAssertTrue(app.buttons["plan.pattern"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["plan.pattern"].value as? String, "未完成")
        tap("plan.pattern")
        XCTAssertTrue(app.staticTexts["pattern.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.isHittable)
        tap("pattern.startDrills")
        var drills = 0
        while !app.staticTexts["pattern.summary"].exists {
            tap("pattern.drill.reveal")
            XCTAssertEqual(app.staticTexts["pattern.drill.result"].label, "对照一下")
            tap("pattern.drill.next")
            drills += 1
            XCTAssertLessThanOrEqual(drills, 6)
        }
        XCTAssertGreaterThanOrEqual(drills, 3)
        XCTAssertTrue(app.staticTexts["pattern.summary"].label.contains("说对了 0 句"))
        tap("pattern.done")
        XCTAssertTrue(app.buttons["plan.pattern"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["plan.pattern"].value as? String, "已完成")
        XCTAssertEqual(app.buttons["plan.listening"].value as? String, "未完成")
    }

    func testListeningAsksQuestionsThenShowsTranscript() {
        app.launch()
        tap("plan.listening", timeout: 8)
        XCTAssertTrue(app.staticTexts["listening.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["listening.q0.option0"].exists)
        app.segmentedControls["listening.speed"].buttons["常速"].tap()
        tap("listening.play")
        XCTAssertTrue(app.buttons["listening.q0.option0"].waitForExistence(timeout: 90))
        XCTAssertFalse(app.buttons["listening.done"].exists)
        var question = 0
        while app.buttons["listening.q\(question).option0"].exists {
            tap("listening.q\(question).option0")
            question += 1
        }
        XCTAssertGreaterThanOrEqual(question, 2)
        tap("listening.check")
        XCTAssertTrue(app.staticTexts["listening.score"].waitForExistence(timeout: 3))
        tap("listening.done")
        XCTAssertTrue(app.buttons["plan.listening"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["plan.listening"].value as? String, "已完成")
    }

    func testSpeakingRoundAppearsOnceAWordIsLearned() {
        app.launch()
        XCTAssertTrue(app.buttons["plan.pattern"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["plan.speaking"].exists)
        app.terminate()
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = "basic.new"
        app.launch()
        tap("plan.speaking", timeout: 8)
        XCTAssertTrue(app.staticTexts["speaking.prompt"].waitForExistence(timeout: 5))
        tap("speaking.reveal")
        XCTAssertTrue(app.staticTexts["new"].waitForExistence(timeout: 3))
        tap("speaking.next")
        XCTAssertTrue(app.staticTexts["speaking.summary"].waitForExistence(timeout: 3))
        tap("speaking.done")
        XCTAssertEqual(app.buttons["plan.speaking"].value as? String, "已完成")
    }

    func testPlacementCheckIsOfferedOnceAndRecorded() {
        app.launch()
        tap("plan.entryTest", timeout: 8)
        var answered = 0
        while !app.staticTexts["test.words"].exists {
            tap("test.option0")
            tap("test.next")
            answered += 1
            XCTAssertLessThanOrEqual(answered, 20)
        }
        XCTAssertEqual(answered, 20)
        XCTAssertTrue(app.staticTexts["test.words"].label.hasPrefix("抽查的 20 个词里认识"))
        tap("test.done")
        XCTAssertTrue(app.buttons["plan.pattern"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["plan.entryTest"].exists)
        app.tabBars.buttons["记录"].tap()
        XCTAssertTrue(app.staticTexts["入学测"].waitForExistence(timeout: 5))
    }

    func testStudyPlanSettingsKeepTheChosenMinutes() {
        app.launch()
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.staticTexts["学习计划"].waitForExistence(timeout: 5) || app.staticTexts["学习计划".uppercased()].exists)
        let picker = app.buttons["settings.dailyMinutes"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("45") || (picker.value as? String)?.contains("45") == true)
        picker.tap()
        app.buttons["60 分钟"].firstMatch.tap()
        app.terminate()
        app.launch()
        app.tabBars.buttons["设置"].tap()
        let saved = app.buttons["settings.dailyMinutes"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(saved.label.contains("60") || (saved.value as? String)?.contains("60") == true)
    }
}
