import XCTest

@MainActor
final class EverydaySceneTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // Build 53 moved ice and bottle out of the first lesson; they keep their sentences on their new days.
    func testIceMatchesTheIllustratedSentence() async throws {
        try await usePurchasedCourse()
        let app = openWord("basic.ice", day: 76)
        XCTAssertEqual(app.staticTexts["course.word"].label, "ice")
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "Can I get some ice?")
        XCTAssertEqual(app.staticTexts["course.example"].label, "A glass of cold water with ice, please.")
        let picture = app.images["course.exampleScene"]
        XCTAssertTrue(picture.waitForExistence(timeout: 5))
        XCTAssertTrue(picture.label.contains("冰"))
        XCTAssertFalse(app.images["course.context.scene"].exists)
    }

    func testBottleIllustratesEmptyAndFullInTheirOwnSentences() async throws {
        try await usePurchasedCourse()
        let app = openWord("basic.bottle", day: 89)
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "This bottle is empty.")
        XCTAssertTrue(app.images["course.context.scene"].label.contains("空"))
        XCTAssertEqual(app.staticTexts["course.example"].label, "Is this bottle full?")
        XCTAssertTrue(app.images["course.exampleScene"].label.contains("接近瓶口"))
        attach(app, "bottle")
    }

    func testUnillustratedNegativeDoesNotShowIceOrWater() {
        let app = openWord("basic.no", day: 4)
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "No rice, thanks.")
        XCTAssertFalse(app.images["course.context.scene"].exists)
        XCTAssertFalse(app.images["course.exampleScene"].exists)
    }

    func testRequestWaterKeepsOneSentenceAndItsPhraseButton() {
        let app = openWord("basic.can", day: 5)
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "Can I have some water?")
        XCTAssertTrue(app.images["course.context.scene"].label.contains("递来一杯水"))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Can I have some water?")).count, 1)
        XCTAssertTrue(app.buttons["course.context.pieces"].exists)
        XCTAssertFalse(app.images["course.exampleScene"].exists)
        attach(app, "can")
    }

    func testSecondDayShowsHelpingWithTheBox() {
        let app = openWord("help.help", day: 2)
        XCTAssertEqual(app.staticTexts["course.context.line"].label, "I help you.")
        XCTAssertTrue(app.images["course.context.scene"].label.contains("抬起一个箱子"))
        XCTAssertFalse(app.images["course.exampleScene"].exists)
        attach(app, "help")
    }

    private func openWord(_ id: String, day: Int = 1) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            // Rows far down a lesson list are created as the list scrolls.
            if !id.hasPrefix("course.day.") { XCTAssertTrue(button.waitForExistence(timeout: 8), id) }
            for _ in 0..<16 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable, id)
            button.tap()
        }
        if day == 1 { tap("course.start") }
        else { tap("course.phase." + (day <= 40 ? "daily" : day <= 75 ? "travel" : "other")); tap("course.day.\(day)") }
        tap("course.branch." + id)
        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 5))
        return app
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
