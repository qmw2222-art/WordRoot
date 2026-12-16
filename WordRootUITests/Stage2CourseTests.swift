import XCTest

/// The second stage: common words outside the 100-day course, twelve a lesson.
@MainActor
final class Stage2CourseTests: XCTestCase {
    private let app = XCUIApplication()
    private let firstLesson = ["eleven", "twelve", "thirteen", "fifteen", "eighteen", "thirty",
                               "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testOnlyTheFirstLessonIsFree() {
        app.launch()
        openStage2()
        XCTAssertEqual(element("stage2.completedCount").label, "已完成 0 / 74 课")
        XCTAssertEqual(element("stage2.lesson.1").value as? String, "")
        XCTAssertTrue(element("stage2.lesson.1").label.contains("数到一百"))
        XCTAssertEqual(element("stage2.lesson.2").value as? String, "开通后学习")
        snapshot("list")
        element("stage2.lesson.2").tap()
        XCTAssertTrue(app.buttons["membership.buy.lifetime"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["stage2.word"].exists)
        snapshot("gate")
    }

    func testFirstLessonGoesFromCardsToPracticeToDialogueAndIsRecorded() {
        app.launch()
        openStage2()
        element("stage2.lesson.1").tap()
        for (index, spelling) in firstLesson.enumerated() {
            let word = app.staticTexts["stage2.word"]
            XCTAssertTrue(word.waitForExistence(timeout: 8), spelling)
            XCTAssertEqual(word.label, spelling)
            XCTAssertEqual(app.staticTexts["stage2.position"].label, "第 \(index + 1) 个 · 共 12 个")
            XCTAssertTrue(app.staticTexts["stage2.meaning"].exists)
            XCTAssertTrue(app.staticTexts["stage2.example"].exists)
            // Second-stage cards stay plain: no formation line and no part of speech.
            XCTAssertFalse(app.staticTexts["stage2.formation"].exists)
            XCTAssertFalse(app.staticTexts["数词"].exists)
            XCTAssertEqual(app.buttons["stage2.previous"].exists, index > 0)
            if index == 0 { snapshot("card") }
            tap("stage2.next")
        }
        for (index, spelling) in firstLesson.enumerated() {
            let hint = app.buttons["cards.showChoices"]
            XCTAssertTrue(hint.waitForExistence(timeout: 10), spelling)
            hint.tap()
            let answer = app.buttons["cards.choice.stage2." + spelling]
            XCTAssertTrue(answer.waitForExistence(timeout: 8), spelling)
            answer.tap()
            if index + 1 < firstLesson.count {
                XCTAssertTrue(app.staticTexts["第 \(index + 2) 张 · 共 12 张"].waitForExistence(timeout: 8), spelling)
            }
        }
        XCTAssertTrue(app.staticTexts["cards.done"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["cards.close"].label, "听对话")
        tap("cards.close")
        tap("listening.play")
        XCTAssertTrue(app.buttons["listening.q0.option0"].waitForExistence(timeout: 120))
        tap("listening.q0.option0")
        tap("listening.q1.option1")
        tap("listening.check")
        XCTAssertEqual(app.staticTexts["listening.score"].label, "答对 2 / 2 题")
        XCTAssertEqual(app.buttons["listening.done"].label, "完成这一课")
        tap("listening.done")
        XCTAssertTrue(app.staticTexts["stage2.done"].waitForExistence(timeout: 6))
        snapshot("done")

        // The next lesson is paid. It takes this lesson's place, so one step back is the list.
        tap("stage2.nextLesson")
        XCTAssertTrue(app.buttons["membership.buy.lifetime"].waitForExistence(timeout: 12))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("stage2.lesson.1").waitForExistence(timeout: 6))
        XCTAssertEqual(element("stage2.lesson.1").value as? String, "已完成")
        XCTAssertEqual(element("stage2.completedCount").label, "已完成 1 / 74 课")

        // Twelve second-stage words do not count towards the words of the 100-day course.
        app.navigationBars.buttons.firstMatch.tap()
        let learned = app.staticTexts["course.learnedSenses"]
        XCTAssertTrue(learned.waitForExistence(timeout: 6))
        XCTAssertTrue(learned.label.hasPrefix("已学 0 /"), learned.label)
        // The lesson counts as a day of study, and its dialogue is not day 1 of the 100-day plan.
        app.tabBars.buttons["记录"].tap()
        XCTAssertTrue(app.staticTexts["history.week"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["history.week"].label.hasPrefix("学了 1 天"), app.staticTexts["history.week"].label)
        XCTAssertTrue(app.staticTexts["句型 0 课 · 听对话 0 段 · 开口说 0 轮"].exists)
        let row = element("history.stage2.1")
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains("数到一百") && row.label.contains("已完成"), row.label)
        snapshot("history")
    }

    func testRestoredLessonStaysFinishedAndNextLessonReplacesIt() async throws {
        try await usePurchasedCourse()
        app.launchEnvironment["WORDROOT_TEST_STAGE2"] = "finished-1"
        app.launch()
        openStage2()
        XCTAssertEqual(element("stage2.lesson.1").value as? String, "已完成")
        XCTAssertEqual(element("stage2.lesson.2").value as? String, "")
        element("stage2.lesson.1").tap()
        XCTAssertTrue(app.staticTexts["stage2.done"].waitForExistence(timeout: 8))
        tap("stage2.nextLesson")
        let word = app.staticTexts["stage2.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 8))
        XCTAssertEqual(word.label, "fourteen")
        tap("stage2.next")
        XCTAssertEqual(app.staticTexts["stage2.position"].label, "第 2 个 · 共 12 个")
        // One step back from lesson 2 is the list, not lesson 1.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("stage2.lesson.2").waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["stage2.done"].exists)
        // The unfinished lesson opens where it stopped.
        element("stage2.lesson.2").tap()
        XCTAssertTrue(app.staticTexts["stage2.position"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["stage2.position"].label, "第 2 个 · 共 12 个")
    }

    private func openStage2() {
        let entry = app.buttons["course.stage2"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        for _ in 0..<8 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(element("stage2.lesson.1").waitForExistence(timeout: 8))
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        button.tap()
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
