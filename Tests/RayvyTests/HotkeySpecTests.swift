import XCTest
import KeyboardShortcuts
@testable import Rayvy

final class HotkeySpecTests: XCTestCase {
    func testParsesSingleModifier() {
        let shortcut = HotkeySpec.parse("option+space")
        XCTAssertEqual(shortcut?.key, .space)
        XCTAssertEqual(shortcut?.modifiers, [.option])
    }

    func testParsesMultipleModifiers() {
        let shortcut = HotkeySpec.parse("cmd+shift+t")
        XCTAssertEqual(shortcut?.key, .t)
        XCTAssertEqual(shortcut?.modifiers, [.command, .shift])
    }

    func testIsCaseInsensitive() {
        let shortcut = HotkeySpec.parse("OPTION+B")
        XCTAssertEqual(shortcut?.key, .b)
        XCTAssertEqual(shortcut?.modifiers, [.option])
    }

    func testUnlistedKeysRoundTrip() throws {
        let enter = KeyboardShortcuts.Shortcut(.keypadEnter, modifiers: [.option])
        XCTAssertEqual(HotkeySpec.parse(try XCTUnwrap(HotkeySpec.describe(enter))), enter)
        XCTAssertNil(HotkeySpec.parse("cmd+keycode55"))
        XCTAssertNil(HotkeySpec.parse("cmd+keycode65536"))
    }

    func testRejectsUnknownKey() {
        XCTAssertNil(HotkeySpec.parse("option+notakey"))
    }

    func testRejectsUnknownModifier() {
        XCTAssertNil(HotkeySpec.parse("hyper+t"))
    }

    func testRoundTrip() {
        for spec in ["option+space", "cmd+t", "option+b", "control+shift+z", "opt+[", "cmd+ctrl+[",
                     "cmd+esc", "option+]", "cmd+\\", "ctrl+;", "cmd+`", "cmd+=", "cmd+/",
                     "option+f1", "cmd+f20", "ctrl+pageup", "cmd+forwarddelete"] {
            let shortcut = HotkeySpec.parse(spec)
            XCTAssertNotNil(shortcut, "failed to parse \(spec)")
            let described = shortcut.flatMap(HotkeySpec.describe)
            XCTAssertEqual(HotkeySpec.parse(described ?? ""), shortcut, "round trip failed for \(spec)")
        }
    }
}
