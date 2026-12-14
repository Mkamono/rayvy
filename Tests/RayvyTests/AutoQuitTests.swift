import Foundation
import XCTest
import TOMLKit
@testable import Rayvy

final class AutoQuitTests: XCTestCase {
    @MainActor
    func testDelays() {
        for seconds in AutoQuitDialog.presets {
            XCTAssertEqual(AutoQuitDialog.parse(AutoQuitDialog.label(seconds)), seconds)
        }
        XCTAssertEqual(AutoQuitDialog.parse("Off"), 0)
        XCTAssertEqual(AutoQuitDialog.parse(" 97 "), 97)
        XCTAssertEqual(AutoQuitDialog.parse("86400"), 86400)
        for invalid in ["", "0", "-1", "1.5", "86401", "3 min extra"] {
            XCTAssertNil(AutoQuitDialog.parse(invalid))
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
        try ConfigWriter.setAutoQuit(seconds: 77, bundleID: "test.one", fileURL: file)
        try ConfigWriter.setDirectHotkey(key: "option+a", bundleID: "test.one", fileURL: file)
        XCTAssertEqual(try read().autoQuit, ["test.one": 77, "test.two": 180])
        try ConfigWriter.setAutoQuit(seconds: nil, bundleID: "test.one", fileURL: file)
        XCTAssertEqual(try read().autoQuit, ["test.two": 180])
        XCTAssertEqual(try read().hotkeys.last?.key, "option+a")
        try ConfigWriter.setAutoQuit(seconds: nil, bundleID: "test.two", fileURL: file)
        XCTAssertTrue(try read().autoQuit.isEmpty)
    }
}
