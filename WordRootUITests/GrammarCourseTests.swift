import XCTest

/// The grammar lessons: ten B1 points and ten B2 points, each studied like a daily sentence pattern.
@MainActor
final class GrammarCourseTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testLaterLessonOpensWithoutUnlocking() {
        app.launch()
        openGrammar()
        XCTAssertEqual(element("grammar.completedCount.B1").label, "B1 · 已完成 0 / 10 课")
        XCTAssertTrue(element("grammar.lesson.1").label.contains("现在完成时"), element("grammar.lesson.1").label)
        XCTAssertEqual(element("grammar.lesson.1").value as? String, "")
        XCTAssertEqual(element("grammar.lesson.2").value as? String, "")
        snapshot("list")
        element("grammar.lesson.2").tap()
        XCTAssertTrue(app.staticTexts["pattern.title"].waitForExistence(timeout: 12))
    }

    func testFirstLessonIsMarkedDoneInTheList() {
        app.launch()
        openGrammar()
        element("grammar.lesson.1").tap()
        let title = app.staticTexts["pattern.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.label, "have / has + 过去分词")
        snapshot("lesson")
        tap("pattern.startDrills")
        var drills = 0
        while !app.staticTexts["pattern.summary"].exists {
            tap("pattern.drill.reveal")
            XCTAssertEqual(app.staticTexts["pattern.drill.result"].label, "对照一下")
            tap("pattern.drill.next")
            drills += 1
            XCTAssertLessThanOrEqual(drills, 10)
        }
        XCTAssertEqual(drills, 10)
        XCTAssertEqual(app.staticTexts["pattern.summary"].label, "10 句里说对了 0 句。想再练，回语法课表再点这一课。")
        XCTAssertEqual(app.buttons["pattern.done"].label, "回到语法课表")
        tap("pattern.done")
        XCTAssertTrue(element("grammar.lesson.1").waitForExistence(timeout: 6))
        XCTAssertEqual(element("grammar.lesson.1").value as? String, "已完成")
        XCTAssertEqual(element("grammar.completedCount.B1").label, "B1 · 已完成 1 / 10 课")

        // A grammar lesson counts as a sentence-pattern lesson of the week, and as a day of study.
        let history = app.tabBars.buttons["记录"]
        XCTAssertTrue(history.waitForExistence(timeout: 6))
        history.tap()
        XCTAssertTrue(app.staticTexts["history.week"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["history.week"].label.hasPrefix("学了 1 天"), app.staticTexts["history.week"].label)
        XCTAssertTrue(app.staticTexts["句型 1 课 · 听对话 0 段 · 开口说 0 轮"].exists)
    }

    private func openGrammar() {
        let entry = app.buttons["course.grammar"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        for _ in 0..<8 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(element("grammar.lesson.1").waitForExistence(timeout: 8))
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
