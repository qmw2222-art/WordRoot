import XCTest

@MainActor
final class JourneyReviewTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        if id.hasPrefix("cards.choice.") && !app.buttons[id].exists { tap("cards.showChoices", file: file, line: line) }
        if id.hasPrefix("cards.choice.") && !app.buttons[id].exists { tap("cards.showChoices", file: file, line: line) }
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), id, file: file, line: line)
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private func due(_ id: String = "basic.like") {
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = id
        app.launch()
        tap("home.due")
        tap("cards.showChoices")
        XCTAssertTrue(app.buttons["cards.choice." + id].waitForExistence(timeout: 8))
    }

    func testDayButtonPrecedesSavedFamilyAndLargeReviewCountIsVisible() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-finished-v24"
        app.launchArguments += ["-wordroot.familyStudy.family.port", "finished"]
        app.launch()
        let due = app.buttons["home.due"]
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        let total = Int((due.value as? String ?? "").filter(\.isNumber)) ?? 0
        XCTAssertGreaterThan(total, 10)
        // Build 53: one round holds up to 20 cards, so these all fit in it.
        XCTAssertLessThanOrEqual(total, 20)
        XCTAssertTrue(due.label.contains(String(total)) && !due.label.contains("本轮"), due.label)
        tap("course.phase.daily"); tap("course.day.1"); tap("course.recapCards")
        tap("cards.choice.sense.import.goods")
        XCTAssertTrue(app.staticTexts["第 2 张 · 共 8 张"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.resumeCards.'")).firstMatch
        let start = app.buttons["course.start"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isHittable)
        XCTAssertLessThan(start.frame.midY, resume.frame.midY)
        XCTAssertTrue(start.label.contains("2"))
    }

    func testRevisitingFinishedDayKeepsLatestUnfinishedDayOnHome() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-finished-v24"
        app.launch()
        tap("course.phase.daily"); tap("course.day.3"); tap("course.next")
        let target = app.staticTexts["course.word"].label
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["course.start"].label.contains(target))
        tap("course.phase.daily"); tap("course.day.1"); tap("course.previous")
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["course.suggestedDay"].label.contains("3"))
        XCTAssertTrue(app.buttons["course.start"].label.contains(target))
    }

    func testDueRetryAfterRelaunchKeepsModeAndFinishesWithNamedWord() {
        due()
        tap("cards.mode.spelling"); tap("cards.unknown")
        let date = app.staticTexts["cards.nextDate"].label.components(separatedBy: "（").last
        tap("cards.dismiss")
        app.terminate(); app.launch()
        let resume = app.buttons["home.due"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.label.contains("继续") && resume.label.contains("2"))
        tap("home.due")
        XCTAssertTrue(app.staticTexts["刚才那张，再想一次"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["cards.prompt"].label.contains("哪个单词"))
        tap("cards.choice.basic.like"); app.buttons["cards.hold"].tap()
        XCTAssertEqual(app.staticTexts["cards.nextDate"].label.components(separatedBy: "（").last, date)
        tap("cards.next")
        XCTAssertTrue(app.staticTexts["cards.done"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["cards.missed.basic.like"].label.contains("像"))
        tap("cards.missed.basic.like.audio")
        tap("cards.close")
        XCTAssertFalse(app.buttons["home.due"].labelIfPresent?.contains("继续") == true)
    }

    func testWrongAndCorrectChoicesHaveUnambiguousHistory() {
        due()
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.' AND identifier != 'cards.choice.basic.like'"))
        let wrong = choices.firstMatch.label
        choices.firstMatch.tap()
        tap("cards.dismiss")
        app.tabBars.buttons["记录"].tap()
        let result = app.staticTexts["history.result.basic.like"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 4))
        XCTAssertTrue(result.label.contains("选错") && result.label.contains(wrong), result.label)
        XCTAssertTrue(app.staticTexts["history.word.basic.like"].firstMatch.label.contains("像"))
        app.tabBars.buttons["课程"].tap()
        tap("home.due"); tap("cards.choice.basic.like")
        XCTAssertTrue(app.staticTexts["cards.done"].waitForExistence(timeout: 5))
        tap("cards.close")
        app.tabBars.buttons["记录"].tap()
        let rows = app.staticTexts.matching(identifier: "history.result.basic.like").allElementsBoundByIndex
        XCTAssertTrue(rows.contains { $0.label.contains("回练") && $0.label.contains("选对") })
    }

    func testCleanRoundDoesNotMarkCorrectWordForRelearning() {
        due("basic.new"); tap("cards.choice.basic.new")
        XCTAssertTrue(app.staticTexts["cards.done"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["cards.missed.basic.new"].exists)
        tap("cards.close"); app.tabBars.buttons["记录"].tap()
        XCTAssertTrue(app.staticTexts["history.result.basic.new"].firstMatch.label.contains("选对"))
        XCTAssertTrue(app.staticTexts["history.word.basic.new"].firstMatch.label.contains("新"))
    }
}

private extension XCUIElement {
    var labelIfPresent: String? { exists ? label : nil }
}
