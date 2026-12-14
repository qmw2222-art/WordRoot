import XCTest

@MainActor
final class UnifiedUpgradeTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func open(_ fixture: String) {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = fixture
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        // Meaning recall opens with a free answer; the four choices are a hint the learner asks for.
        if id.hasPrefix("cards.choice."), !app.buttons[id].exists, app.buttons["cards.showChoices"].waitForExistence(timeout: 6) {
            app.buttons["cards.showChoices"].tap()
        }
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), id, file: file, line: line)
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
    }

    private var transferEditor: XCUIElement {
        let field = app.textFields["transfer.draft"].firstMatch
        return field.exists ? field : app.textViews["transfer.draft"].firstMatch
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    func testCurrentWordLetsMeWriteMyOwnExampleAndRevisitMyActualAttempt() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-backup-v24"
        app.launch()
        tap("course.start")
        if app.buttons["course.revealMeaning"].exists { tap("course.revealMeaning") }
        tap("course.tryNewSentence")
        tap("transfer.wordAudio")
        XCTAssertFalse(app.alerts["暂时无法发音"].exists)
        XCTAssertFalse(app.staticTexts["transfer.model"].exists)
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        tap("transfer.reveal")
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        let use = app.textFields["transfer.useDraft"]
        for _ in 0..<4 where !use.isHittable { app.swipeUp() }
        use.tap()
        use.typeText("My charger is portable.")
        tap("transfer.saveUse")
        XCTAssertEqual(app.staticTexts["transfer.ownSentence"].label, "My charger is portable.")
        app.terminate()
        app.launch()
        tap("course.start")
        if app.buttons["course.revealMeaning"].exists { tap("course.revealMeaning") }
        tap("course.tryNewSentence")
        XCTAssertFalse(app.staticTexts["transfer.ownSentence"].exists)
        tap("transfer.savedAnswers.toggle")
        XCTAssertEqual(app.staticTexts["transfer.ownSentence"].label, "My charger is portable.")
        tap("transfer.savedAnswers.toggle")
        XCTAssertFalse(app.staticTexts["transfer.ownSentence"].exists)
        app.terminate()
        app.launch()
        tap("course.recentWordAttempt")
        XCTAssertTrue(app.staticTexts["transfer.prompt"].label.contains("portable"))
        XCTAssertFalse(app.staticTexts["transfer.model"].exists)
        XCTAssertEqual(app.staticTexts["transfer.ownSentence"].label, "My charger is portable.")
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
    }

    func testAnInterruptedTransferIsAnEditableDraftBeforeAndAfterAHint() {
        open("yesterday-1")
        tap("home.transfer")
        transferEditor.tap()
        transferEditor.typeText("Warm")
        back()
        tap("home.transfer")
        XCTAssertEqual(transferEditor.value as? String, "Warm")
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        transferEditor.tap()
        transferEditor.typeText(" water.")
        tap("transfer.reveal")
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "Warm water.")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
        transferEditor.tap()
        transferEditor.typeText("Tea")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        tap("home.transfer")
        XCTAssertEqual(transferEditor.value as? String, "Tea")
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "Warm water.")
    }

    func testIncompleteDailyAnswerSurvivesBackgroundAndCanStillBeEdited() {
        open("finished-1")
        func talk() {
            tap("course.phase.daily")
            tap("course.day.1")
            tap("course.talk")
        }
        talk()
        let field = app.textFields["talk.reply"]
        field.tap()
        field.typeText("Some")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launch()
        talk()
        XCTAssertEqual(field.value as? String, "Some")
        XCTAssertFalse(app.staticTexts["talk.myReply"].exists)
        field.tap()
        field.typeText(" tea.")
        tap("talk.save")
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Some tea.")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
    }

    func testChangingTurnsLeavesEachUnsubmittedAnswerEditable() {
        open("finished-1")
        tap("course.phase.daily")
        tap("course.day.1")
        tap("course.talk")
        let field = app.textFields["talk.reply"]
        field.tap()
        field.typeText("Some")
        tap("talk.follow")
        field.tap()
        field.typeText("No")
        tap("回到第一句")
        XCTAssertEqual(field.value as? String, "Some")
        XCTAssertFalse(app.staticTexts["talk.myReply"].exists)
        tap("talk.follow")
        XCTAssertEqual(field.value as? String, "No")
        XCTAssertFalse(app.staticTexts["talk.myReply"].exists)
        tap("talk.save")
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "No")
    }

    func testOralAttemptPreservesDraftWithoutClaimingAWrittenAnswer() {
        open("finished-1")
        tap("course.phase.daily")
        tap("course.day.1")
        tap("course.talk")
        let field = app.textFields["talk.reply"]
        field.tap()
        field.typeText("Some")
        tap("talk.spoken")
        XCTAssertTrue(app.staticTexts["已记下这次口头尝试"].exists)
        XCTAssertFalse(app.staticTexts["talk.myReply"].exists)
        XCTAssertEqual(field.value as? String, "Some")
        app.terminate()
        app.launch()
        tap("course.phase.daily")
        tap("course.day.1")
        tap("course.talk")
        XCTAssertTrue(app.staticTexts["已记下这次口头尝试"].exists)
        XCTAssertEqual(field.value as? String, "Some")
        field.tap()
        field.typeText(" water.")
        tap("talk.save")
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Some water.")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
        XCTAssertEqual(app.staticTexts["talk.oralContext"].label, "第一次开口时还没看示范")
        tap("talk.reveal")
        tap("talk.spoken")
        XCTAssertEqual(app.staticTexts["talk.oralContext"].label, "第一次开口时还没看示范")
        tap("talk.follow")
        tap("talk.reveal")
        tap("talk.spoken")
        XCTAssertEqual(app.staticTexts["talk.oralContext"].label, "第一次开口前已看过示范")
    }

    func testPostponingOrOnlyHearingTheModelKeepsRecallUntilAnExplicitAnswer() {
        open("yesterday-1")
        tap("home.transfer")
        XCTAssertFalse(app.buttons["transfer.done"].exists)
        tap("transfer.reveal")
        tap("transfer.later")
        XCTAssertTrue(app.buttons["home.transfer"].waitForExistence(timeout: 5))
        tap("home.transfer")
        tap("transfer.oral")
        XCTAssertTrue(app.staticTexts["course.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.transfer"].exists)
        app.terminate()
        app.launch()
        XCTAssertFalse(app.buttons["home.transfer"].exists)
    }

    func testTransferOralContextKeepsFirstAttemptModeAfterReentry() {
        open("finished-1")
        tap("course.phase.daily")
        tap("course.day.1")
        tap("course.transfer")
        tap("transfer.oral")
        tap("course.transfer")
        XCTAssertTrue(app.staticTexts["上次记录为独立口头尝试"].waitForExistence(timeout: 5))
        tap("transfer.reveal")
        tap("transfer.later")
        tap("course.transfer")
        tap("transfer.oral")

        tap("course.transfer")
        XCTAssertTrue(app.staticTexts["上次记录为独立口头尝试"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["上次记录为看过示范后的口头尝试"].exists)
    }

    func testOverdueLessonsAreOfferedInCompletionOrderEvenAfterARevisit() {
        open("recall-backlog")
        let button = app.buttons["home.transfer"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.label.contains("第 1 天"), button.label)
        tap("home.transfer")
        let editor = transferEditor
        editor.tap()
        editor.typeText("Warm water.")
        tap("transfer.done")
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.label.contains("第 2 天"), button.label)
    }

    func testLateRetryDoesNotPromiseItsPastDueDateIsInTheFuture() {
        open("expired-retry")
        tap("home.due")
        tap("cards.choice.drink.drink")
        let date = app.staticTexts["cards.nextDate"]
        XCTAssertTrue(date.waitForExistence(timeout: 2))
        XCTAssertTrue(date.label.contains("已到复习时间"), date.label)
        XCTAssertFalse(date.label.contains("分钟后"), date.label)
    }

    func testReplacingWithEarlierBackupClearsOnlyAnswersAbsentFromIt() {
        open("yesterday-1")
        tap("home.transfer")
        transferEditor.tap()
        transferEditor.typeText("Warm water, please.")
        tap("transfer.done")
        XCTAssertFalse(app.buttons["home.transfer"].exists)
        app.terminate()
        open("reset-from-v7")
        XCTAssertTrue(app.buttons["home.transfer"].waitForExistence(timeout: 6))
        tap("home.transfer")
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        XCTAssertTrue(app.staticTexts["transfer.prompt"].exists)
    }
}
