import XCTest

extension XCUIApplication {
    /// Drags the page up until the element can be tapped and stands clear of the bottom edge.
    ///
    /// An element that only peeks over the edge already counts as hittable, but a tap on that strip lands in
    /// the home indicator's area and does nothing. Asking where the element is costs a query each time, so the
    /// questions are put again only after a drag.
    func bringUp(_ target: XCUIElement, drags limit: Int = 20) -> Bool {
        let floor = frame.maxY - Self.homeIndicatorArea
        var drags = 0
        var last: CGRect?
        while true {
            if target.exists, target.isHittable {
                let place = target.frame
                // Clear of the edge, or the page has ended and the element can go no higher.
                if place.maxY <= floor || place == last { return true }
                last = place
            }
            guard drags < limit else { return target.exists && target.isHittable }
            dragUp()
            drags += 1
        }
    }

    /// A short drag: a full swipe can jump over a button on a small screen.
    func dragUp() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            .press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
    }

    private static let homeIndicatorArea: CGFloat = 34
}
