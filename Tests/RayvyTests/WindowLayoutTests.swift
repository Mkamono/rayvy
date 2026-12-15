import AppKit
import XCTest
@testable import Rayvy

final class WindowLayoutTests: XCTestCase {
    func testTilesCoverOddSizedDisplayWithNegativeOrigin() {
        let display = CGRect(x: -1200, y: -40, width: 1001, height: 799)
        XCTAssertEqual(WindowLayout.fill.target(in: display), display)
        XCTAssertEqual(WindowLayout.left.target(in: display), CGRect(x: -1200, y: -40, width: 500, height: 799))
        XCTAssertEqual(WindowLayout.right.target(in: display), CGRect(x: -700, y: -40, width: 501, height: 799))
        XCTAssertEqual(WindowLayout.bottom.target(in: display), CGRect(x: -1200, y: 359, width: 1001, height: 400))
    }

    func testMinimumWindowSizeKeepsTheRequestedEdgeVisible() {
        let display = CGRect(x: 0, y: 30, width: 1710, height: 1074)
        XCTAssertEqual(WindowLayout.bottom.position(for: CGSize(width: 1710, height: 600), in: display),
                       CGPoint(x: 0, y: 504))
        XCTAssertEqual(WindowLayout.right.position(for: CGSize(width: 950, height: 1074), in: display),
                       CGPoint(x: 760, y: 30))
        XCTAssertEqual(WindowLayout.bottom.position(for: CGSize(width: 1710, height: 1200), in: display),
                       CGPoint(x: 0, y: 30))
    }

    func testMoveRestoringPreviousWidthDoesNotLeaveWindowOffscreen() {
        let screen = CGRect(x: 0, y: 30, width: 1920, height: 1050)
        var frame = WindowLayout.right.target(in: screen)
        XCTAssertNil(WindowLayout.right.edgeCorrection(for: frame, in: screen))
        frame.size.width = 1920
        XCTAssertEqual(WindowLayout.right.edgeCorrection(for: frame, in: screen), screen.origin)
        frame.size.width = 1767
        XCTAssertEqual(WindowLayout.right.edgeCorrection(for: frame, in: screen), CGPoint(x: 153, y: 30))
    }
}
