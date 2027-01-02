import XCTest

/// Build 53: an even start, sentences built from taught words, reviews before new words,
/// and a schedule that moves on after an assisted or self-judged answer.
@MainActor
final class Pacing53Tests: XCTestCase {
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
        for _ in 0..<6 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private var branches: [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'course.branch.'"))
            .allElementsBoundByIndex.map(\.identifier)
    }

    private func openDueCard() {
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = "drink.drinkable"
        app.launch()
        tap("home.due")
        XCTAssertTrue(app.textFields["cards.recallAnswer"].waitForExistence(timeout: 12))
    }

    func testFirstDayTeachesEightWordsWithSentencesFromTaughtWords() {
        app.launch()
        tap("course.start")
        XCTAssertEqual(app.staticTexts["course.root"].label, "drink")
        let first = branches
        XCTAssertEqual(first.count, 8, first.joined(separator: " "))
        for id in ["basic.i", "basic.this", "basic.is", "basic.yes", "basic.water"] {
            XCTAssertTrue(first.contains("course.branch." + id), id)
        }
        for later in ["basic.ice", "basic.bottle", "basic.glass", "basic.may"] {
            XCTAssertFalse(first.contains("course.branch." + later), later)
        }
        tap("course.branch.basic.yes")
        XCTAssertEqual(app.staticTexts["course.word"].label, "yes")
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "Yes, this is drinking water.")
        tap("course.context.pieces")
        XCTAssertTrue(app.staticTexts["course.context.piece.0"].label.contains("对"))
    }

    func testPhraseMeaningsAreShownDirectlyWhenChosen() {
        app.launch()
        choosePhraseMeanings("直接显示")
        app.terminate(); app.launch()
        tap("course.start")
        tap("course.branch.basic.yes")
        XCTAssertTrue(app.staticTexts["course.context.piece.0"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["course.context.piece.0"].label.contains("对"))
        XCTAssertFalse(app.buttons["course.context.pieces"].exists)
        // The next word shows its phrases as well, without a tap.
        tap("course.next")
        XCTAssertTrue(app.staticTexts["course.context.piece.0"].waitForExistence(timeout: 4))
        app.terminate(); app.launch()
        choosePhraseMeanings("点击显示")
        app.terminate(); app.launch()
        // The lesson opens where it was left, on a word.
        tap("course.start")
        XCTAssertTrue(app.buttons["course.context.pieces"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["course.context.piece.0"].exists)
    }

    private func choosePhraseMeanings(_ choice: String) {
        app.tabBars.buttons["设置"].tap()
        tap("settings.phraseMeanings")
        let option = app.buttons[choice].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 4), choice)
        option.tap()
    }

    func testSecondDayStartsWithYouAndTheArticles() {
        app.launch()
        tap("course.phase.daily")
        tap("course.day.2")
        let second = branches
        XCTAssertEqual(second.count, 12, second.joined(separator: " "))
        for id in ["basic.you", "basic.a", "basic.the", "basic.thanks"] {
            XCTAssertTrue(second.contains("course.branch." + id), id)
        }
        tap("course.branch.basic.the")
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "Is this the box?")
    }

    func testLessonsOpenedBeforeTheUpgradeStayAndLaterOnesFollowTheNewPlan() {
        app.launchEnvironment["WORDROOT_TEST_COURSE30"] = "core52-2"
        app.launch()
        XCTAssertTrue(app.buttons["course.start"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.staticTexts["course.suggestedDay"].label, "第 3 天")
        XCTAssertEqual(app.staticTexts["course.completedCount"].label, "已完成 2 / 100 天")
        // The first lesson still lists the 18 words it taught in build 52.
        tap("course.phase.daily")
        tap("course.day.1")
        XCTAssertTrue(app.staticTexts["course.done"].waitForExistence(timeout: 7))
        XCTAssertTrue(app.staticTexts["本课学过的 18 个用法"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("course.day.3")
        let third = branches
        // Words the kept lessons never taught join the next ones; please was already taught on day 1.
        for id in ["eat.eat", "basic.rice", "basic.this", "basic.you"] {
            XCTAssertTrue(third.contains("course.branch." + id), id + " in " + third.joined(separator: " "))
        }
        XCTAssertFalse(third.contains("course.branch.basic.please"), third.joined(separator: " "))
    }

    func testRightChoiceMovesTheScheduleOnByDays() {
        openDueCard()
        tap("cards.showChoices")
        tap("cards.choice.drink.drinkable")
        let feedback = app.staticTexts["cards.feedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
        XCTAssertTrue(feedback.label.hasPrefix("提示后想起来了") || feedback.label.hasPrefix("选项辨认正确"), feedback.label)
        let next = app.staticTexts["cards.nextDate"].label
        XCTAssertTrue(next.contains("天后"), next)
        XCTAssertFalse(next.contains("分钟"), next)
    }

    func testThinkThenSeeTheAnswerAndJudgeIt() {
        openDueCard()
        XCTAssertFalse(app.staticTexts["cards.revealedAnswer"].exists)
        tap("cards.reveal")
        XCTAssertTrue(app.staticTexts["cards.revealedAnswer"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["cards.revealedAnswer"].label.contains("可饮用"))
        XCTAssertTrue(app.buttons["cards.recallWrong"].exists)
        // The answer on screen survives a relaunch.
        app.terminate()
        app.launch()
        tap("home.due")
        XCTAssertTrue(app.staticTexts["cards.revealedAnswer"].waitForExistence(timeout: 12))
        tap("cards.selfMatched")
        let feedback = app.staticTexts["cards.feedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
        XCTAssertTrue(feedback.label.hasPrefix("已按你的自评记为想对了"), feedback.label)
        XCTAssertTrue(app.staticTexts["cards.nextDate"].label.contains("天后"), app.staticTexts["cards.nextDate"].label)
    }

    func testSelfJudgedWrongComesBackInMinutes() {
        openDueCard()
        tap("cards.reveal")
        tap("cards.recallWrong")
        let feedback = app.staticTexts["cards.feedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
        XCTAssertTrue(feedback.label.hasPrefix("这次没答对"), feedback.label)
        let next = app.staticTexts["cards.nextDate"].label
        XCTAssertTrue(next.contains("分钟"), next)
    }

    func testAnswerWithoutTheParticleIsAccepted() {
        openDueCard()
        let field = app.textFields["cards.recallAnswer"]
        field.tap()
        field.typeText("可饮用")
        tap("cards.recallSubmit")
        let feedback = app.staticTexts["cards.feedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
        XCTAssertTrue(feedback.label.hasPrefix("独立回忆正确"), feedback.label)
    }

    func testDueCardsComeBeforeTheNewLesson() {
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = "drink.drinkable"
        app.launch()
        let due = app.buttons["home.due"], start = app.buttons["course.start"]
        XCTAssertTrue(due.waitForExistence(timeout: 8))
        XCTAssertTrue(start.exists)
        XCTAssertLessThan(due.frame.minY, start.frame.minY)
    }

    func testFirstDayBackOffersReviewsOnly() {
        app.launchEnvironment["WORDROOT_TEST_DUE_WORD"] = "drink.drinkable"
        app.launchEnvironment["WORDROOT_TEST_REVIEW_LOAD"] = "recovery"
        app.launch()
        XCTAssertTrue(app.buttons["home.due"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["home.reviewOnly"].exists)
        XCTAssertFalse(app.buttons["course.start"].exists)
    }

    func testBacklogStopsTheLessonAfterSixNewWords() {
        app.launchEnvironment["WORDROOT_TEST_REVIEW_LOAD"] = "debt"
        app.launch()
        XCTAssertTrue(app.staticTexts["home.lighter"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["home.lighter"].label.contains("6"))
        tap("course.start")
        tap("course.next")
        var studied: [String] = []
        while !app.staticTexts["home.newWordsPaused"].exists && studied.count < 9 {
            XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 5))
            studied.append(app.staticTexts["course.word"].label)
            if app.buttons["course.revealMeaning"].exists { tap("course.revealMeaning") }
            if studied.count == 6 { XCTAssertEqual(app.buttons["course.next"].label, "今天的新词先学到这里") }
            tap("course.next")
            if app.buttons["course.familyRecap.close"].exists { tap("course.familyRecap.close") }
        }
        XCTAssertEqual(studied.count, 6, studied.joined(separator: " "))
        XCTAssertTrue(app.staticTexts["home.newWordsPaused"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["course.start"].exists)
    }
}
