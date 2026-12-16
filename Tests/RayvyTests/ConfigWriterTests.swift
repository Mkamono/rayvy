import XCTest
import TOMLKit
@testable import Rayvy

final class ConfigWriterTests: XCTestCase {
    private var tempFileURL: URL!

    override func setUp() {
        super.setUp()
        tempFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("rayvy-config-writer-tests-\(UUID().uuidString).toml")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempFileURL)
        tempFileURL = nil
        super.tearDown()
    }

    func testMoveShortcutBetweenBuiltinsAndApps() throws {
        let file = tempFileURL!
        try ConfigWriter.setHotkey("option+space", id: "app.example", replacing: "palette", fileURL: file)
        let first = try XCTUnwrap(ConfigLoader.load(from: file))
        XCTAssertEqual(first.launcher.hotkey, "")
        XCTAssertTrue(first.hotkeys.contains { $0.bundleID == "example" })
        try ConfigWriter.setHotkey("option+space", id: "clipboardHistory", replacing: "app.example", fileURL: file)
        let second = try XCTUnwrap(ConfigLoader.load(from: file))
        XCTAssertEqual(second.clipboard.hotkey, "option+space")
        XCTAssertFalse(second.hotkeys.contains { $0.bundleID == "example" })
    }

    func testCommandHotkeysRoundTripAndDisableDefaults() throws {
        let file = tempFileURL!
        try ConfigWriter.setHotkey("ctrl+option+l", id: "system.lockScreen", fileURL: file)
        let first = try XCTUnwrap(ConfigLoader.load(from: file))
        XCTAssertEqual(first.commandShortcuts["system.lockScreen"], "ctrl+option+l")
        try ConfigWriter.setHotkey("ctrl+option+r", id: "system.lockScreen", fileURL: file)
        let changed = try XCTUnwrap(ConfigLoader.load(from: file))
        XCTAssertFalse(first.hasSameHotkeys(as: changed))
        XCTAssertEqual(changed.commandShortcuts["system.lockScreen"], "ctrl+option+r")
        try ConfigWriter.setHotkey("ctrl+option+g", id: "custom.g", fileURL: file)
        try ConfigWriter.setHotkey(nil, id: "system.lockScreen", fileURL: file)
        try ConfigWriter.setHotkey(nil, id: "window.fill", fileURL: file)
        try ConfigWriter.setHotkey(nil, id: "brightness.up", fileURL: file)
        let result = try XCTUnwrap(ConfigLoader.load(from: file))
        XCTAssertEqual(result.commandShortcuts, ["custom.g": "ctrl+option+g"])
        XCTAssertEqual(result.windowShortcuts["fill"], "")
        XCTAssertEqual(result.brightnessShortcuts["up"], "")
        XCTAssertEqual(result.hotkeys, first.hotkeys)
    }

    func testEditsKeepCommandsAndOtherSettingsInOneFile() throws {
        let file = tempFileURL!
        try """
        [clipboard]
        max_items = 42
        [[commands]]
        name = "Search"
        alias = "g"
        command = "/usr/bin/open"
        args = ["https://example.org/?q={urlQuery}"]
        """.write(to: file, atomically: true, encoding: .utf8)
        let original = try XCTUnwrap(ConfigLoader.load(from: file))
        XCTAssertEqual(original.commands.first?.alias, "g")
        try ConfigWriter.setAutoQuit(seconds: 90, bundleID: "org.test", protectPlayback: true, fileURL: file)
        try ConfigWriter.setDirectHotkey(key: "option+s", bundleID: "org.test", fileURL: file)
        let edited = try XCTUnwrap(ConfigLoader.load(from: file))
        XCTAssertEqual(edited.autoQuit, ["org.test": 90])
        XCTAssertEqual(edited.playbackProtection, ["org.test": true])
        XCTAssertEqual(edited.hotkeys.first?.key, "option+s")
        XCTAssertEqual(edited.commands, original.commands)
        XCTAssertEqual(edited.clipboard.maxItems, 42)
        try ConfigWriter.setAutoQuit(seconds: nil, bundleID: "org.test", fileURL: file)
        try ConfigWriter.setDirectHotkey(key: nil, bundleID: "org.test", fileURL: file)
        XCTAssertEqual(ConfigLoader.load(from: file), original)
    }

    func testAddsNewHotkeyEntryPreservingRestOfFile() throws {
        let original = """
        [launcher]
        hotkey = "option+space"

        [clipboard]
        enabled = true
        max_items = 50
        """
        try original.write(to: tempFileURL, atomically: true, encoding: .utf8)

        try ConfigWriter.setDirectHotkey(key: "option+t", bundleID: "com.mitchellh.ghostty", fileURL: tempFileURL)

        let config = try TOMLDecoder().decode(Config.self, from: String(contentsOf: tempFileURL, encoding: .utf8))
        XCTAssertEqual(config.launcher.hotkey, "option+space")
        XCTAssertEqual(config.clipboard.maxItems, 50)
        XCTAssertEqual(config.hotkeys, [HotkeyEntry(key: "option+t", bundleID: "com.mitchellh.ghostty")])
    }

    func testUpdatesExistingEntryForSameBundleID() throws {
        let original = """
        [[hotkeys]]
        key = "option+t"
        bundle_id = "com.mitchellh.ghostty"

        [[hotkeys]]
        key = "option+b"
        bundle_id = "com.apple.Safari"
        """
        try original.write(to: tempFileURL, atomically: true, encoding: .utf8)

        try ConfigWriter.setDirectHotkey(key: "cmd+shift+t", bundleID: "com.mitchellh.ghostty", fileURL: tempFileURL)

        let config = try TOMLDecoder().decode(Config.self, from: String(contentsOf: tempFileURL, encoding: .utf8))
        XCTAssertEqual(config.hotkeys, [
            HotkeyEntry(key: "cmd+shift+t", bundleID: "com.mitchellh.ghostty"),
            HotkeyEntry(key: "option+b", bundleID: "com.apple.Safari")
        ])
    }

    func testCreatesFileFromTemplateWhenMissing() throws {
        try ConfigWriter.setDirectHotkey(key: "option+g", bundleID: "com.example.app", fileURL: tempFileURL)

        let config = try TOMLDecoder().decode(Config.self, from: String(contentsOf: tempFileURL, encoding: .utf8))
        XCTAssertTrue(config.hotkeys.contains(HotkeyEntry(key: "option+g", bundleID: "com.example.app")))
    }

    /// Dotfiles-managed configs often make `~/.config/rayvy/config.toml` a symlink into a
    /// separate repo. An atomic write must update the symlink's target, not replace the symlink
    /// itself with a plain file (which would sever it from the dotfiles repo).
    func testWritingThroughASymlinkUpdatesTheTargetAndPreservesTheLink() throws {
        let realFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("rayvy-config-writer-tests-real-\(UUID().uuidString).toml")
        defer { try? FileManager.default.removeItem(at: realFileURL) }

        let original = """
        [launcher]
        hotkey = "option+space"
        """
        try original.write(to: realFileURL, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: tempFileURL, withDestinationURL: realFileURL)

        try ConfigWriter.setDirectHotkey(key: "option+t", bundleID: "com.mitchellh.ghostty", fileURL: tempFileURL)

        let attributes = try FileManager.default.attributesOfItem(atPath: tempFileURL.path)
        XCTAssertEqual(attributes[.type] as? FileAttributeType, .typeSymbolicLink, "symlink itself should be untouched")

        let config = try TOMLDecoder().decode(Config.self, from: String(contentsOf: realFileURL, encoding: .utf8))
        XCTAssertEqual(config.launcher.hotkey, "option+space")
        XCTAssertEqual(config.hotkeys, [HotkeyEntry(key: "option+t", bundleID: "com.mitchellh.ghostty")])
    }

    func testRemoveDirectHotkeyPreservesOtherAppsAndSettings() throws {
        let original = """
        [clipboard]
        max_items = 77

        [[hotkeys]]
        bundle_id = "one"
        key = "option+a"

        [[hotkeys]]
        bundle_id = "two"
        key = "option+b"

        [[hotkeys]]
        bundle_id = "one"
        key = "option+c"
        """
        try original.write(to: tempFileURL, atomically: true, encoding: .utf8)
        try ConfigWriter.setDirectHotkey(key: nil, bundleID: "one", fileURL: tempFileURL)
        let config = try TOMLDecoder().decode(Config.self, from: String(contentsOf: tempFileURL, encoding: .utf8))
        XCTAssertEqual(config.hotkeys, [HotkeyEntry(key: "option+b", bundleID: "two")])
        XCTAssertEqual(config.clipboard.maxItems, 77)

        try ConfigWriter.setDirectHotkey(key: nil, bundleID: "two", fileURL: tempFileURL)
        let cleared = try TOMLDecoder().decode(Config.self, from: String(contentsOf: tempFileURL, encoding: .utf8))
        XCTAssertTrue(cleared.hotkeys.isEmpty)
    }

    func testRemoveDoesNotCreateOrOverwriteMissingOrInvalidConfig() throws {
        try ConfigWriter.setDirectHotkey(key: nil, bundleID: "one", fileURL: tempFileURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempFileURL.path))
        let invalid = "[bad"
        try invalid.write(to: tempFileURL, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ConfigWriter.setDirectHotkey(key: nil, bundleID: "one", fileURL: tempFileURL))
        XCTAssertEqual(try String(contentsOf: tempFileURL, encoding: .utf8), invalid)
    }
}
