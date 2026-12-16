import Foundation

struct LauncherConfig: Equatable, Decodable {
    var hotkey: String = "option+space"

    enum CodingKeys: String, CodingKey {
        case hotkey
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.hotkey = try container.decodeIfPresent(String.self, forKey: .hotkey) ?? Self().hotkey
    }
}

struct ClipboardConfig: Equatable, Decodable {
    var enabled: Bool = true
    var maxItems: Int = 100
    var excludedBundleIDs: [String] = []
    var hotkey: String = "cmd+shift+v"

    enum CodingKeys: String, CodingKey {
        case enabled
        case maxItems = "max_items"
        case excludedBundleIDs = "excluded_bundle_ids"
        case hotkey
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self()
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        let limit = try container.decodeIfPresent(Int.self, forKey: .maxItems) ?? defaults.maxItems
        self.maxItems = limit < 0 ? defaults.maxItems : limit
        self.excludedBundleIDs = try container.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? defaults.excludedBundleIDs
        self.hotkey = try container.decodeIfPresent(String.self, forKey: .hotkey) ?? defaults.hotkey
    }
}

struct HotkeyEntry: Equatable, Decodable {
    var key: String
    var bundleID: String

    enum CodingKeys: String, CodingKey {
        case key
        case bundleID = "bundle_id"
    }
}

struct Config: Equatable, Decodable {
    var launcher: LauncherConfig = LauncherConfig()
    var clipboard: ClipboardConfig = ClipboardConfig()
    var commands: [CustomCommand] = []
    var hotkeys: [HotkeyEntry] = []
    var commandShortcuts: [String: String] = [:]
    var brightnessShortcuts: [String: String] = [:]
    var playbackProtection: [String: Bool] = [:]
    var autoQuit: [String: Int] = [:]
    var windowShortcuts: [String: String] = [:]

    enum CodingKeys: String, CodingKey {
        case launcher
        case clipboard
        case commands
        case hotkeys
        case commandShortcuts = "command_shortcuts"
        case brightnessShortcuts = "brightness_shortcuts"
        case playbackProtection = "auto_quit_playback"
        case autoQuit = "auto_quit"
        case windowShortcuts = "window_shortcuts"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.launcher = try container.decodeIfPresent(LauncherConfig.self, forKey: .launcher) ?? LauncherConfig()
        self.clipboard = try container.decodeIfPresent(ClipboardConfig.self, forKey: .clipboard) ?? ClipboardConfig()
        self.commands = try container.decodeIfPresent([CustomCommand].self, forKey: .commands) ?? []
        self.hotkeys = try container.decodeIfPresent([HotkeyEntry].self, forKey: .hotkeys) ?? []
        self.commandShortcuts = try container.decodeIfPresent([String: String].self, forKey: .commandShortcuts) ?? [:]
        self.brightnessShortcuts = try container.decodeIfPresent([String: String].self, forKey: .brightnessShortcuts) ?? [:]
        self.playbackProtection = try container.decodeIfPresent([String: Bool].self, forKey: .playbackProtection) ?? [:]
        self.autoQuit = try container.decodeIfPresent([String: Int].self, forKey: .autoQuit) ?? [:]
        self.windowShortcuts = try container.decodeIfPresent([String: String].self, forKey: .windowShortcuts) ?? [:]
    }

    func hasSameHotkeys(as other: Config) -> Bool {
        launcher.hotkey == other.launcher.hotkey && clipboard.hotkey == other.clipboard.hotkey &&
        commands == other.commands && commandShortcuts == other.commandShortcuts &&
        hotkeys == other.hotkeys && windowShortcuts == other.windowShortcuts &&
        brightnessShortcuts == other.brightnessShortcuts
    }

    static let `default` = Config()
}

enum ConfigDefaults {
    static let template = """
    [launcher]
    hotkey = "option+space"

    [clipboard]
    enabled = true
    max_items = 100
    excluded_bundle_ids = []
    hotkey = "cmd+shift+v"

    [[hotkeys]]
    key = "option+t"
    bundle_id = "com.mitchellh.ghostty"

    [[hotkeys]]
    key = "option+b"
    bundle_id = "com.apple.Safari"
    """
}
