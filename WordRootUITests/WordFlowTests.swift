import XCTest

@MainActor
final class WordFlowTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(legacy: Bool = false) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        if legacy { app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "1" }
        app.launch()
    }

    func testWholePartsAndSentenceNeighbors() {
        launch()
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.rootIPA"].label, "/pɔrt/")
        adjacent(app.staticTexts["course.rootIPA"], app.buttons["course.audio.root"])
        tap("course.audio.root")
        tap("course.branch.sense.portable.easy-carry")
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["course.word"].label, "portable")
        XCTAssertEqual(app.staticTexts["course.partIPA.1"].label, "/əbəl/")
        adjacent(app.staticTexts["course.partIPA.1"], app.buttons["course.partAudio.1"])
        tap("course.audio.word")
        tap("course.partAudio.0")
        tap("course.partAudio.1")
        for relative in ["exporter", "importer", "transportation", "portability"] {
            tap("course.next")
            XCTAssertEqual(app.staticTexts["course.word"].label, relative)
        }
        tap("course.next")
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["course.word"].label, "I")
        XCTAssertEqual(app.staticTexts["course.example"].label, "Can I take this portable lamp in my bag?")
        // The sentence with tappable neighbours sits on the family word it was written for: portable.
        for _ in 0..<5 { tap("course.previous") }
        XCTAssertEqual(app.staticTexts["course.word"].label, "portable")
        tap("course.context.basic.bag")
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["course.word"].label, "bag")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "词骨")).firstMatch.exists)
    }

    func testBeginnerCanListenThroughMixedLanguageExplanation() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        let run = UUID().uuidString
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = run
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        tap("course.start")
        tap("course.context.basic.i")
        XCTAssertEqual(app.staticTexts["course.word"].label, "I")
        tap("course.demo")
        let guide = app.buttons["course.demo"]
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "带读中"), object: guide)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 6), .completed)
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "可播放"), object: guide)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 30), .completed)
        tap("course.context.audio")
        for _ in 0..<20 {
            if app.buttons["course.familyRecap.close"].exists { tap("course.familyRecap.close") }
            if app.staticTexts["course.done"].exists { break }
            tap("course.next")
        }
        // The last missing family word can reveal the daily summary underneath its word-list sheet.
        let closeList = app.buttons["course.familyRecap.close"]
        if closeList.waitForExistence(timeout: 2) { tap("course.familyRecap.close") }
        tap("course.talk")
        tap("talk.listen")
        let partner = app.buttons["talk.listen"]
        let end = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "朗读中"), object: partner)
        XCTAssertEqual(XCTWaiter.wait(for: [end], timeout: 12), .completed)
        tap("talk.reveal")
        XCTAssertTrue(app.staticTexts["talk.model"].exists)
        try await Task.sleep(for: .seconds(6))
        tap("听这课的完整对话")
        tap("talk.dialogue")
        let dialogue = app.buttons["talk.dialogue"]
        let dialogueEnd = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "朗读中"), object: dialogue)
        XCTAssertEqual(XCTWaiter.wait(for: [dialogueEnd], timeout: 18), .completed)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testTransportPronunciationFollowsTheMeaningOnDay42() async throws {
        try await usePurchasedCourse()
        launch()
        tap("course.phase.travel")
        tap("course.day.42")
        tap("course.branch.sense.transport.carry")
        XCTAssertEqual(app.staticTexts["course.ipa"].label, "/trænˈspɔrt/")
        tap("course.audio.word")
        // The noun comes later in this lesson than it once did; walk on until the spelling returns.
        var between: [String] = []
        for _ in 0..<8 {
            tap("course.next")
            let current = app.staticTexts["course.word"].label
            if current == "transport" { break }
            between.append(current)
        }
        XCTAssertFalse(between.isEmpty)
        XCTAssertFalse(between.contains("transport"), between.joined(separator: " "))
        XCTAssertEqual(app.staticTexts["course.word"].label, "transport")
        XCTAssertEqual(app.staticTexts["course.ipa"].label, "/ˈtrænspɔrt/")
        XCTAssertTrue(app.staticTexts["course.example"].label.contains("public transport"), app.staticTexts["course.example"].label)
        tap("course.audio.word")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testIntroductionDistinguishesTheWholeWordFromItsStemOnDay79() async throws {
        try await usePurchasedCourse()
        launch()
        tap("course.phase.other")
        tap("course.day.79")
        tap("course.branch.duc.introduce")
        XCTAssertEqual(app.staticTexts["course.ipa"].label, "/ˌɪntrəˈdus/")
        tap("course.audio.word")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "introduction")
        XCTAssertEqual(app.staticTexts["course.ipa"].label, "/ˌɪntrəˈdʌkʃən/")
        tap("course.audio.word")
        XCTAssertEqual(app.staticTexts["course.partIPA.0"].label, "/ˌɪntrəˈdʌk/")
        XCTAssertTrue(app.buttons["course.partAudio.0"].label.contains("introduc-"))
        tap("course.partAudio.0")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testLegacyPositionAndOneProgress() {
        launch(legacy: true)
        XCTAssertTrue(app.staticTexts["course.learnedSenses"].label.replacingOccurrences(of: ",", with: "").contains("4 / 1333"))
        XCTAssertFalse(app.staticTexts["course.basicProgress"].exists)
        tap("course.start")
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["course.word"].label, "I")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertEqual(app.buttons["home.due"].value as? String, "共有4个词到期")
        XCTAssertFalse(app.tabBars.buttons["复习"].exists)
    }

    func testWrongChoiceRetriesWithoutExtendingInterval() {
        launch(legacy: true)
        app.tabBars.buttons["地图"].tap()
        tap("branch.sense.export.goods")
        tap("word.practice")
        tap("cards.mode.meaning")
        XCTAssertFalse(app.staticTexts["cards.feedback"].exists)
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'"))
        tap("cards.showChoices")
        XCTAssertGreaterThanOrEqual(choices.count, 3)
        let wrong = choices.allElementsBoundByIndex.first { !$0.label.contains("出口") }!
        wrong.tap()
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("出口"))
        let date = app.staticTexts["cards.nextDate"].label
        XCTAssertTrue(date.contains("分钟"))
        tap("cards.next")
        tap("cards.mode.meaning")
        tap("cards.choice.sense.export.goods")
        XCTAssertEqual(app.staticTexts["cards.nextDate"].label, date)
        XCTAssertTrue(app.staticTexts["cards.done"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        XCTAssertEqual(app.buttons["home.due"].value as? String, "共有3个词到期")
    }

    func testCorrectReviewPersistsAndRecapStartsCards() {
        launch()
        tap("course.start")
        tap("course.lessonAutoVoice")
        for _ in 0..<18 {
            tap("course.next")
            if app.buttons["course.familyRecap.close"].exists { tap("course.familyRecap.close") }
        }
        tap("course.recapCards")
        tap("cards.mode.meaning")
        // An unaided answer earns the long interval; asking for the choices would count as a hint.
        let recall = app.textFields["cards.recallAnswer"]
        XCTAssertTrue(recall.waitForExistence(timeout: 4))
        recall.tap()
        recall.typeText("进口")
        tap("cards.recallSubmit")
        XCTAssertTrue(app.staticTexts["cards.feedback"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.hasPrefix("独立回忆正确"), app.staticTexts["cards.feedback"].label)
        XCTAssertTrue(app.staticTexts["cards.nextDate"].label.contains("天"))
        app.terminate(); app.launch()
        XCTAssertEqual(app.buttons["home.due"].value as? String, "共有16个词到期")
    }

    func testPracticeFromMapAndOneVoice() {
        launch()
        app.tabBars.buttons["地图"].tap()
        tap("branch.sense.export.goods")
        tap("word.practice")
        XCTAssertTrue(app.buttons["cards.listen"].exists)
        tap("cards.mode.spelling")
        XCTAssertGreaterThanOrEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'cards.choice.'")).count, 3)
        XCTAssertFalse(app.textFields.firstMatch.exists)
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.staticTexts["settings.voice"].label.contains("Heart"))
        XCTAssertFalse(app.buttons["settings.voice"].exists)
        tap("settings.voice.audition")
    }

    private func adjacent(_ left: XCUIElement, _ right: XCUIElement) {
        XCTAssertLessThan(abs(left.frame.midY - right.frame.midY), 12)
        XCTAssertLessThan(abs(right.frame.minX - left.frame.maxX), 25)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        // A derived word asks the learner to work out its meaning before moving on.
        if ["course.next", "course.practiceFamily"].contains(id), app.buttons["course.revealMeaning"].exists {
            app.buttons["course.revealMeaning"].tap()
        }
        // Meaning recall opens with a free answer; the four choices are a hint the learner asks for.
        if id.hasPrefix("cards.choice."), !app.buttons[id].exists, app.buttons["cards.showChoices"].waitForExistence(timeout: 6) {
            app.buttons["cards.showChoices"].tap()
        }
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 4), id, file: file, line: line)
        if id.hasPrefix("course.branch.") || id.hasPrefix("course.context.") || id=="word.practice" {
            let scroll = app.scrollViews.firstMatch
            let top = app.navigationBars.firstMatch.frame.maxY + 8
            let foot = app.buttons["course.next"]
            let bottom = (foot.exists ? foot.frame.minY : app.tabBars.firstMatch.frame.minY) - 8
            for _ in 0..<12 {
                let y = button.frame.midY
                if y >= top && y <= bottom && button.isHittable { break }
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.55))
                let shift = min(max(abs(y-(top+bottom)/2), 70), 200)
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: y < top ? shift : -shift)), withVelocity: .fast, thenHoldForDuration: 0.1)
            }
        } else {
            for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }
}
