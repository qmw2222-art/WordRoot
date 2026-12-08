import XCTest

@MainActor
final class CardNavigationTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testCorrectFamilyChoicePlaysNextQuestionWithoutAnotherTap() {
        app.launchArguments += ["-wordroot.familyStudy.family.port", "finished"]
        app.launch()
        tap("course.start")
        tap("course.family.all")
        tap("family.recapCards")
        tap("cards.choice.sense.import.goods")
        XCTAssertTrue(app.staticTexts["第 2 张 · 共 8 张"].waitForExistence(timeout: 5))
        tap("cards.choice.sense.export.goods")
        XCTAssertTrue(app.staticTexts["第 3 张 · 共 8 张"].waitForExistence(timeout: 5))
        tap("cards.dismiss")
        tap("family.recapCards")
        XCTAssertTrue(app.staticTexts["第 3 张 · 共 8 张"].waitForExistence(timeout: 5))
    }

    func testAChoiceMadeDuringQuestionReplayStillMovesOn() {
        app.launchArguments += ["-wordroot.familyStudy.family.port", "finished"]
        app.launch()
        tap("course.start")
        tap("course.family.all")
        tap("family.recapCards")
        for (index, id) in ["sense.import.goods", "sense.export.goods"].enumerated() {
            tap("cards.choice." + id)
            XCTAssertTrue(app.staticTexts["第 \(index + 2) 张 · 共 8 张"].waitForExistence(timeout: 5))
        }
        tap("cards.showChoices")
        let answer = app.buttons["cards.choice.sense.transport.carry"]
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        app.buttons["cards.listen"].tap()
        answer.tap()
        XCTAssertTrue(app.staticTexts["第 4 张 · 共 8 张"].waitForExistence(timeout: 5))
    }

    func testWrongHomeChoiceWaitsForAnEdgeTapThenRetryFinishesAutomatically() {
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = "basic.like"
        app.launch()
        tap("home.due")
        tap("cards.showChoices")
        XCTAssertTrue(app.buttons["cards.choice.basic.like"].waitForExistence(timeout: 8))
        let others = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.' AND identifier != 'cards.choice.basic.like'"))
        others.firstMatch.tap()
        let next = app.buttons["cards.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        let retry = app.staticTexts["第 2 张 · 共 2 张"]
        let premature = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: retry)
        premature.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [premature], timeout: 2), .completed)
        XCTAssertTrue(app.staticTexts["cards.comparison"].exists)
        XCTAssertGreaterThanOrEqual(next.frame.width, app.frame.width * 0.80)
        XCTAssertGreaterThanOrEqual(next.frame.height, 50)
        XCTAssertGreaterThan(next.frame.midY, app.frame.height * 0.75)
        next.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 4))
        tap("cards.choice.basic.like")
        XCTAssertTrue(app.staticTexts["cards.done"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["cards.round.missed"].label, "首次没答对 1 个。")
        XCTAssertEqual(app.staticTexts["cards.round.independent"].label, "共练了 1 个用法，首次独立想起 0 个。")
        tap("cards.close")
        XCTAssertFalse(app.buttons["home.due"].exists)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        if id.hasPrefix("cards.choice.") && !app.buttons[id].exists { tap("cards.showChoices", file: file, line: line) }
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }
}
