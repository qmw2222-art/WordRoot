import XCTest

/// Build 57: days 16-100 teach at most 13 new words. Lessons opened in builds 53-56 stay as they were.
/// The fixtures check the course data; a failed check shows 「测试数据无法载入」 and the start button never appears.
@MainActor
final class Trim57Tests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func launch(_ fixture: String, file: StaticString = #filePath, line: UInt = #line) {
        app.launchEnvironment["WORDROOT_TEST_TRIM"] = fixture
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 15), fixture, file: file, line: line)
        XCTAssertFalse(app.staticTexts["测试数据无法载入"].exists, fixture, file: file, line: line)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        _ = button.waitForExistence(timeout: 4)
        // Rows far down a phase list exist only once they are scrolled to.
        for _ in 0..<14 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private var branches: [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'course.branch.'"))
            .allElementsBoundByIndex.map { String($0.identifier.dropFirst("course.branch.".count)) }
    }

    func testNewLearnerGetsThirteenWordsOnDay31() async throws {
        try await usePurchasedCourse()
        launch("new")
        XCTAssertEqual(app.staticTexts["course.learnedSenses"].label.replacingOccurrences(of: ",", with: ""), "已学 0 / 1262 个词")
        tap("course.phase.daily")
        tap("course.day.31")
        XCTAssertEqual(app.staticTexts["course.root"].label, "duc")
        let words = branches
        // Build 56 taught 20 words here.
        XCTAssertEqual(words.count, 13, words.joined(separator: " "))
        for kept in ["duc.produce", "duc.product", "duc.reduce", "duc.introduce", "duc.introduction", "basic.milk", "basic.stay"] {
            XCTAssertTrue(words.contains(kept), kept)
        }
        for advanced in ["duc.conductor", "duc.conduct", "duc.conduct.behavior", "duc.educate", "duc.production"] {
            XCTAssertFalse(words.contains(advanced), advanced)
        }
    }

    func testEverydayWordsWaitForADayWithRoom() async throws {
        try await usePurchasedCourse()
        launch("new")
        tap("course.phase.daily")
        tap("course.day.17")
        let early = branches
        XCTAssertEqual(early.count, 13, early.joined(separator: " "))
        XCTAssertFalse(early.contains("basic.big"))
        XCTAssertTrue(early.contains("basic.hour"))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("course.phase.travel")
        tap("course.day.49")
        let later = branches
        XCTAssertTrue(later.contains("basic.big"), later.joined(separator: " "))
        XCTAssertTrue(later.contains("basic.after"), later.joined(separator: " "))
    }

    func testLessonsOpenedInBuild56StayAndLaterOnesAreLighter() async throws {
        try await usePurchasedCourse()
        launch("paced-20")
        XCTAssertEqual(app.staticTexts["course.completedCount"].label, "已完成 20 / 100 天")
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 21 天")
        tap("course.phase.daily")
        // Day 17 was finished with its 16 words, big among them.
        tap("course.day.17")
        XCTAssertTrue(app.staticTexts["course.done"].waitForExistence(timeout: 7))
        XCTAssertTrue(app.staticTexts["本课学过的 16 个用法"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // Day 21 was left at its fifth word and opens there again (the fixture checks its 14 words).
        tap("course.day.21")
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 7))
        XCTAssertEqual(app.staticTexts["course.word"].label, "clear")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // Day 31 was never opened: it follows the new plan.
        tap("course.day.31")
        XCTAssertEqual(branches.count, 13)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // big was learned on day 17, so day 49 does not teach it again.
        tap("course.phase.travel")
        tap("course.day.49")
        let later = branches
        XCTAssertFalse(later.contains("basic.big"), later.joined(separator: " "))
        XCTAssertFalse(later.contains("basic.after"), later.joined(separator: " "))
        XCTAssertTrue(later.contains("check.check"), later.joined(separator: " "))
    }

    func testBackupsFromBuild56RestoreAndNewLessonsNeedTheNewFormat() {
        launch("backup")
    }

    func testCardsOfMergedWordsJoinTheFamilyWordOnLaunch() {
        launch("aliases")
        app.terminate()
        launch("aliases-merged")
    }
}
