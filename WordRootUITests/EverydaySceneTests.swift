import XCTest

@MainActor
final class EverydaySceneTests: XCTestCase {
    func testIceExampleShowsMatchingScene() {
        let app = openDayOne()
        let ice = app.buttons["course.branch.basic.ice"]
        XCTAssertTrue(ice.waitForExistence(timeout: 8))
        ice.tap()

        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["course.word"].label, "ice")
        XCTAssertEqual(app.staticTexts["course.example"].label, "A glass of cold water with ice, please.")
        let scene = app.images["course.exampleScene"]
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        XCTAssertTrue(scene.label.contains("冰"))
        XCTAssertFalse(app.staticTexts["course.meaning"].exists)
    }

    func testBottleExampleShowsMatchingSceneAndUnillustratedNoDoesNot() {
        let app = openDayOne()
        let bottle = app.buttons["course.branch.basic.bottle"]
        XCTAssertTrue(bottle.waitForExistence(timeout: 8))
        bottle.tap()

        XCTAssertTrue(app.staticTexts["course.word"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["course.word"].label, "bottle")
        XCTAssertEqual(app.staticTexts["course.example"].label, "Is this bottle full?")
        let scene = app.images["course.exampleScene"]
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        XCTAssertTrue(scene.label.contains("瓶"))

        app.buttons["course.back"].tap()
        let no = app.buttons["course.branch.basic.no"]
        XCTAssertTrue(no.waitForExistence(timeout: 5))
        no.tap()
        XCTAssertEqual(app.staticTexts["course.word"].label, "no")
        XCTAssertFalse(app.images["course.exampleScene"].exists)
    }

    private func openDayOne() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        let start = app.buttons["course.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        return app
    }
}
