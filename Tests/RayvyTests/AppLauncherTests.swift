import CoreGraphics
import XCTest
@testable import Rayvy

final class AppLauncherTests: XCTestCase {
    private func action(_ states: [Bool?]?, active: Bool = false) -> AppLauncher.WindowAction<Int> {
        AppLauncher.windowAction(for: states.map { Array($0.indices) }, isActive: active) { states?[$0] }
    }

    func testReopenAfterClosingLastWindowEvenIfAlreadyActive() {
        XCTAssertEqual(action([]), .reopen)
        XCTAssertEqual(action([], active: true), .reopen)
    }

    func testUnknownWindowListAndIgnoredWindowsDoNotTriggerReopen() {
        XCTAssertEqual(action(nil), .activate)
        XCTAssertEqual(action(nil, active: true), .hide)
        XCTAssertEqual(action([nil]), .activate)
        XCTAssertEqual(action([nil], active: true), .hide)
    }

    func testRestoreOnlyFirstMinimizedWindowWhenNoneAreVisible() {
        XCTAssertEqual(action([true]), .restore(0))
        XCTAssertEqual(action([nil, true, true], active: true), .restore(1))
        XCTAssertEqual(action([true, false]), .activate)
        XCTAssertEqual(action([false, true], active: true), .hide)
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
