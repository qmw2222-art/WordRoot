import XCTest

@MainActor
final class Transfer47Tests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func tap(_ identifier: String) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), identifier)
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, identifier)
        button.tap()
    }

    func testTransferEntryShowsTheAuthoredWaterSentenceAndChecksAStandardMeaning() {
        app.launch()
        tap("course.start")
        tap("course.revealMeaning")
        tap("course.tryNewSentence")
        XCTAssertEqual(app.staticTexts["transfer.prompt"].label, "The tap water here is drinkable.")
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        let draft = app.textFields["transfer.draft"]
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap()
        draft.typeText("可以饮用的\n")
        XCTAssertEqual(app.staticTexts["transfer.answerStatus"].label, "上次回答：标准答案匹配")
        tap("transfer.outcome.meaning")
        let useDraft = app.textFields["transfer.useDraft"]
        XCTAssertTrue(useDraft.waitForExistence(timeout: 5))
        useDraft.tap()
        useDraft.typeText("This water is drinkable.")
        tap("transfer.saveUse")
        XCTAssertTrue(app.staticTexts["transfer.targetWordStatus"].label.contains("已核对"))
        XCTAssertTrue(app.staticTexts["transfer.communicationStatus"].exists)
        tap("transfer.done")
        tap("course.tryNewSentence")
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        XCTAssertTrue(app.buttons["transfer.savedAnswers.toggle"].exists)
        tap("transfer.savedAnswers.toggle")
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "可以饮用的")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
    }

    func testUnknownMeaningIsRecordedWithoutAutomaticFailure() {
        app.launch()
        tap("course.start")
        tap("course.revealMeaning")
        tap("course.tryNewSentence")
        let draft = app.textFields["transfer.draft"]
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap()
        draft.typeText("safe to drink\n")
        XCTAssertEqual(app.staticTexts["transfer.answerStatus"].label, "上次回答：已记录，尚未自动判定")
        XCTAssertTrue(app.buttons["transfer.outcome.meaning"].exists)
    }
}
