import XCTest

@MainActor
final class NoviceJourneyTests: XCTestCase {
    private let app = XCUIApplication()
    private let port = ["sense.import.goods", "sense.export.goods", "sense.transport.carry",
                        "sense.portable.easy-carry", "port.exporter", "port.importer",
                        "port.transportation", "port.portability"]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        // A derived word asks the learner to work out its meaning before moving on.
        if ["course.next", "course.practiceFamily"].contains(id), app.buttons["course.revealMeaning"].exists {
            app.buttons["course.revealMeaning"].tap()
        }
        if id.hasPrefix("cards.choice.") && !app.buttons[id].exists { tap("cards.showChoices", file: file, line: line) }
        if id.hasPrefix("cards.choice.") && !app.buttons[id].exists { tap("cards.showChoices", file: file, line: line) }
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), id, file: file, line: line)
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private func reachCards() {
        tap("course.start")
        tap("course.next")
        for _ in port.dropLast() { tap("course.next") }
        tap("course.practiceFamily")
    }

    func testStartFromChineseAndLearnTheOppositeDirection() {
        tap("course.start")
        XCTAssertEqual(app.buttons["course.next"].label, "学 import（进口）")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "import")
        XCTAssertTrue(app.buttons["course.audio.word"].exists)
        XCTAssertEqual(app.buttons["course.next"].label, "学 export（出口）")
        tap("course.next")
        let explanation = app.staticTexts["course.coach.word"].label
        for clue in ["im-", "向内", "进口", "ex-", "向外", "出口"] {
            XCTAssertTrue(explanation.contains(clue), explanation)
        }
        app.terminate()
        app.launch()
        XCTAssertEqual(app.buttons["course.start"].label, "继续学 export（出口）")
    }

    func testFamilyCardsReturnStraightToTheNextWord() {
        reachCards()
        for (i, id) in port.enumerated() {
            XCTAssertTrue(app.staticTexts["第 \(i + 1) 张 · 共 8 张"].waitForExistence(timeout: 5))
            tap("cards.choice." + id)
        }
        XCTAssertTrue(app.buttons["cards.close"].waitForExistence(timeout: 5))
        // The round opened from the lesson footer closes with the sheet's own "完成";
        // "继续学 …" belongs to the round opened from the word list.
        XCTAssertEqual(app.buttons["cards.close"].label, "完成")
        tap("cards.close")
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["course.word"].label, "I")
    }

    func testHomeResumesExactCardAndClearsItAfterFinishing() {
        reachCards()
        for (i, id) in port.prefix(3).enumerated() {
            XCTAssertTrue(app.staticTexts["第 \(i + 1) 张 · 共 8 张"].waitForExistence(timeout: 5))
            tap("cards.choice." + id)
        }
        app.terminate()
        app.launch()
        let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.resumeCards.'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        for value in ["port", "第 4 张"] { XCTAssertTrue(resume.label.contains(value), resume.label) }
        // Build 52's daily tasks sit above the saved round, so it can start below the fold.
        for _ in 0..<4 where !resume.isHittable { app.swipeUp() }
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        XCTAssertTrue(app.staticTexts["第 4 张 · 共 8 张"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["cards.prompt"].label, "听到的词是什么意思？")
        for (i, id) in port.dropFirst(3).enumerated() {
            XCTAssertTrue(app.staticTexts["第 \(i + 4) 张 · 共 8 张"].waitForExistence(timeout: 5))
            tap("cards.choice." + id)
        }
        tap("cards.close")
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["course.start"].label, "继续学 I（我）")
        XCTAssertFalse(resume.exists)
    }
}
