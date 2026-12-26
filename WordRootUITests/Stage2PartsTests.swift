import XCTest

/// The second stage lists one part at a time: the A1–A2 words first, then the B1 and the B2 words.
@MainActor
final class Stage2PartsTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
    }

    func testNewLearnerStartsInTheFirstPartAndCanLookAtTheOthers() {
        app.launch()
        openStage2()
        XCTAssertEqual(element("stage2.completedCount").label, "已完成 0 / 74 课")
        XCTAssertFalse(element("stage2.lesson.75").exists)

        choosePart("B1")
        let lesson = element("stage2.lesson.75")
        XCTAssertTrue(lesson.waitForExistence(timeout: 6))
        XCTAssertTrue(lesson.label.contains("又气又失望"), lesson.label)
        XCTAssertEqual(lesson.value as? String, "")
        XCTAssertEqual(element("stage2.completedCount").label, "已完成 0 / 47 课")
        XCTAssertFalse(element("stage2.lesson.1").exists)
        snapshot("b1")

        choosePart("B2")
        let last = element("stage2.lesson.122")
        XCTAssertTrue(last.waitForExistence(timeout: 6))
        XCTAssertTrue(last.label.contains("批评和指责"), last.label)
        XCTAssertEqual(element("stage2.completedCount").label, "已完成 0 / 44 课")
        XCTAssertFalse(element("stage2.lesson.75").exists)

        choosePart("A1–A2")
        XCTAssertTrue(element("stage2.lesson.1").waitForExistence(timeout: 6))
        XCTAssertEqual(element("stage2.completedCount").label, "已完成 0 / 74 课")
    }

    func testB1LessonOpensWithItsFirstWord() async throws {
        app.launch()
        openStage2()
        choosePart("B1")
        let lesson = element("stage2.lesson.75")
        XCTAssertTrue(lesson.waitForExistence(timeout: 6))
        XCTAssertEqual(lesson.value as? String, "")
        lesson.tap()
        let word = app.staticTexts["stage2.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 8))
        XCTAssertEqual(word.label, "annoy")
        XCTAssertEqual(app.staticTexts["stage2.position"].label, "第 1 个 · 共 12 个")
        XCTAssertTrue(app.staticTexts["stage2.meaning"].exists)
        XCTAssertTrue(app.staticTexts["stage2.example"].exists)
        snapshot("b1-card")
    }

    private func openStage2() {
        let entry = app.buttons["course.stage2"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        for _ in 0..<8 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(element("stage2.lesson.1").waitForExistence(timeout: 8))
    }

    private func choosePart(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let part = app.segmentedControls.buttons[name].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 6), name, file: file, line: line)
        // A phone can drop a tap that lands while the previous choice is still sliding into place.
        let chosen = NSPredicate(format: "isSelected == true")
        for _ in 0..<3 where !part.isSelected {
            part.tap()
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: chosen, object: part)], timeout: 2)
        }
        XCTAssertTrue(part.isSelected, name, file: file, line: line)
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
