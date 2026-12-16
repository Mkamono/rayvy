import XCTest
import TOMLKit
@testable import Rayvy

final class BrightnessTests: XCTestCase {
    typealias Request = MonitorBrightness.Request

    func testQueries() {
        XCTAssertEqual(Request.parse("BR"), .read)
        XCTAssertEqual(Request.parse(" brightness 80% "), .set(80))
        XCTAssertEqual(Request.parse("明るさ 0"), .set(0))
        XCTAssertEqual(Request.parse("輝度 100"), .set(100))
        for text in ["", "browser", "br -1", "br 101", "br 1 2", "br %%"] {
            XCTAssertNil(Request.parse(text))
        }
    }

    func testStepAndScale() {
        XCTAssertEqual(Request.step(5).target(current: 99, maximum: 100), 100)
        XCTAssertEqual(Request.step(-5).target(current: 2, maximum: 100), 0)
        XCTAssertEqual(Request.set(50).target(current: 20, maximum: 255), 128)
        XCTAssertNil(Request.read.target(current: 2, maximum: 100))
    }

    func testValidatedReplies() {
        var reply: [UInt8] = [110, 136, 2, 0, 16, 0, 0, 100, 0, 50, 242, 0]
        XCTAssertEqual(MonitorBrightness.decode(reply)?.current, 50)
        XCTAssertEqual(MonitorBrightness.decode(reply)?.maximum, 100)
        reply[9] = 51
        XCTAssertNil(MonitorBrightness.decode(reply))
        XCTAssertNil(MonitorBrightness.decode([110, 128, 190]))
    }

    func testShortcuts() throws {
        let config = try TOMLDecoder().decode(Config.self, from: """
        [brightness_shortcuts]
        up = "control+option+cmd+up"
        down = ""
        """)
        XCTAssertNotNil(HotkeySpec.parse(try XCTUnwrap(config.brightnessShortcuts["up"])))
        XCTAssertEqual(config.brightnessShortcuts["down"], "")
    }

    @MainActor
    func testPaletteAndClipboardScope() {
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.customCommands = [CustomCommand(name: "Brightness 80 preset", command: "/usr/bin/true")]
        model.reset()
        model.setQuery("brightness 80")
        XCTAssertTrue(model.sections.flatMap { $0.1 }.contains { $0.title == "Brightness 80 preset" })
        XCTAssertEqual(model.selectedItem?.brightnessLevel, 80)
        XCTAssertFalse(model.adjustBrightness(by: 5))
        model.reset(scopedToClipboard: true)
        model.setQuery("brightness 80")
        XCTAssertNil(model.selectedItem)
    }
}
