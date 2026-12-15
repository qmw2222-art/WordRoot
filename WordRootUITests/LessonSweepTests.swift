import XCTest

/// Walks whole lessons and checks that nothing in them needs scrolling: the list of uses a lesson
/// opens with, every word card, and the list in the recap.
///
/// A pass over the whole course takes more than half an hour, so it runs only when asked for:
/// set TEST_RUNNER_SWEEP_DAYS to the days to walk, for example "1-100" or "33,65,83".
/// Each page prints one line starting with "SWEEP" that tells how much room it has left, so the
/// tightest pages can be sorted out afterwards. A card with less than 40 points to spare keeps a
/// screenshot. Pages are read from one snapshot each, which keeps a lesson to about twenty seconds.
@MainActor
final class LessonSweepTests: XCTestCase {
    private var app = XCUIApplication()

    func testEveryPageOfTheChosenDaysFitsOneScreen() throws {
        let days = Self.days(from: ProcessInfo.processInfo.environment["SWEEP_DAYS"] ?? "")
        try XCTSkipIf(days.isEmpty, "设置 TEST_RUNNER_SWEEP_DAYS（例如 1-100 或 33,65,83）后才逐课检查")
        continueAfterFailure = true
        for day in days { sweep(day) }
    }

    /// "1-3,65" names days 1, 2, 3 and 65.
    private static func days(from text: String) -> [Int] {
        text.split(separator: ",").flatMap { part -> [Int] in
            let bounds = part.split(separator: "-").compactMap { Int($0) }
            guard let first = bounds.first, let last = bounds.last, first <= last else { return [] }
            return Array(first...last)
        }
    }

    // MARK: Reading a snapshot

    private func find(_ root: XCUIElementSnapshot, _ match: (XCUIElementSnapshot) -> Bool) -> XCUIElementSnapshot? {
        if match(root) { return root }
        for child in root.children {
            if let found = find(child, match) { return found }
        }
        return nil
    }

    private func count(_ root: XCUIElementSnapshot, prefix: String) -> Int {
        (root.identifier.hasPrefix(prefix) ? 1 : 0) + root.children.map { count($0, prefix: prefix) }.reduce(0, +)
    }

    /// The named element that reaches furthest down. The scroll view's own scroll bar always
    /// reaches its bottom edge and is not content.
    private func lowest(in element: XCUIElementSnapshot) -> (edge: CGFloat, name: String) {
        let name = element.identifier.isEmpty ? element.label : element.identifier
        let counts = !element.frame.isEmpty && !name.isEmpty && !isScrollBar(element)
        let own = (edge: counts ? element.frame.maxY : 0, name: name)
        return element.children.map(lowest).reduce(own) { $0.edge >= $1.edge ? $0 : $1 }
    }

    private func isScrollBar(_ element: XCUIElementSnapshot) -> Bool {
        element.label.contains("滚动条") || element.label.lowercased().contains("scroll bar")
    }

    /// The scroll bar's own account of the page, such as "垂直滚动条, 1页": more than one page means it scrolls.
    private func scrollBar(in element: XCUIElementSnapshot) -> String {
        if isScrollBar(element) { return element.label }
        return element.children.map(scrollBar).first { !$0.isEmpty } ?? ""
    }

    private func edges(_ root: XCUIElementSnapshot, prefix: String) -> (top: CGFloat, bottom: CGFloat) {
        let own: (top: CGFloat, bottom: CGFloat) = root.identifier.hasPrefix(prefix)
            ? (root.frame.minY, root.frame.maxY) : (.greatestFiniteMagnitude, 0)
        return root.children.map { edges($0, prefix: prefix) }.reduce(own) { (min($0.top, $1.top), max($0.bottom, $1.bottom)) }
    }

    /// Everything a card shows. Two senses of one word in a row are two cards.
    private func text(in element: XCUIElementSnapshot) -> String {
        ([element.label] + element.children.map(text)).filter { !$0.isEmpty }.joined(separator: "|")
    }

    /// What a card is made of: word parts, the lesson's sentence, links to its other words,
    /// the phrase-by-phrase switch and the word's own example.
    private func shape(of card: XCUIElementSnapshot) -> String {
        let links = count(card, prefix: "course.context.")
            - ["line", "audio", "scene", "piece"].map { count(card, prefix: "course.context." + $0) }.reduce(0, +)
        return "p\(count(card, prefix: "course.part."))c\(count(card, prefix: "course.context.line"))l\(links)"
            + "t\(count(card, prefix: "course.context.pieces"))e\(count(card, prefix: "course.example"))"
    }

    // MARK: Moving through a lesson

    private func press(_ element: XCUIElementSnapshot) {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: element.frame.midX, dy: element.frame.midY)).tap()
    }

    private func reach(_ id: String, swipes: Int) -> Bool {
        let button = app.buttons[id].firstMatch
        for _ in 0..<swipes where !button.isHittable { app.swipeUp() }
        guard button.isHittable else { return false }
        button.tap()
        return true
    }

    /// Opens a day in a fresh store of its own, with the whole course unlocked and the guide silent.
    private func open(_ day: Int) -> Bool {
        app.terminate()
        app = XCUIApplication()
        app.launchEnvironment["WORDROOT_UI_TEST_RUN"] = UUID().uuidString
        app.launchEnvironment["WORDROOT_GRANT_PERSONAL_LIFETIME"] = "1"
        app.launchArguments = ["-wordroot.course.autoGuide", "NO"]
        app.launch()
        guard app.staticTexts["course.title"].waitForExistence(timeout: 20) else { return false }
        if day == 1 { return reach("course.start", swipes: 16) }
        // The list of days is lazy: a row exists only once the list has been scrolled to it.
        let phase = day <= 40 ? "daily" : day <= 75 ? "travel" : "other"
        return reach("course.phase." + phase, swipes: 16) && reach("course.day.\(day)", swipes: 12)
    }

    // MARK: Checks

    /// A list of uses ends above the page's end, or above the control that follows the list.
    private func checkList(_ page: XCUIElementSnapshot, day: Int, name: String, prefix: String, endedBy id: String) {
        let list = edges(page, prefix: prefix)
        let view = find(page, { $0.elementType == .scrollView })?.frame ?? .zero
        let end = find(page, { $0.identifier == id })?.frame.minY ?? view.maxY
        let over = Int((list.bottom - min(view.maxY, end)).rounded())
        print("SWEEP day=\(day) \(name) count=\(count(page, prefix: prefix)) over=\(over) bar=\(scrollBar(in: page))")
        XCTAssertLessThanOrEqual(over, 1, "第 \(day) 天的\(name == "overview" ? "开课词表" : "小结词表")超出一屏 \(over) 点")
    }

    /// How far the card's lowest element runs past the lesson's scroll view. A card that has just
    /// changed is still moving into place, so an overflow is measured again once it rests.
    private func overflow(of card: XCUIElementSnapshot) -> (points: Int, lowest: String, card: XCUIElementSnapshot) {
        var current = card
        var result = (points: 0, lowest: "")
        for attempt in 0..<3 {
            let bottom = current.children.map(lowest).max { $0.edge < $1.edge } ?? (edge: 0, name: "")
            result = (Int((bottom.edge - current.frame.maxY).rounded()), bottom.name)
            guard result.points > 1, attempt < 2 else { break }
            usleep(400_000)
            guard let again = try? app.snapshot(), let lesson = find(again, { $0.elementType == .scrollView }) else { break }
            current = lesson
        }
        return (result.points, result.lowest, current)
    }

    private func checkCard(_ lesson: XCUIElementSnapshot, day: Int, word: String, hidden: Bool) {
        let measured = overflow(of: lesson)
        print("SWEEP day=\(day) word=\(word) state=\(hidden ? "hidden" : "full") overflow=\(measured.points)"
              + " shape=\(shape(of: measured.card)) lowest=\(measured.lowest) bar=\(scrollBar(in: measured.card))")
        if measured.points > -40 {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = (measured.points > 1 ? "超出" : "偏紧") + "-第\(day)天-\(word)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertLessThanOrEqual(measured.points, 1,
                                 "第 \(day) 天 \(word) 超出一屏 \(measured.points) 点，最靠下的是 \(measured.lowest)")
    }

    private func sweep(_ day: Int) {
        guard open(day), app.buttons["course.next"].waitForExistence(timeout: 10),
              let opening = try? app.snapshot() else { return XCTFail("第 \(day) 天没能打开") }
        let uses = count(opening, prefix: "course.branch.")
        print("SWEEP day=\(day) branches=\(uses)")
        checkList(opening, day: day, name: "overview", prefix: "course.branch.", endedBy: "course.next")
        app.buttons["course.next"].tap()
        let walked = walkCards(of: day)
        print("SWEEP day=\(day) cards=\(walked.pages) full=\(walked.full)")
        XCTAssertEqual(walked.full, uses, "第 \(day) 天列了 \(uses) 个用法，只走到 \(walked.full) 张词卡")
        XCTAssertTrue(walked.reachedRecap, "第 \(day) 天没有走到小结")
    }

    /// Goes from card to card until the recap, checking each card as it appears.
    private func walkCards(of day: Int) -> (pages: Int, full: Int, reachedRecap: Bool) {
        var seen = ""
        var pages = 0
        var full = 0
        var stalls = 0
        while pages < 80, stalls < 6 {
            guard let page = try? app.snapshot() else { stalls += 1; usleep(300_000); continue }
            // A sheet that will not close counts toward giving up, like a page that will not change.
            if let close = find(page, { $0.identifier == "course.familyRecap.close" }) {
                stalls += 1
                press(close)
                continue
            }
            guard let word = find(page, { $0.identifier == "course.word" }) else {
                // The recap has no word of its own.
                guard find(page, { $0.identifier.hasPrefix("course.recap.word.") }) != nil else { stalls += 1; continue }
                checkList(page, day: day, name: "recap", prefix: "course.recap.word.", endedBy: "course.recapCards")
                return (pages, full, true)
            }
            let reveal = find(page, { $0.identifier == "course.revealMeaning" })
            let lesson = find(page, { $0.elementType == .scrollView })
            let key = word.label + (reveal == nil ? "" : "?") + "#" + (lesson.map(text) ?? "")
            if key == seen { stalls += 1; usleep(300_000); continue }
            seen = key
            stalls = 0
            pages += 1
            if reveal == nil { full += 1 }
            if let lesson { checkCard(lesson, day: day, word: word.label, hidden: reveal != nil) }
            guard let forward = reveal ?? find(page, { $0.identifier == "course.next" }) else { break }
            press(forward)
        }
        return (pages, full, false)
    }
}
