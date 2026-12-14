import Foundation
import KeyboardShortcuts

/// Registers the Command Palette hotkey, the Clipboard History hotkey, and the per-app Direct
/// Hotkeys from `Config`, and re-registers everything when the config is hot-reloaded.
///
/// `KeyboardShortcuts.Name`s are created once per logical hotkey (palette, clipboard history, or
/// a given bundle ID) and cached; reloading only calls `setShortcut`, so `onKeyDown` handlers are
/// never registered twice for the same key (which would otherwise double-fire an action). A
/// bundle ID removed from the config gets its shortcut cleared so it stops responding.
@MainActor
final class HotkeyManager {
    typealias Setter = (KeyboardShortcuts.Shortcut?, KeyboardShortcuts.Name) -> Void
    private let setShortcut: Setter

    init(setShortcut: @escaping Setter = KeyboardShortcuts.setShortcut) {
        self.setShortcut = setShortcut
    }

    private(set) var shortcutLabels: [String: String] = [:]
    private var paletteName: KeyboardShortcuts.Name?
    private var clipboardHistoryName: KeyboardShortcuts.Name?
    private var brightnessNames: [String: KeyboardShortcuts.Name] = [:]
    private var windowNames: [WindowLayout: KeyboardShortcuts.Name] = [:]
    private var directHotkeyNames: [String: KeyboardShortcuts.Name] = [:] // bundle ID -> Name

    func register(config: Config, onTogglePalette: @escaping () -> Void, onToggleClipboardHistory: @escaping () -> Void) {
        // KeyboardShortcuts unregisters by key combination, not by name.
        // Release all old bindings before reusing a key for another action.
        unregisterAll()
        shortcutLabels.removeAll(keepingCapacity: true)
        registerSingleHotkey(
            config.launcher.hotkey,
            name: &paletteName,
            identifier: "rayvy.palette",
            logContext: "launcher.hotkey",
            action: onTogglePalette
        )
        registerSingleHotkey(
            config.clipboard.hotkey,
            name: &clipboardHistoryName,
            identifier: "rayvy.clipboardHistory",
            logContext: "clipboard.hotkey",
            action: onToggleClipboardHistory
        )
        shortcutLabels["clipboard"] = HotkeySpec.parse(config.clipboard.hotkey)?.description
        registerDirectHotkeys(config.hotkeys)
        registerSystemHotkeys(config)
    }

    private func registerSystemHotkeys(_ config: Config) {
        var occupied = Set(([config.launcher.hotkey, config.clipboard.hotkey] + config.hotkeys.map(\.key))
            .compactMap(HotkeySpec.parse))
        for layout in WindowLayout.allCases {
            let spec = config.windowShortcuts[layout.rawValue] ?? layout.defaultShortcut
            guard !spec.isEmpty, let shortcut = HotkeySpec.parse(spec), occupied.insert(shortcut).inserted else {
                if !spec.isEmpty {
                    logInvalid(spec: spec, context: "window_shortcuts.\(layout.rawValue) (invalid or duplicate)")
                }
                continue
            }

            var name = windowNames[layout]
            registerSingleHotkey(spec, name: &name, identifier: "rayvy.window.\(layout.rawValue)",
                                 logContext: "window_shortcuts.\(layout.rawValue)") {
                WindowActions.apply(layout)
            }
            shortcutLabels["window.\(layout.rawValue)"] = shortcut.description
            windowNames[layout] = name
        }
        for (direction, delta) in [("up", 5), ("down", -5)] {
            let spec = config.brightnessShortcuts[direction] ?? "control+option+cmd+\(direction)"
            let context = "brightness_shortcuts.\(direction)"
            var name = brightnessNames[direction]
            guard let shortcut = HotkeySpec.parse(spec), occupied.insert(shortcut).inserted else {
                if !spec.isEmpty { logInvalid(spec: spec, context: context) }
                continue
            }
            registerSingleHotkey(spec, name: &name, identifier: "rayvy.brightness.\(direction)", logContext: context) {
                BrightnessController.shared.submit(.step(delta))
            }
            shortcutLabels["brightness.\(direction)"] = shortcut.description
            brightnessNames[direction] = name
        }
    }

    func unregisterAll() {
        for name in brightnessNames.values { setShortcut(nil, name) }
        for name in windowNames.values {
            setShortcut(nil, name)
        }
        if let paletteName {
            setShortcut(nil, paletteName)
        }
        if let clipboardHistoryName {
            setShortcut(nil, clipboardHistoryName)
        }
        for name in directHotkeyNames.values {
            setShortcut(nil, name)
        }
    }

    private func registerSingleHotkey(
        _ spec: String,
        name: inout KeyboardShortcuts.Name?,
        identifier: String,
        logContext: String,
        action: @escaping () -> Void
    ) {
        guard let shortcut = HotkeySpec.parse(spec) else {
            logInvalid(spec: spec, context: logContext)
            return
        }

        let resolvedName: KeyboardShortcuts.Name
        if let existing = name {
            resolvedName = existing
        } else {
            resolvedName = KeyboardShortcuts.Name(identifier)
            name = resolvedName
            KeyboardShortcuts.onKeyDown(for: resolvedName, action: action)
        }
        setShortcut(shortcut, resolvedName)
    }

    private func registerDirectHotkeys(_ entries: [HotkeyEntry]) {
        for entry in entries {
            guard let shortcut = HotkeySpec.parse(entry.key) else {
                logInvalid(spec: entry.key, context: entry.bundleID)
                continue
            }

            let name: KeyboardShortcuts.Name
            if let existing = directHotkeyNames[entry.bundleID] {
                name = existing
            } else {
                let bundleID = entry.bundleID
                let newName = KeyboardShortcuts.Name("rayvy.hotkey.\(bundleID)")
                directHotkeyNames[bundleID] = newName
                KeyboardShortcuts.onKeyDown(for: newName) {
                    AppLauncher.toggle(bundleID: bundleID)
                }
                name = newName
            }
            setShortcut(shortcut, name)
        }
    }

    private func logInvalid(spec: String, context: String) {
        FileHandle.standardError.write(Data("[Rayvy] hotkeys: invalid hotkey \"\(spec)\" (\(context))\n".utf8))
    }
}
