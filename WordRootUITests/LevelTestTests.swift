import XCTest

/// The level tests: words, grammar gaps, a talk that is heard and a passage that is read, then a report.
/// Nothing is typed, so the test also runs on a phone without a sound.
@MainActor
final class LevelTestTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testB1TestIsTakenScoredAndKept() {
        app.launch()
        let entry = app.buttons["course.levelTests"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        XCTAssertTrue(app.bringUp(entry))
        entry.tap()
        XCTAssertTrue(element("level.test.B1").waitForExistence(timeout: 8))
        XCTAssertTrue(element("level.test.B1").label.contains("还没测过"), element("level.test.B1").label)
        XCTAssertTrue(element("level.test.B2").label.contains("还没测过"), element("level.test.B2").label)
        XCTAssertTrue(element("level.notice").label.contains("不是官方的 CEFR 考试"), element("level.notice").label)
        snapshot("list")

        element("level.test.B1").tap()
        XCTAssertTrue(app.staticTexts["level.title"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["level.notice"].label.contains("不是官方的 CEFR 考试"))
        tap("level.start")

        // The first option every time: the words are drawn at random, the rest has a known score.
        for number in 1...38 {
            let progress = app.staticTexts["level.progress"]
            XCTAssertTrue(progress.waitForExistence(timeout: 8), "question \(number)")
            let part = number <= 20 ? "词汇" : number <= 32 ? "语法" : number <= 35 ? "听力" : "阅读"
            XCTAssertEqual(progress.label, "\(part) · 第 \(number) 题 · 共 38 题")
            if number == 1 { snapshot("word") }
            if number == 21 {
                XCTAssertTrue(app.staticTexts["level.prompt"].label.contains("____"), app.staticTexts["level.prompt"].label)
                snapshot("gap")
            }
            if number == 33 {
                // The talk is heard, never shown, and every sentence of it has its recording.
                XCTAssertFalse(app.staticTexts["level.reading.text"].exists)
                tap("level.play")
                XCTAssertEqual(app.buttons["level.play"].label, "停止")
                XCTAssertFalse(app.staticTexts["声音暂时无法播放，请再点一次。"].exists)
                snapshot("talk")
            }
            if number == 36 {
                XCTAssertEqual(app.staticTexts["level.reading.title"].label, "Learning to Swim at Forty")
                snapshot("passage")
            }
            tap("level.option0")
            if number == 21 { XCTAssertTrue(app.staticTexts["level.note"].waitForExistence(timeout: 4)) }
            tap("level.next")
        }

        let verdict = app.staticTexts["level.verdict"]
        XCTAssertTrue(verdict.waitForExistence(timeout: 8))
        // The first option is right for one of the three questions about the talk: under half, so the mark is missed.
        XCTAssertEqual(verdict.label, "还没达标")
        XCTAssertEqual(app.staticTexts["level.part.语法"].label, "语法 4 / 12")
        XCTAssertEqual(app.staticTexts["level.part.听力"].label, "听力 1 / 3")
        XCTAssertEqual(app.staticTexts["level.part.阅读"].label, "阅读 1 / 3")
        XCTAssertTrue(app.staticTexts["level.part.词汇"].label.hasSuffix(" / 20"), app.staticTexts["level.part.词汇"].label)
        XCTAssertEqual(app.staticTexts["level.lessons"].label, "答错的语法题出自语法第 1、3、5、6、7、8、9 课。")
        snapshot("report")
        tap("level.done")

        XCTAssertTrue(element("level.test.B1").waitForExistence(timeout: 6))
        let kept = element("level.test.B1").label
        XCTAssertTrue(kept.contains("答对 ") && kept.hasSuffix(" / 38 · 还没达标"), kept)
        XCTAssertTrue(element("level.test.B2").label.contains("还没测过"), element("level.test.B2").label)

        // The result is listed with the other tests, under its own name.
        app.navigationBars.buttons.firstMatch.tap()
        let history = app.tabBars.buttons["记录"]
        XCTAssertTrue(history.waitForExistence(timeout: 6))
        history.tap()
        let row = element("history.test.60001")
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains("B1 水平测"), row.label)
        XCTAssertTrue(row.label.contains("语法 4/12"), row.label)
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        XCTAssertTrue(app.bringUp(button), id, file: file, line: line)
        button.tap()
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
