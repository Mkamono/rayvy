import Foundation
import XCTest
import TOMLKit
@testable import Rayvy

final class AutoQuitTests: XCTestCase {
    @MainActor
    func testDelays() {
        for seconds in AutoQuitDelay.presets {
            XCTAssertEqual(AutoQuitDelay.parse(AutoQuitDelay.label(seconds)), seconds)
        }
        XCTAssertEqual(AutoQuitDelay.parse("Off"), 0)
        XCTAssertEqual(AutoQuitDelay.parse(" 97 "), 97)
        XCTAssertEqual(AutoQuitDelay.parse("86400"), 86400)
        XCTAssertEqual(AutoQuitDelay.parse("90s"), 90)
        XCTAssertEqual(AutoQuitDelay.parse("3m"), 180)
        XCTAssertEqual(AutoQuitDelay.parse("1h"), 3600)
        XCTAssertEqual(AutoQuitDelay.parse("24H"), 86400)
        XCTAssertEqual(AutoQuitDelay.parse("25h"), 90000)
        XCTAssertEqual(AutoQuitDelay.parse("1441m"), 86460)
        XCTAssertNil(AutoQuitDelay.parse(String(Int.max) + "h"))
        for invalid in ["", "0", "-1", "1.5", "3 min extra", "9999999999999999999999h"] {
            XCTAssertNil(AutoQuitDelay.parse(invalid))
        }
        XCTAssertFalse(AutoQuit.canConfigure("com.apple.finder"))
    }

    func testRoundTrip() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        func read() throws -> Config {
            try TOMLDecoder().decode(Config.self, from: String(contentsOf: file, encoding: .utf8))
        }
        try ConfigWriter.setAutoQuit(seconds: 30, bundleID: "test.one", fileURL: file)
        try ConfigWriter.setAutoQuit(seconds: 180, bundleID: "test.two", fileURL: file)
        try ConfigWriter.setAutoQuit(seconds: 77, bundleID: "test.one", protectPlayback: true, fileURL: file)
        try ConfigWriter.setDirectHotkey(key: "option+a", bundleID: "test.one", fileURL: file)
        XCTAssertEqual(try read().autoQuit, ["test.one": 77, "test.two": 180])
        XCTAssertEqual(try read().playbackProtection["test.one"], true)
        try ConfigWriter.setAutoQuit(seconds: nil, bundleID: "test.one", fileURL: file)
        XCTAssertTrue(try read().playbackProtection.isEmpty)
        XCTAssertEqual(try read().autoQuit, ["test.two": 180])
        XCTAssertEqual(try read().hotkeys.last?.key, "option+a")
        try ConfigWriter.setAutoQuit(seconds: nil, bundleID: "test.two", fileURL: file)
        XCTAssertTrue(try read().autoQuit.isEmpty)
    }

    func testDeadlinesAndTransparentPalette() {
        var state = AutoQuitSchedule()
        state.activate(1, rayvy: 99, previousDelay: nil, now: 0)
        state.activate(99, rayvy: 99, previousDelay: 3, now: 1)
        XCTAssertTrue(state.deadlines.isEmpty)
        state.activate(2, rayvy: 99, previousDelay: 3, now: 10)
        XCTAssertEqual(state.deadlines[1], 13)
        state.activate(1, rayvy: 99, previousDelay: nil, now: 12)
        XCTAssertTrue(state.takeDue(now: 13).isEmpty)
        state.activate(2, rayvy: 99, previousDelay: 3, now: 14)
        state.reset(1, seconds: 5, now: 15)
        XCTAssertTrue(state.takeDue(now: 17).isEmpty)
        state.sleep()
        XCTAssertTrue(state.takeDue(now: 40).isEmpty)
        state.wake(now: 50) { _ in 5 }
        XCTAssertTrue(state.takeDue(now: 54).isEmpty)
        XCTAssertEqual(state.takeDue(now: 55), [1])
        XCTAssertTrue(state.takeDue(now: 56).isEmpty)
        state.reset(1, seconds: 1, now: 57)
        state.reset(1, seconds: nil, now: 57)
        state.reset(2, seconds: 1, now: 57)
        state.remove(2)
        XCTAssertTrue(state.takeDue(now: 60).isEmpty)
    }

    func testRegistrationInputs() {
        var edited = Config()
        edited.autoQuit = ["example": 90]
        edited.playbackProtection = ["example": true]
        edited.clipboard.maxItems = 5
        XCTAssertTrue(edited.hasSameHotkeys(as: .default))
        edited.clipboard.hotkey = "option+q"
        XCTAssertFalse(edited.hasSameHotkeys(as: .default))
    }

    @MainActor
    func testPaletteNavigation() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = ClipboardHistory(storageURL: url)
        defer { history.flush(); try? FileManager.default.removeItem(at: url) }
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.autoQuit = ["example.app": 180]
        model.onActivate = { _ in XCTFail("Unexpected dismissal") }
        var saves = 0
        model.saveAutoQuit = { _, id, _ in
            XCTAssertEqual(id, "example.app")
            saves += 1
        }
        model.reset()
        model.setQuery("Manage Auto Quit")
        XCTAssertEqual(model.selectedID, "system.manageAutoQuit")
        model.activateSelected()
        XCTAssertEqual(model.selectedItem?.shortcut, "3 min")
        model.activateSelected()
        XCTAssertEqual(model.selectedID, "delay.180")
        model.setQuery("-1h")
        XCTAssertFalse(model.hasResults)
        model.activateSelected()
        XCTAssertEqual(saves, 0)
        model.setQuery("")
        XCTAssertEqual(model.selectedID, "delay.180")
        model.setQuery("90s")
        model.activateSelected()
        XCTAssertEqual(model.selectedItem?.shortcut, "90 sec")
        model.activateSelected()
        model.moveSelection(by: -100)
        XCTAssertEqual(model.selectedID, "delay.playback")
        model.activateSelected()
        XCTAssertEqual(model.playbackProtection["example.app"], true)
        model.setQuery("off")
        model.activateSelected()
        XCTAssertTrue(model.autoQuit.isEmpty)
        XCTAssertTrue(model.playbackProtection.isEmpty)
        XCTAssertEqual(saves, 3)
        model.backFromAutoQuit()
        XCTAssertEqual(model.selectedID, "system.manageAutoQuit")
    }
}
