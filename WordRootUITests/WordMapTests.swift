import XCTest

@MainActor
final class WordMapTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launch()
    }

    func testPortBranchesContinueThroughRelatedWords() {
        selectFamily("port")
        let formations = [
            "sense.import.goods": "im（向内）+ port（携带）= 进口",
            "sense.export.goods": "ex（向外）+ port（携带）= 出口",
            "sense.transport.carry": "trans（穿过）+ port（运输）= 运输",
            "sense.portable.easy-carry": "port（携带）+ -able（能……的）→ 能够携带的 = 便携的"
        ]
        for (word, formation) in formations {
            XCTAssertTrue(app.buttons["branch." + word].label.contains(formation))
        }
        attach("port 词根地图")

        tap("branch.sense.export.goods")
        assertWord("export")
        XCTAssertTrue(app.staticTexts["word.meaning"].label.contains("出口"))
        XCTAssertEqual(app.staticTexts["word.formation"].label, formations["sense.export.goods"])
        XCTAssertTrue(app.staticTexts["word.example"].label.contains("export apples"))
        XCTAssertTrue(app.staticTexts["word.translation"].label.contains("苹果"))
        tap("word.audio.word")
        tap("word.audio.example")
        let speechStarted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "朗读中"),
            object: app.buttons["word.audio.example"]
        )
        XCTAssertEqual(XCTWaiter.wait(for: [speechStarted], timeout: 4), .completed)
        attach("export 词条")
        tap("related.port.exporter")
        assertWord("exporter")
        tap("related.port.importer")
        assertWord("importer")
        navigateBack()
        assertWord("exporter")
        tap("word.returnToFamily")

        tap("branch.sense.portable.easy-carry")
        assertWord("portable")
        XCTAssertEqual(app.staticTexts["word.formation"].label, formations["sense.portable.easy-carry"])
        tap("related.port.portability")
        assertWord("portability")
        tap("related.sense.transport.carry")
        assertWord("transport")
        tap("related.port.transportation")
        assertWord("transportation")
    }

    func testStandaloneBasicWordCanBeResumedFromMapAfterRelaunch() {
        app.tabBars.buttons["地图"].tap()
        let search = app.textFields["map.search"]
        search.tap()
        search.typeText("bag")
        tap("search.basic.bag")
        XCTAssertEqual(app.staticTexts["word.word"].label, "bag")

        app.terminate()
        app.launch()
        app.tabBars.buttons["地图"].tap()
        tap("map.resume")
        XCTAssertEqual(app.staticTexts["word.word"].label, "bag")
    }

    func testSearchAndAnotherFamilyUseTheSameDetails() async throws {
        selectFamily("form")
        tap("branch.form.transform")
        assertWord("transform")
        tap("related.form.transformation")
        assertWord("transformation")
        tap("word.returnToFamily")

        let search = app.textFields["map.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        search.typeText("portable")
        tap("search.sense.portable.easy-carry")
        assertWord("portable")
        navigateBack()
        XCTAssertTrue(app.buttons["search.sense.portable.easy-carry"].waitForExistence(timeout: 4))
        tap("清空搜索")

        search.tap()
        search.typeText("zzqwordroot")
        XCTAssertTrue(app.descendants(matching: .any)["search.empty"].firstMatch.waitForExistence(timeout: 4))
        tap("清空搜索")

        search.tap()
        search.typeText("出口商")
        tap("search.port.exporter")
        assertWord("exporter")
        tap("related.port.importer")
        assertWord("importer")
    }

    func testFullCatalogIsBrowsableWithFullAccess() async throws {
        app.tabBars.buttons["地图"].tap()
        let search = app.textFields["map.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("vers")
        tap("search.family.vers")
        tap("branch.vers.reverse.0")
        assertWord("reverse")
        tap("related.vers.reversal.extra2")
        assertWord("reversal")
    }

    func testWordPracticePersistsAnAnswer() {
        selectFamily("port")
        tap("branch.sense.export.goods")
        tap("word.practice")
        XCTAssertFalse(app.textFields.firstMatch.exists)
        tap("cards.mode.meaning")
        tap("cards.showChoices")
        let correct = app.buttons["cards.choice.sense.export.goods"]
        XCTAssertTrue(correct.waitForExistence(timeout: 4)); correct.tap()
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("出口"))
        app.terminate()
        app.launch()
        app.tabBars.buttons["记录"].tap()
        let result = app.staticTexts["history.result.sense.export.goods"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 4))
        XCTAssertTrue(result.label.contains("选对"))
        XCTAssertTrue(app.staticTexts["history.word.sense.export.goods"].firstMatch.label.contains("出口"))
    }

    func testBeginnerCanStartQuietlyAndResumeTheActualWord() {
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertEqual(start.label, "跟我学第一课")
        let sound = app.buttons["course.autoVoice"]
        XCTAssertTrue(sound.exists)
        sound.tap()
        tap("course.start")
        XCTAssertTrue(app.staticTexts["course.guide"].label.contains("运"))
        XCTAssertEqual(app.buttons["course.demo"].value as? String, "可播放")
        app.terminate()
        app.launch()
        XCTAssertEqual(start.label, "跟我学第一课")
        tap("course.start")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "import")
        XCTAssertTrue(app.staticTexts["course.coach.word"].label.contains("运进来"))
        XCTAssertEqual(app.buttons["course.demo"].value as? String, "可播放")
        tap("course.demo")
        let speaking = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "带读中"), object: app.buttons["course.demo"])
        XCTAssertEqual(XCTWaiter.wait(for: [speaking], timeout: 5), .completed)
        tap("course.demo")
        tap("course.next")
        app.terminate()
        app.launch()
        XCTAssertEqual(start.label, "继续学 export（出口）")
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "export")
        XCTAssertEqual(app.buttons["course.demo"].value as? String, "可播放")
    }

    func testReturningBeginnerCanRestartAndFinishForToday() {
        tap("course.start")
        tap("course.branch.sense.portable.easy-carry")
        tap("course.next")
        app.terminate()
        app.launch()
        XCTAssertEqual(app.buttons["course.start"].label, "继续学 exporter（出口商）")
        tap("course.restart")
        XCTAssertEqual(app.staticTexts["course.root"].label, "port")
        tap("course.next")
        finishCurrentDay()
        tap("course.talk")
        XCTAssertTrue(app.staticTexts["talk.goal"].exists)
        navigateBack()
        tap("course.rest")
        XCTAssertEqual(app.buttons["course.start"].label, "跟我学第 2 天")
        app.terminate()
        app.launch()
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 2 天")
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.root"].label, "help")
        XCTAssertEqual(app.buttons["course.demo"].value as? String, "带读中")
    }

    func testCourseStartsAtDayOneAndResumesAfterRelaunch() {
        XCTAssertTrue(app.staticTexts["course.title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 1 天")
        XCTAssertEqual(app.staticTexts["course.completedCount"].label, "已完成 0 / 100 天")
        XCTAssertTrue(app.buttons["course.start"].label.contains("跟我学第一课"))
        attach("第一次打开 · 从 port 开始")
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.root"].label, "port")
        XCTAssertTrue(app.staticTexts["course.guide"].label.contains("port"))
        XCTAssertEqual(app.buttons["course.demo"].value as? String, "带读中")
        for id in ["sense.import.goods", "sense.export.goods", "sense.transport.carry", "sense.portable.easy-carry"] {
            XCTAssertTrue(app.buttons["course.branch." + id].exists)
        }
        attach("同一个 port 的四种去向")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "import")
        XCTAssertEqual(app.staticTexts["course.formation"].label, "im（向内）+ port（携带）= 进口")
        XCTAssertTrue(app.buttons["course.audio.word"].exists)
        tap("course.context.audio")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        attach("import 的拆词和例句")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "export")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].label.contains("继续学 export"))
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.word"].label, "export")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "transport")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "portable")
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "exporter")
        finishCurrentDay()
        tap("course.talk")
        tap("talk.listen")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        navigateBack()
        finishCurrentDay()
        XCTAssertEqual(app.staticTexts["course.done"].label, "第 1 天学完了")
        XCTAssertTrue(app.staticTexts["course.tomorrow"].label.contains("help"))
        XCTAssertTrue(app.buttons["course.rest"].exists)
        tap("course.followingDay")
        XCTAssertTrue(app.navigationBars["第 2 天"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["course.root"].label, "help")
        app.terminate()
        app.launch()
        XCTAssertEqual(app.staticTexts["course.completedCount"].label, "已完成 1 / 100 天")
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 2 天")
        XCTAssertEqual(app.staticTexts["course.learnedSenses"].label.replacingOccurrences(of: ",", with: ""), "已学 17 / 1330 个词")
    }

    func testCourseStagesAndLinkToWordMap() async throws {
        tap("course.phase.travel")
        tap("course.day.42")
        XCTAssertEqual(app.staticTexts["course.root"].label, "port")
        tap("course.branch.sense.portable.easy-carry")
        tap("course.related.sense.portable.easy-carry")
        assertWord("portable")
        tap("related.port.portability")
        assertWord("portability")
        app.tabBars.buttons["课程"].tap()
        XCTAssertEqual(app.staticTexts["course.word"].label, "portable")
        navigateBack()
        navigateBack()
        tap("course.phase.other")
        tap("course.day.76")
        XCTAssertEqual(app.staticTexts["course.root"].label, "act")
    }

    func testLastDayReturnsToPlan() async throws {
        tap("course.phase.other")
        let lastDay = app.buttons["course.day.100"]
        for _ in 0..<16 where !lastDay.isHittable { app.swipeUp() }
        tap("course.day.100")
        XCTAssertEqual(app.staticTexts["course.root"].label, "port")
        tap("course.branch.port.portability")
        XCTAssertEqual(app.staticTexts["course.word"].label, "portability")
        finishCurrentDay()
        XCTAssertTrue(app.buttons["course.followingDay"].label.contains("回到课程路线"))
        tap("course.followingDay")
        XCTAssertTrue(app.staticTexts["course.title"].exists)
        XCTAssertEqual(app.staticTexts["course.completedCount"].label, "已完成 1 / 100 天")
    }

    func testVoiceCanBeAuditionedAndStopped() {
        app.tabBars.buttons["设置"].tap()
        let voice = app.staticTexts["settings.voice"]
        XCTAssertTrue(voice.waitForExistence(timeout: 4))
        XCTAssertEqual(voice.label, "Heart · 美式女声")
        XCTAssertFalse(app.buttons["settings.voice"].exists)
        app.terminate(); app.launch(); app.tabBars.buttons["设置"].tap()
        XCTAssertEqual(voice.label, "Heart · 美式女声")
        let sample = app.buttons["settings.voice.audition"]
        tap("settings.voice.audition")
        let started = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "朗读中"), object: sample)
        XCTAssertEqual(XCTWaiter.wait(for: [started], timeout: 4), .completed)
        attach("主讲音色试听")
        sample.tap()
        XCTAssertEqual(sample.label, "试听声音")
    }

    func testAnotherVoiceCanBeChosenAndIsKept() {
        app.tabBars.buttons["设置"].tap()
        let voice = app.staticTexts["settings.voice"]
        XCTAssertTrue(voice.waitForExistence(timeout: 4))
        XCTAssertEqual(voice.label, "Heart · 美式女声")
        for label in ["Michael · 美式男声", "Bella · 美式女声"] {
            tap("settings.voice.choice")
            let option = app.buttons[label]
            XCTAssertTrue(option.waitForExistence(timeout: 4), label)
            option.tap()
            XCTAssertEqual(voice.label, label)
            let sample = app.buttons["settings.voice.audition"]
            tap("settings.voice.audition")
            let started = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "朗读中"), object: sample)
            XCTAssertEqual(XCTWaiter.wait(for: [started], timeout: 4), .completed, label)
            // Choosing again stops the sample: the next one must not start in the voice before.
            tap("settings.voice.choice")
            let heart = app.buttons["Heart · 美式女声"]
            XCTAssertTrue(heart.waitForExistence(timeout: 4))
            heart.tap()
            XCTAssertEqual(sample.label, "试听声音")
        }
        tap("settings.voice.choice")
        app.buttons["Michael · 美式男声"].tap()
        attach("选了另一个声音")
        app.terminate(); app.launch(); app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(voice.waitForExistence(timeout: 4))
        XCTAssertEqual(voice.label, "Michael · 美式男声")
        app.buttons["录音说明"].tap()
        // The row reads its title and value as one label.
        let reader = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "英文朗读、Michael")).firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["settings.voice.madeHow"].exists)
        XCTAssertTrue(app.staticTexts["settings.voice.heartNote"].exists)
    }

    private func selectFamily(_ root: String) {
        app.tabBars.buttons["地图"].tap()
        XCTAssertTrue(app.staticTexts["map.title"].waitForExistence(timeout: 8))
        tap("map.directory")
        tap("directory.family." + root)
        XCTAssertTrue(app.navigationBars["全部词族"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["map.root"].firstMatch.waitForExistence(timeout: 4))
    }

    private func assertWord(_ word: String) {
        let headword = app.staticTexts["word.headword"]
        XCTAssertTrue(headword.waitForExistence(timeout: 4))
        XCTAssertEqual(headword.label, word)
        XCTAssertFalse(app.staticTexts["word.meaning"].label.isEmpty)
        XCTAssertFalse(app.staticTexts["word.formation"].label.isEmpty)
        XCTAssertFalse(app.staticTexts["word.explanation"].label.isEmpty)
        XCTAssertFalse(app.staticTexts["word.example"].label.isEmpty)
        XCTAssertFalse(app.staticTexts["word.translation"].label.isEmpty)
        XCTAssertTrue(app.buttons["word.audio.word"].exists)
        XCTAssertTrue(app.buttons["word.audio.example"].exists)
    }

    private func tap(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        // Meaning recall opens with a free answer; the four choices are a hint the learner asks for.
        if identifier.hasPrefix("cards.choice."), !app.buttons[identifier].exists, app.buttons["cards.showChoices"].waitForExistence(timeout: 6) {
            app.buttons["cards.showChoices"].tap()
        }
        let button = app.buttons[identifier].firstMatch
        if identifier.hasPrefix("course.related.") {
            // The link is pinned under the word card; wait for the card instead of swiping for it.
            XCTAssertTrue(button.waitForExistence(timeout: 6), identifier, file: file, line: line)
        }
        for _ in 0..<12 where !button.isHittable {
            if button.exists && button.frame.midY < app.frame.midY {
                app.swipeDown()
            } else {
                app.swipeUp()
            }
        }
        XCTAssertTrue(button.isHittable, identifier, file: file, line: line)
        button.tap()
    }

    private func finishCurrentDay(file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<35 {
            if app.buttons["course.familyRecap.close"].exists { tap("course.familyRecap.close", file: file, line: line) }
            if app.staticTexts["course.done"].exists { return }
            if app.buttons["course.revealMeaning"].exists {
                XCTAssertFalse(app.buttons["course.next"].exists, "An unseen word must give the learner time to guess", file: file, line: line)
                tap("course.revealMeaning", file: file, line: line)
            }
            tap("course.next", file: file, line: line)
        }
        XCTFail("The lesson never reached its summary", file: file, line: line)
    }

    private func navigateBack() {
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.isHittable)
        back.tap()
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
