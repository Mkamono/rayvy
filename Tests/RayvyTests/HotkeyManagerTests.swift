import XCTest
import KeyboardShortcuts
@testable import Rayvy

final class HotkeyManagerTests: XCTestCase {
    @MainActor
    func testCommandsRespectExistingBindingsAndReload() {
        let manager = HotkeyManager { _, _ in }
        var config = Config()
        config.commandShortcuts = ["system.restart": "alt+space", "system.lockScreen": "ctrl+option+l",
                                   "custom.missing": "option+u", "system.sleep": "alt+up"]
        func reload() {
            manager.register(config: config, onTogglePalette: {}, onToggleClipboardHistory: {},
                             commands: ["system.lockScreen": {}, "system.restart": {}, "system.sleep": {}])
        }
        reload()
        XCTAssertNil(manager.bindings["custom.missing"])
        XCTAssertNil(manager.bindings["system.restart"])
        XCTAssertNil(manager.bindings["system.sleep"])
        XCTAssertEqual(manager.bindings["system.lockScreen"], "ctrl+option+l")
        config.commandShortcuts = ["system.restart": "ctrl+option+l"]
        reload()
        XCTAssertNil(manager.bindings["system.lockScreen"])
        XCTAssertEqual(manager.bindings["system.restart"], "ctrl+option+l")
        manager.unregisterAll()
    }

    @MainActor
    func testReloadTransfersAndSwapsAppShortcuts() throws {
        // KeyboardShortcuts stores preferences by name but unregisters by physical key.
        var saved: [KeyboardShortcuts.Name: KeyboardShortcuts.Shortcut] = [:]
        var active: Set<KeyboardShortcuts.Shortcut> = []
        let manager = HotkeyManager { shortcut, name in
            if let old = saved[name] { active.remove(old) }
            saved[name] = shortcut
            if let shortcut { active.insert(shortcut) }
        }
        let t = try XCTUnwrap(HotkeySpec.parse("option+t"))
        let b = try XCTUnwrap(HotkeySpec.parse("option+b"))
        func reload(_ first: String, _ second: String) {
            var config = Config()
            config.hotkeys = [
                HotkeyEntry(key: "option+t", bundleID: first),
                HotkeyEntry(key: "option+b", bundleID: second)
            ]
            manager.register(config: config, onTogglePalette: {}, onToggleClipboardHistory: {})
            XCTAssertTrue(active.contains(t))
            XCTAssertTrue(active.contains(b))
            XCTAssertEqual(saved[KeyboardShortcuts.Name("rayvy.hotkey." + first)], t)
            XCTAssertEqual(saved[KeyboardShortcuts.Name("rayvy.hotkey." + second)], b)
        }
        reload("test.old", "test.browser")
        reload("test.terminal", "test.browser")
        XCTAssertNil(saved[KeyboardShortcuts.Name("rayvy.hotkey.test.old")])
        reload("test.browser", "test.terminal")
        manager.unregisterAll()
        XCTAssertTrue(active.isEmpty)
    }
}
