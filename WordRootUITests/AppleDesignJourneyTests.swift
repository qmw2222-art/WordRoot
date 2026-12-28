import XCTest

@MainActor
final class AppleDesignJourneyTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testReturningLearnerResumesPleaseAndKeepsPositionAfterRelaunch() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "resume-please"
        app.launch()

        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 3 天")
        XCTAssertTrue(app.staticTexts["course.currentWord"].label.contains("please"))
        attach("课程首页 · 续学 please")

        start.tap()
        let word = app.staticTexts["course.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 8))
        XCTAssertEqual(word.label, "please")
        let revealMeaning = app.buttons["course.revealMeaning"]
        if revealMeaning.exists { revealMeaning.tap() }
        let example = app.staticTexts["course.context.line"]
        XCTAssertTrue(example.waitForExistence(timeout: 5))
        XCTAssertTrue(example.label.localizedCaseInsensitiveContains("please"))
        attach("普通词卡 · please")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.label.localizedCaseInsensitiveContains("please"))

        app.terminate()
        app.launch()
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 3 天")
        XCTAssertTrue(start.label.localizedCaseInsensitiveContains("please"))
        start.tap()
        XCTAssertTrue(word.waitForExistence(timeout: 8))
        XCTAssertEqual(word.label, "please")
    }

    func testMapHistoryAndSettingsHaveReachablePrimaryContent() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "resume-please"
        app.launch()
        XCTAssertTrue(app.staticTexts["course.title"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["course.start"].exists)
        attach("课程首页")

        app.tabBars.buttons["地图"].tap()
        XCTAssertTrue(app.staticTexts["map.title"].waitForExistence(timeout: 8))
        attach("词根地图")
        app.buttons["map.directory"].tap()
        XCTAssertTrue(app.navigationBars["全部词族"].waitForExistence(timeout: 6))
        let filter = app.searchFields.firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 6))
        filter.tap()
        filter.typeText("port")
        let port = app.buttons["directory.family.port"]
        XCTAssertTrue(port.waitForExistence(timeout: 6))
        port.tap()
        XCTAssertTrue(app.navigationBars["全部词族"].waitForNonExistence(timeout: 6))
        let family = app.staticTexts["map.family.headline"]
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "port"), object: family)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 6), .completed)
        XCTAssertTrue(app.descendants(matching: .any)["map.root"].firstMatch.waitForExistence(timeout: 6))
        attach("地图详情 · port 词族")
        let export = app.buttons["catalog.sense.export.goods"]
        XCTAssertTrue(export.waitForExistence(timeout: 6))
        for _ in 0..<8 where !export.isHittable { app.swipeUp() }
        XCTAssertTrue(export.isHittable)
        export.tap()
        XCTAssertTrue(app.staticTexts["word.headword"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["word.headword"].label, "export")
        attach("地图详情 · export 词条")

        app.tabBars.buttons["记录"].tap()
        XCTAssertTrue(app.navigationBars["学习记录"].waitForExistence(timeout: 6))
        attach("学习记录")

        app.tabBars.buttons["设置"].tap()
        let voice = app.staticTexts["settings.voice"]
        XCTAssertTrue(voice.waitForExistence(timeout: 6))
        XCTAssertEqual(voice.label, "Heart · 美式女声")
        attach("设置与发音")
        let version = app.descendants(matching: .any)["settings.version"].firstMatch
        for _ in 0..<4 where !version.exists { app.swipeUp() }
        XCTAssertTrue(version.exists)
        XCTAssertTrue("\(version.label) \(version.value ?? "")".contains("（"), "\(version.label) \(version.value ?? "")")
        attach("设置里的版本号")
    }

    func testListeningPracticeOpensWithQuietIsolatedFixture() {
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = "basic.like"
        app.launch()
        let due = app.buttons["home.due"]
        XCTAssertTrue(due.waitForExistence(timeout: 8))
        due.tap()

        let prompt = app.staticTexts["cards.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        XCTAssertEqual(prompt.label, "听到的词是什么意思？")
        // Meaning recall opens with a free answer; the four choices are a hint the learner asks for.
        let hint = app.buttons["cards.showChoices"]
        XCTAssertTrue(hint.waitForExistence(timeout: 8))
        hint.tap()
        let correct = app.buttons["cards.choice.basic.like"]
        XCTAssertTrue(correct.waitForExistence(timeout: 12))
        correct.tap()
        let feedback = app.staticTexts["cards.feedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 3))
        XCTAssertTrue(feedback.label.contains("like") && feedback.label.contains("像"), feedback.label)
        attach("听音练习反馈 · like 选对")
    }

    func testUnseenFamilyMeaningStaysHiddenUntilReveal() {
        app.launch()
        app.tabBars.buttons["地图"].tap()
        XCTAssertTrue(app.staticTexts["map.title"].waitForExistence(timeout: 8))
        app.buttons["map.directory"].tap()
        XCTAssertTrue(app.navigationBars["全部词族"].waitForExistence(timeout: 6))
        app.buttons["directory.family.drink"].tap()
        XCTAssertTrue(app.buttons["map.family.all"].waitForExistence(timeout: 6))
        app.buttons["map.family.all"].tap()

        let word = app.staticTexts["family.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 8))
        var advances = 0
        while word.label != "drinkable" && advances < 20 {
            let next = app.buttons["family.next"]
            XCTAssertTrue(next.waitForExistence(timeout: 4))
            next.tap()
            advances += 1
        }
        XCTAssertEqual(word.label, "drinkable")
        XCTAssertFalse(app.staticTexts["family.meaning"].exists)
        XCTAssertFalse(app.buttons["family.trySentence"].exists)
        let reveal = app.buttons["family.revealMeaning"]
        XCTAssertTrue(reveal.exists)
        attach("新词显义门控 · 先看构词")
        reveal.tap()
        XCTAssertEqual(app.staticTexts["family.meaning"].label, "可饮用的")
        XCTAssertTrue(app.staticTexts["family.context.line"].label.localizedCaseInsensitiveContains("drinkable"))
        let trySentence = app.buttons["family.trySentence"]
        XCTAssertTrue(trySentence.waitForExistence(timeout: 5))
        attach("地图词族显义门控 · 已看词义")
        for _ in 0..<8 where !trySentence.isHittable { app.swipeUp() }
        XCTAssertTrue(trySentence.isHittable)
        trySentence.tap()
        let transferPrompt = app.staticTexts["transfer.prompt"]
        XCTAssertTrue(transferPrompt.waitForExistence(timeout: 8))
        XCTAssertTrue(transferPrompt.label.localizedCaseInsensitiveContains("drinkable"))
        let draft = app.textFields["transfer.draft"].exists
            ? app.textFields["transfer.draft"]
            : app.textViews["transfer.draft"]
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        attach("地图词族 · 进入自写例句")
    }

    func testCourseLayoutWithDarkAppearanceAndAccessibilityText() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "resume-please"
        app.launchArguments += [
            "-AppleInterfaceStyle", "Dark",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launch()

        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        attach("深色与超大字 · 课程首页")
        if !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.isHittable)
        start.tap()
        let word = app.staticTexts["course.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 8))
        XCTAssertEqual(word.label, "please")
        let next = app.buttons["course.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(word.isHittable)
        XCTAssertGreaterThan(word.frame.minY, app.navigationBars.firstMatch.frame.maxY)
        XCTAssertLessThan(word.frame.maxY, next.frame.minY)
        attach("深色与超大字 · 词卡")
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
