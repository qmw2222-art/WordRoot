import XCTest

@MainActor
final class DailyStartTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), id, file: file, line: line)
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private func startSecondDay() {
        let next = app.buttons["course.followingDay"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.label.contains("2") && next.label.contains("help") && next.label.contains("帮"))
        XCTAssertTrue(next.isHittable)
        XCTAssertGreaterThan(next.frame.midY, app.frame.height * 0.75)
        next.tap()
        XCTAssertEqual(app.staticTexts["course.root"].label, "help")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "help")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].label.contains("help"))
    }

    func testHomeDiscoveryForReturningLearnerKeepsCoursePosition() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-finished-v24"
        app.launch()
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        let resume = start.label
        let day = app.staticTexts["course.suggestedDay"].label
        XCTAssertTrue(day.contains("2"))
        tap("course.discovery")
        XCTAssertTrue(app.staticTexts["discovery.word"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["discovery.meaning"].exists)
        tap("discovery.reveal")
        XCTAssertEqual(app.staticTexts["discovery.meaning"].label, "可饮用的")
        tap("discovery.trySentence")
        XCTAssertEqual(app.staticTexts["transfer.prompt"].label, "The tap water here is drinkable.")
        tap("transfer.later")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, resume)
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, day)
    }

    func testNewDayFromGettingADrinkIntoAskingForHelp() {
        app.launch()
        XCTAssertTrue(app.staticTexts["course.focus"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["course.focus"].label.contains("drink"))
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.root"].label, "drink")
        let ids = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'course.branch.'")).allElementsBoundByIndex
        XCTAssertTrue(ids.contains { $0.identifier == "course.branch.basic.i" })
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drink")
        XCTAssertEqual(app.staticTexts["course.example"].label, "I drink water.")
        // The overview grid is lazy, so count the lesson itself: 16 build-50 words plus the core words is, am.
        var studied = ["drink"]
        while !app.staticTexts["course.done"].exists && studied.count < 30 {
            if app.buttons["course.revealMeaning"].exists { tap("course.revealMeaning") }
            tap("course.next")
            if app.buttons["course.familyRecap.close"].exists { tap("course.familyRecap.close") }
            if app.staticTexts["course.word"].exists { studied.append(app.staticTexts["course.word"].label) }
        }
        XCTAssertEqual(studied.count, 18, studied.joined(separator: " "))
        XCTAssertEqual(Array(studied.suffix(2)), ["is", "am"])
        startSecondDay()
    }

    func testCompletedPortStillOpensHelpAndRecapCanReview() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-finished-v24"
        app.launch()
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label.replacingOccurrences(of: " ", with: ""), "第2天")
        XCTAssertTrue(app.staticTexts["course.focus"].label.contains("help"))
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.root"].label, "help")
        app.terminate()
        app.launch()
        tap("course.phase.daily")
        tap("course.day.1")
        tap("course.recapCards")
        XCTAssertTrue(app.buttons["cards.mode.meaning"].waitForExistence(timeout: 7))
        tap("cards.dismiss")
        startSecondDay()
    }

    func testUnfinishedPortBackupAndRelaunch() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-backup-v24"
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].label.contains("portable"))
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "portable")
        tap("course.next")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].label.contains("exporter"))
    }

    func testNewDrinkingLessonBackupAndRelaunch() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].label.contains("drinkable"))
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinkable")
        XCTAssertTrue(app.buttons["course.revealMeaning"].exists)
        tap("course.revealMeaning")
        tap("course.next")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].label.contains("drinking water"))
    }

    func testUnseenDrinkableMeaningIsHiddenUntilExplicitReveal() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 6))
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinkable")
        XCTAssertFalse(app.staticTexts["course.context.line"].exists)
        XCTAssertFalse(app.staticTexts["course.meaning"].exists)
        XCTAssertFalse(app.staticTexts["这水能喝吗？"].exists)
        XCTAssertFalse(app.staticTexts["可饮用的"].exists)
        XCTAssertTrue(app.buttons["course.revealMeaning"].exists)
        let before = XCTAttachment(screenshot: app.screenshot())
        before.name = "构词线索"; before.lifetime = .keepAlways; add(before)
        tap("course.revealMeaning")
        XCTAssertTrue(app.staticTexts["course.meaning"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["course.meaning"].label, "可饮用的")
        XCTAssertTrue(app.staticTexts["course.context.line"].exists)
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "Is this water drinkable?")
        XCTAssertTrue(app.staticTexts["这水能喝吗？"].exists)
        XCTAssertFalse(app.buttons["course.revealMeaning"].exists)
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "揭晓词义"; after.lifetime = .keepAlways; add(after)
    }

    func testDrinkableRemainsUnseenAfterRevealAndRelaunch() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launch()
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinkable")
        tap("course.revealMeaning")
        XCTAssertEqual(app.staticTexts["course.meaning"].label, "可饮用的")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 6))
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinkable")
        XCTAssertFalse(app.staticTexts["course.meaning"].exists)
        XCTAssertTrue(app.buttons["course.revealMeaning"].exists)
    }

    func testClosedInferenceCardAcceptsIndependentMeaningAndKeepsFirstAnswer() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launch()
        tap("course.start")
        tap("course.revealMeaning")
        tap("course.tryNewSentence")
        XCTAssertEqual(app.staticTexts["transfer.prompt"].label, "The tap water here is drinkable.")
        XCTAssertFalse(app.staticTexts["course.meaning"].exists)
        XCTAssertFalse(app.staticTexts["transfer.model"].exists)
        let draft = app.textFields["transfer.draft"]
        draft.tap()
        draft.typeText("safe to drink\n")
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "safe to drink")
        tap("transfer.reveal")
        XCTAssertTrue(app.staticTexts["transfer.model"].exists)
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
        tap("transfer.done")
        XCTAssertTrue(app.buttons["course.next"].waitForExistence(timeout: 5))
        let practiceAgain = app.buttons["course.tryNewSentence"].firstMatch
        XCTAssertTrue(practiceAgain.waitForExistence(timeout: 5))
        let ready = NSPredicate(format: "hittable == true")
        let reentered = XCTNSPredicateExpectation(predicate: ready, object: practiceAgain)
        if XCTWaiter.wait(for: [reentered], timeout: 5) != .completed {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Course after closing new sentence"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            XCTFail(app.debugDescription)
            return
        }
        practiceAgain.tap()
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        tap("transfer.savedAnswers.toggle")
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "safe to drink")
        app.terminate()
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "meaning-backup"
        app.launch()
        tap("course.start")
        tap("course.revealMeaning")
        tap("course.tryNewSentence")
        XCTAssertFalse(app.staticTexts["transfer.saved"].exists)
        tap("transfer.savedAnswers.toggle")
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "safe to drink")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
    }

    func testSeeingModelMarksOnlyTheNewSentenceAnswerAsAssisted() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launch()
        tap("course.start")
        tap("course.revealMeaning")
        tap("course.tryNewSentence")
        tap("transfer.reveal")
        app.textFields["transfer.draft"].tap()
        app.textFields["transfer.draft"].typeText("safe to drink\n")
        XCTAssertTrue(app.staticTexts["看过示范后写下的解释"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "safe to drink")
    }

    func testQuietUnseenDrinkableCanBeRevealedWithoutRecordingAnswer() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "drink-backup-v25"
        app.launch()
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "drinkable")
        XCTAssertFalse(app.staticTexts["course.meaning"].exists)
        XCTAssertTrue(app.buttons["course.revealMeaning"].exists)
        tap("course.revealMeaning")
        XCTAssertEqual(app.staticTexts["course.meaning"].label, "可饮用的")
        // Looking at the meaning must not consume the lesson or create an answer.
        XCTAssertTrue(app.buttons["course.next"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '答对' OR label CONTAINS '首答'")).firstMatch.exists)
    }

    func testPointReadAndListenToBothWordsFromPort() {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launch()
        tap("course.start")
        tap("course.branch.basic.i")
        XCTAssertEqual(app.staticTexts["course.word"].label, "I")
        tap("course.audio.word")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "take")
        tap("course.audio.word")
        tap("course.readingAid")
        XCTAssertFalse(app.staticTexts["course.readingSound"].label.contains("泰"))
        XCTAssertTrue(app.staticTexts["course.readingSound"].label.contains("诶"))
    }
}

