import CoreGraphics
import XCTest
@testable import Rayvy

final class AppLauncherTests: XCTestCase {
    func testRestoreOnlyFirstMinimizedWindowWhenNoneAreVisible() {
        func target(_ states: [Bool?]) -> Int? {
            AppLauncher.windowToRestore(Array(states.indices)) { states[$0] }
        }
        XCTAssertEqual(target([true]), 0)
        XCTAssertEqual(target([nil, true, true]), 1)
        XCTAssertNil(target([true, false]))
        XCTAssertNil(target([false, true]))
        XCTAssertNil(target([]))
        XCTAssertNil(target([nil]))
    }

    func testWaitsUntilLastModifierIsReleased() {
        var pending = PendingLaunches()
        XCTAssertTrue(pending.enqueue("zen"))
        XCTAssertNil(pending.drain(ifReleased: [.maskAlternate, .maskShift]))
        for flag: CGEventFlags in [.maskAlternate, .maskShift, .maskCommand, .maskControl] {
            XCTAssertNil(pending.drain(ifReleased: flag))
        }
        XCTAssertEqual(pending.drain(ifReleased: .maskAlphaShift), ["zen"])
    }

    func testRepeatedHotkeysShareOneCheckAndLaunchOnceInOrder() {
        var pending = PendingLaunches()
        XCTAssertTrue(pending.enqueue("a"))
        XCTAssertFalse(pending.enqueue("a"))
        XCTAssertFalse(pending.enqueue("b"))
        XCTAssertEqual(pending.drain(ifReleased: []), ["a", "b"])
        XCTAssertEqual(pending.drain(ifReleased: []), [])
        XCTAssertTrue(pending.enqueue("a"))
    }
}
