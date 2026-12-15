import XCTest

/// A word card shows the word, its sound, its meaning and its sentence without scrolling.
@MainActor
final class OneScreenWordTests: XCTestCase {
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
        XCTAssertTrue(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    /// The element that reaches furthest down the screen, with a name a person can find on the page.
    private func lowest(in element: XCUIElementSnapshot) -> (edge: CGFloat, name: String) {
        let name = element.identifier.isEmpty ? element.label : element.identifier
        let own = (edge: element.frame.isEmpty || name.isEmpty ? 0 : element.frame.maxY, name: name)
        return element.children.map(lowest).reduce(own) { $0.edge >= $1.edge ? $0 : $1 }
    }

    /// Everything in the lesson's scroll view ends above the pinned controls.
    private func assertCardFits(file: StaticString = #filePath, line: UInt = #line) throws {
        let word = app.staticTexts["course.word"]
        XCTAssertTrue(word.waitForExistence(timeout: 8), file: file, line: line)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "一屏-" + word.label
        shot.lifetime = .keepAlways
        add(shot)
        // A card that has just been revealed is still moving into place; measure it once it rests.
        var overflow: CGFloat = 0
        var lowestName = ""
        for _ in 0..<3 {
            let lesson = try app.scrollViews.firstMatch.snapshot()
            let bottom = lesson.children.map(lowest).max { $0.edge < $1.edge } ?? (edge: 0, name: "")
            overflow = bottom.edge - lesson.frame.maxY
            lowestName = bottom.name
            if overflow <= 1 { break }
            usleep(400_000)
        }
        XCTAssertLessThanOrEqual(overflow, 1, "\(word.label) 超出一屏 \(Int(overflow)) 点，最靠下的是 \(lowestName)",
                                 file: file, line: line)
    }

    func testEveryFirstDayWordFitsWithoutScrolling() throws {
        app.launch()
        tap("course.start")
        tap("course.next")
        for index in 1...8 {
            try assertCardFits()
            if app.buttons["course.revealMeaning"].exists {
                tap("course.revealMeaning")
                try assertCardFits()
            }
            guard index < 8 else { break }
            tap("course.next")
            if app.buttons["course.familyRecap.close"].exists { tap("course.familyRecap.close") }
        }
    }

    func testWordWithPartsAndItsSentenceFitsWithoutScrolling() throws {
        app.launchEnvironment["WORDROOT_TEST_LEGACY_DAY"] = "port-start-v24"
        app.launch()
        tap("course.start")
        tap("course.branch.sense.import.goods")
        XCTAssertEqual(app.staticTexts["course.word"].label, "import")
        try assertCardFits()
    }

    /// The fullest list and the fullest card are held to one screen on Pro Max phones, the size they were laid out for.
    private static let largestPhoneHeight: CGFloat = 932
    private static let largestPhoneNote = "只要求在 Pro Max 大小的屏幕上不用滑动"

    /// Opens a later lesson from the home screen's list of days, with the whole course unlocked.
    private func openUnlockedDay(_ number: Int, file: StaticString = #filePath, line: UInt = #line) {
        app.launchEnvironment["WORDROOT_GRANT_PERSONAL_LIFETIME"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["course.title"].waitForExistence(timeout: 20), file: file, line: line)
        let phase = app.buttons[number <= 40 ? "course.phase.daily" : number <= 75 ? "course.phase.travel" : "course.phase.other"]
        for _ in 0..<16 where !phase.isHittable { app.swipeUp() }
        XCTAssertTrue(phase.isHittable, "课程阶段入口", file: file, line: line)
        phase.tap()
        // The list of days is lazy: a row exists only once the list has been scrolled to it.
        let row = app.buttons["course.day.\(number)"]
        for _ in 0..<12 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable, "第 \(number) 天", file: file, line: line)
        row.tap()
    }

    /// Every entry of a word list is on the lesson page, above whatever ends the page.
    private func assertListFits(_ prefix: String, endedBy id: String,
                                file: StaticString = #filePath, line: UInt = #line) -> Int {
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8), prefix, file: file, line: line)
        let page = app.scrollViews.firstMatch.frame
        let end = app.buttons[id]
        let floor = end.exists ? min(page.maxY, end.frame.minY) : page.maxY
        let entries = rows.allElementsBoundByIndex
        for entry in entries {
            XCTAssertTrue(entry.isHittable, entry.identifier, file: file, line: line)
            XCTAssertGreaterThanOrEqual(entry.frame.minY, page.minY - 1, entry.identifier, file: file, line: line)
            XCTAssertLessThanOrEqual(entry.frame.maxY, floor + 1, entry.identifier, file: file, line: line)
        }
        return entries.count
    }

    /// Day 65 lists twenty-one uses in two columns, the most of any lesson in the current course and
    /// the list with the least room to spare; a longer list would be laid out in three columns.
    /// All of them show at once when the lesson opens and again in its recap.
    func testFullestLessonListsEveryUseOnTheLargestPhones() throws {
        openUnlockedDay(65)
        try XCTSkipUnless(app.windows.firstMatch.frame.height >= Self.largestPhoneHeight, Self.largestPhoneNote)
        XCTAssertTrue(app.buttons["course.next"].waitForExistence(timeout: 8))
        let count = assertListFits("course.branch.", endedBy: "course.next")
        XCTAssertGreaterThan(count, 18)
        tap("course.next")
        for _ in 0..<count {
            if app.buttons["course.revealMeaning"].exists { tap("course.revealMeaning") }
            tap("course.next")
            if app.buttons["course.familyRecap.close"].exists { tap("course.familyRecap.close") }
        }
        XCTAssertEqual(assertListFits("course.recap.word.", endedBy: "course.recapCards"), count)
    }

    /// Day 83 opens with the fullest card of the course: three word parts, the lesson's sentence
    /// with a link and its phrase-by-phrase switch, and the word's own example.
    func testFullestCardFitsOnTheLargestPhones() throws {
        openUnlockedDay(83)
        try XCTSkipUnless(app.windows.firstMatch.frame.height >= Self.largestPhoneHeight, Self.largestPhoneNote)
        tap("course.next")
        XCTAssertEqual(app.staticTexts["course.word"].label, "subscription")
        try assertCardFits()
    }
}
