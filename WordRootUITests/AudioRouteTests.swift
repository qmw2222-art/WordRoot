import XCTest

/// Headphones that are pulled out must not hand the lesson to the phone's loudspeaker.
/// Nothing is typed here, so both tests also run on a phone.
@MainActor
final class AudioRouteTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testPassageStopsWhenHeadphonesArePulledOut() {
        // The app is told of a lost output five seconds into the recording, as the system tells it.
        app.launchEnvironment["WORDROOT_TEST_ROUTE"] = "unplug:5"
        app.launch()
        let play = startFirstPassage()
        // The passage runs for about a minute. It must be over long before that.
        XCTAssertTrue(shows(play, "听全文", within: 14), play.label)
    }

    func testPassageKeepsPlayingWhenHeadphonesArePluggedIn() {
        // A new output three seconds in is no reason to stop, and neither is the passing of time.
        app.launchEnvironment["WORDROOT_TEST_ROUTE"] = "plug:3"
        app.launch()
        let play = startFirstPassage()
        XCTAssertFalse(shows(play, "听全文", within: 9), "the passage stopped")
        play.tap()
        XCTAssertTrue(shows(play, "听全文", within: 4), play.label)
    }

    private func startFirstPassage() -> XCUIElement {
        let entry = app.buttons["course.reading"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        for _ in 0..<8 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        let passage = app.descendants(matching: .any).matching(identifier: "reading.passage.1").firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 8))
        passage.tap()
        let play = app.buttons["reading.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        XCTAssertEqual(play.label, "听全文")
        play.tap()
        XCTAssertTrue(shows(play, "停止", within: 3), play.label)
        return play
    }

    private func shows(_ button: XCUIElement, _ label: String, within seconds: TimeInterval) -> Bool {
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: button)
        return XCTWaiter().wait(for: [reached], timeout: seconds) == .completed
    }
}
