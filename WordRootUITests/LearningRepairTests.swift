import XCTest

@MainActor
final class LearningRepairTests: XCTestCase {
    private let app = XCUIApplication()
    private let port = ["sense.import.goods", "sense.export.goods", "sense.transport.carry",
                        "sense.portable.easy-carry", "port.exporter", "port.importer",
                        "port.transportation", "port.portability"]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        // A derived word asks the learner to work out its meaning before moving on.
        if ["course.next", "course.practiceFamily"].contains(id), app.buttons["course.revealMeaning"].exists {
            app.buttons["course.revealMeaning"].tap()
        }
        if id.hasPrefix("cards.choice.") && !app.buttons[id].exists { tap("cards.showChoices", file: file, line: line) }
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id, file: file, line: line)
        for _ in 0..<7 where !button.isHittable { app.swipeUp() }
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private func summary(_ count: Int, file: StaticString = #filePath, line: UInt = #line) {
        let total = app.staticTexts["course.learnedSenses"]
        XCTAssertTrue(total.waitForExistence(timeout: 7), file: file, line: line)
        XCTAssertTrue(total.label.replacingOccurrences(of: ",", with: "").contains("已学 \(count) / 1330"), total.label, file: file, line: line)
        XCTAssertTrue(app.staticTexts["course.completedCount"].label.contains("0 / 100"), file: file, line: line)
    }

    func testMapAndCourseCountTheSameUseOnlyOnce() {
        app.launch()
        summary(0)
        app.tabBars.buttons["地图"].tap()
        tap("map.family.all")
        for _ in port { tap("family.next") }
        XCTAssertTrue(app.staticTexts["family.done"].exists)
        app.tabBars.buttons["课程"].tap()
        summary(8)
        XCTAssertTrue(app.buttons["home.due"].exists)
        tap("course.start")
        tap("course.next")
        tap("course.next")
        app.terminate()
        app.launch()
        summary(8)
    }

    func testFamilyRoundResumesAfterCloseAndRelaunchWithItsRetry() {
        app.launchArguments += ["-wordroot.familyStudy.family.port", "finished"]
        app.launch()
        openFamilyCards()
        for (i, id) in port.prefix(2).enumerated() {
            tap("cards.choice." + id)
            XCTAssertTrue(app.staticTexts["第 \(i + 2) 张 · 共 8 张"].waitForExistence(timeout: 5))
        }
        tap("cards.skip")
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("transport"))
        let retryDate = app.staticTexts["cards.nextDate"].label
        tap("cards.dismiss") // Leave after answering, before tapping Next.
        tap("family.recapCards")
        XCTAssertTrue(app.staticTexts["第 4 张 · 共 9 张"].waitForExistence(timeout: 5))
        tap("cards.choice." + port[3])
        app.terminate()
        app.launch()
        openFamilyCards()
        let remaining = [port[4], port[2], port[5], port[6], port[7]]
        XCTAssertTrue(app.staticTexts["第 5 张 · 共 9 张"].waitForExistence(timeout: 5))
        for (i, id) in remaining.enumerated() {
            XCTAssertTrue(app.staticTexts["第 \(i + 5) 张 · 共 9 张"].waitForExistence(timeout: 5))
            tap("cards.choice." + id)
            if id == port[2] { XCTAssertEqual(app.staticTexts["cards.nextDate"].label, retryDate) }
        }
        XCTAssertTrue(app.staticTexts["这一轮练完了"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["看过提示或选项后答对 7 个。"].exists)
        XCTAssertEqual(app.staticTexts["cards.round.missed"].label, "首次没答对 1 个。")
        tap("cards.close")
        tap("family.recapCards")
        XCTAssertTrue(app.staticTexts["第 1 张 · 共 8 张"].waitForExistence(timeout: 5))
    }

    func testCorrectFeedbackCanBeHeldAndManualContinueAdvancesOnlyOnce() {
        app.launchArguments += ["-wordroot.familyStudy.family.port", "finished"]
        app.launch()
        openFamilyCards()
        tap("cards.choice." + port[0])
        app.buttons["cards.hold"].tap()
        tap("cards.answer.audio.word")
        let second = app.staticTexts["第 2 张 · 共 8 张"]
        let rushing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: second)
        rushing.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [rushing], timeout: 2), .completed)
        XCTAssertTrue(app.staticTexts["cards.feedback"].label.contains("进口"))
        tap("cards.next")
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        tap("cards.showChoices")
        XCTAssertTrue(app.buttons["cards.choice." + port[1]].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["cards.next"].exists)
    }

    private func openFamilyCards() {
        tap("course.start")
        tap("course.family.all")
        tap("family.recapCards")
    }

    func testDayOneTeachesBothSidesOfPort() {
        app.launch()
        tap("course.start")
        let guide = app.staticTexts["course.guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 6))
        XCTAssertTrue(guide.label.contains("ex-") && guide.label.contains("出口"), guide.label)
        // The two sides are the directions: im- brings goods in, ex- sends them out.
        XCTAssertTrue(guide.label.contains("im-") && guide.label.contains("进口"), guide.label)
        XCTAssertFalse(guide.label.contains("看开头就知道"), guide.label)
    }
}
