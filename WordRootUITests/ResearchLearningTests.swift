import XCTest

@MainActor
final class ResearchLearningTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private func listen(to id: String) {
        app.launch()
        app.tabBars.buttons["地图"].tap()
        let search = app.textFields["map.search"]
        search.tap()
        search.typeText(id == "drink.drink" ? "drink" : "portable")
        tap("search." + id)
        tap("word.practice")
        tap("cards.showChoices")
        XCTAssertTrue(app.buttons["cards.choice." + id].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["cards.wordParts"].exists)
        XCTAssertFalse(app.staticTexts["cards.example"].exists)
    }

    func testWordFamilyUsesItsActualStartingPoint() {
        app.launch()
        app.tabBars.buttons["地图"].tap()
        let headline = app.staticTexts["map.family.headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 6))
        XCTAssertTrue(headline.label.contains("熟词") && headline.label.contains("drink"), headline.label)
        tap("map.directory")
        XCTAssertTrue(app.navigationBars["全部词族"].exists)
        // The floating search field can sit on top of a row, so narrow the list before tapping.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("port")
        tap("directory.family.port")
        let rooted = NSPredicate(format: "label CONTAINS '词根' AND label CONTAINS 'port'")
        let changed = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: rooted, object: headline)], timeout: 8)
        XCTAssertEqual(changed, .completed, headline.label)
        app.terminate()
        app.launch()
        app.tabBars.buttons["地图"].tap()
        XCTAssertTrue(headline.waitForExistence(timeout: 6) && headline.label.contains("port"))
        app.terminate()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "yesterday-1"
        app.launch()
        app.tabBars.buttons["地图"].tap()
        XCTAssertTrue(headline.waitForExistence(timeout: 6) && headline.label.contains("help"), headline.label)
    }

    func testWrongDerivedWordTeachesItsPartsAndHidesUnusedChoices() {
        listen(to: "sense.portable.easy-carry")
        let wrong = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.' AND identifier != 'cards.choice.sense.portable.easy-carry'")).firstMatch
        let selected = wrong.label
        wrong.tap()
        let parts = app.staticTexts["cards.wordParts"]
        XCTAssertTrue(parts.waitForExistence(timeout: 3))
        for part in ["port", "携带", "-able", "能"] { XCTAssertTrue(parts.label.contains(part), parts.label) }
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("便携"))
        XCTAssertTrue(app.staticTexts["cards.comparison"].label.contains(selected))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["cards.answer.audio.word"].isHittable)
        tap("cards.next")
        tap("cards.showChoices")
        XCTAssertTrue(app.buttons["cards.choice.sense.portable.easy-carry"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["cards.wordParts"].exists)
    }

    func testWholeWordCorrectionUsesAnExampleAfterTheAnswer() {
        listen(to: "drink.drink")
        tap("cards.skip")
        XCTAssertFalse(app.staticTexts["cards.wordParts"].exists)
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("喝"))
        XCTAssertEqual(app.staticTexts["cards.example"].label, "I drink water.")
        XCTAssertTrue(app.staticTexts["cards.exampleTranslation"].label.contains("水"))
        tap("cards.exampleAudio")
        XCTAssertTrue(app.staticTexts["cards.feedback"].exists)
        tap("cards.next")
        tap("cards.showChoices")
        XCTAssertTrue(app.buttons["cards.choice.drink.drink"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["cards.example"].exists)
    }

    func testWritingBeforeListeningKeepsTheIndependentAnswer() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "yesterday-1"
        app.launch()
        tap("home.transfer")
        let field = app.textFields["transfer.draft"].firstMatch
        let editor = field.exists ? field : app.textViews["transfer.draft"].firstMatch
        editor.tap()
        editor.typeText("Warm water, please.")
        tap("transfer.reveal")
        XCTAssertTrue(app.staticTexts["transfer.model"].exists)
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "Warm water, please.")
        app.terminate()
        app.launch()
        tap("home.transfer")
        XCTAssertEqual(app.staticTexts["transfer.saved"].label, "Warm water, please.")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
    }

    private func openTalk() {
        app.launch()
        tap("course.phase.daily")
        tap("course.day.1")
        tap("course.talk")
    }

    func testDailyConversationPreservesFirstAndAssistedAnswersAcrossRelaunch() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "finished-1"
        openTalk()
        let field = app.textFields["talk.reply"]
        field.tap()
        field.typeText("Some water, please.")
        tap("talk.reveal")
        XCTAssertTrue(app.staticTexts["talk.model"].exists)
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Some water, please.")
        field.tap()
        field.typeText("Cold water, please.")
        tap("talk.save")
        XCTAssertEqual(app.staticTexts["talk.laterReply"].label, "Cold water, please.")
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Some water, please.")
        tap("talk.follow")
        tap("talk.reveal")
        field.tap()
        field.typeText("No ice, thanks.")
        tap("talk.save")
        XCTAssertTrue(app.staticTexts["看过示范后记下的说法"].exists)
        app.terminate()
        openTalk()
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Some water, please.")
        XCTAssertEqual(app.staticTexts["talk.laterReply"].label, "Cold water, please.")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
        tap("talk.follow")
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "No ice, thanks.")
        XCTAssertTrue(app.staticTexts["看过示范后记下的说法"].exists)
    }

    func testReadingTheFullDialogueMarksBothExamplesAndKeepsEarlierDraft() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "finished-1"
        openTalk()
        let field = app.textFields["talk.reply"]
        let dialogue = app.buttons["听这课的完整对话"]
        tap("听这课的完整对话")
        XCTAssertTrue(app.buttons["talk.dialogue"].exists)
        dialogue.tap()
        field.tap()
        field.typeText("Cold water.")
        tap("talk.save")
        XCTAssertTrue(app.staticTexts["看过示范后记下的说法"].exists)
        tap("talk.follow")
        field.tap()
        field.typeText("No ice.")
        tap("talk.save")
        XCTAssertTrue(app.staticTexts["看过示范后记下的说法"].exists)
        app.terminate()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        openTalk()
        field.tap()
        field.typeText("Tea, please.")
        tap("听这课的完整对话")
        app.terminate()
        openTalk()
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Tea, please.")
        XCTAssertTrue(app.staticTexts["你先想到的说法"].exists)
    }

    func testLegacyAndOralAnswersSurviveBackupWithoutInventingAnAnswer() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "legacytalk-1"
        openTalk()
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Hot tea, please.")
        XCTAssertTrue(app.staticTexts["之前记下的说法"].exists)
        tap("talk.follow")
        tap("talk.spoken")
        XCTAssertTrue(app.staticTexts["已记下这次口头尝试"].exists)
        XCTAssertFalse(app.staticTexts["talk.myReply"].exists)
        app.terminate()
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "talk-backup"
        openTalk()
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "Hot tea, please.")
        XCTAssertTrue(app.staticTexts["之前记下的说法"].exists)
        tap("talk.follow")
        XCTAssertTrue(app.staticTexts["已记下这次口头尝试"].exists)
        XCTAssertFalse(app.staticTexts["talk.myReply"].exists)
        let field = app.textFields["talk.reply"]
        field.tap()
        field.typeText("No ice.")
        tap("talk.save")
        XCTAssertEqual(app.staticTexts["talk.myReply"].label, "No ice.")
        XCTAssertTrue(app.staticTexts["已记下这次口头尝试"].exists)
    }
}
