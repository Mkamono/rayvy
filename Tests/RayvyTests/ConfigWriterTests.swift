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

    func testProfileCommandsStaySeparateFromSharedHotkeys() throws {
        let dir = tempFileURL!
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let main = dir.appendingPathComponent("config.toml")
        let commands = dir.appendingPathComponent("commands.toml")
        let inline = "[[commands]]\nname='Inline'\ncommand='/usr/bin/true'"
        try inline.write(to: main, atomically: true, encoding: .utf8)
        XCTAssertEqual(ConfigLoader.load(from: main)?.commands.first?.name, "Inline")
        try ("local_commands = true\n" + inline).write(to: main, atomically: true, encoding: .utf8)
        XCTAssertEqual(ConfigLoader.load(from: main)?.commands, [])
        for name in ["Private", "Work"] {
            let text = "[[commands]]\nname='\(name)'\ncommand='/usr/bin/open'"
            try text.write(to: commands, atomically: true, encoding: .utf8)
            try ConfigWriter.setDirectHotkey(key: "option+s", bundleID: "org.test", fileURL: main)
            let loaded = try XCTUnwrap(ConfigLoader.load(from: main))
            XCTAssertEqual(loaded.commands.map(\.name), [name])
            XCTAssertEqual(loaded.hotkeys.first?.key, "option+s")
            XCTAssertEqual(try String(contentsOf: commands, encoding: .utf8), text)
        }
        try "[".write(to: commands, atomically: true, encoding: .utf8)
        XCTAssertNil(ConfigLoader.load(from: main))
        try FileManager.default.removeItem(at: commands)
        XCTAssertEqual(ConfigLoader.load(from: main)?.commands, [])
    }

    func testLocalRulesStaySeparateFromSharedHotkeys() throws {
        let dir = tempFileURL!
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let main = dir.appendingPathComponent("config.toml")
        let local = dir.appendingPathComponent("auto-quit.toml")
        let original = "local_auto_quit = true\n[clipboard]\nmax_items = 42"
        try original.write(to: main, atomically: true, encoding: .utf8)
        XCTAssertEqual(ConfigLoader.load(from: main)?.autoQuit, [:])
        try ConfigWriter.setAutoQuit(seconds: 90, bundleID: "org.test", protectPlayback: true, fileURL: main)
        XCTAssertEqual(try String(contentsOf: main, encoding: .utf8), original)
        let bytes = try Data(contentsOf: local)
        try ConfigWriter.setDirectHotkey(key: "option+s", bundleID: "org.test", fileURL: main)
        XCTAssertEqual(try Data(contentsOf: local), bytes)
        let loaded = try XCTUnwrap(ConfigLoader.load(from: main))
        XCTAssertEqual(loaded.autoQuit, ["org.test": 90])
        XCTAssertEqual(loaded.playbackProtection, ["org.test": true])
        XCTAssertEqual(loaded.clipboard.maxItems, 42)
        XCTAssertEqual(loaded.hotkeys.first?.key, "option+s")
        try ConfigWriter.setAutoQuit(seconds: nil, bundleID: "org.test", fileURL: main)
        XCTAssertEqual(ConfigLoader.load(from: main)?.autoQuit, [:])
        try "[".write(to: local, atomically: true, encoding: .utf8)
        XCTAssertNil(ConfigLoader.load(from: main))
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
