import XCTest

@MainActor
final class Recall47Tests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testFamilyMeaningPracticeStartsWithUnaidedRecallAndOffersChoicesOnRequest() {
        app.launch()
        app.tabBars.buttons["地图"].tap()
        app.buttons["map.family.headline"].tap()
        let practice = app.buttons["word.practice"]
        XCTAssertTrue(practice.waitForExistence(timeout: 8))
        practice.tap()
        XCTAssertTrue(app.textFields["cards.recallAnswer"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["cards.recallSubmit"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.exists)
        app.buttons["cards.showChoices"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.waitForExistence(timeout: 5))
    }

    func testSpellingModeKeepsExistingChoiceFlow() {
        app.launch()
        app.tabBars.buttons["地图"].tap()
        app.buttons["map.family.headline"].tap()
        app.buttons["word.practice"].tap()
        XCTAssertTrue(app.buttons["cards.mode.spelling"].waitForExistence(timeout: 8))
        app.buttons["cards.mode.spelling"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["cards.recallAnswer"].exists)
    }
}
