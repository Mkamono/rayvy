import Foundation
import KeyboardShortcuts

@MainActor
final class HotkeyManager {
    typealias Setter = (KeyboardShortcuts.Shortcut?, KeyboardShortcuts.Name) -> Void
    private let setShortcut: Setter
    private var names: [String: KeyboardShortcuts.Name] = [:]
    private var actions: [String: () -> Void] = [:]
    private(set) var bindings: [String: String] = [:]

    init(setShortcut: @escaping Setter = KeyboardShortcuts.setShortcut) {
        self.setShortcut = setShortcut
    }

    func register(config: Config, onTogglePalette: @escaping () -> Void, onToggleClipboardHistory: @escaping () -> Void,
                  commands: [String: () -> Void] = [:]) {
        // The library unregisters by physical key. Clear old bindings before swapping keys.
        unregisterAll()
        var occupied = Set<KeyboardShortcuts.Shortcut>()
        func bind(_ id: String, _ spec: String, _ action: @escaping () -> Void) {
            guard !spec.isEmpty else { return }
            guard let shortcut = HotkeySpec.parse(spec), !shortcut.modifiers.isEmpty,
                  bindings[id] == nil, occupied.insert(shortcut).inserted else {
                FileHandle.standardError.write(Data("[Rayvy] Invalid or duplicate hotkey: \(spec) (\(id))\n".utf8))
                return
            }
            // Install a listener once per ID, but always dispatch the current configuration.
            let identifier = id.hasPrefix("app.") ? "hotkey." + id.dropFirst(4) : id
            let name = names[id] ?? KeyboardShortcuts.Name("rayvy." + identifier)
            if names[id] == nil {
                names[id] = name
                KeyboardShortcuts.onKeyDown(for: name) { [weak self] in self?.actions[id]?() }
            }
            actions[id] = action
            bindings[id] = spec
            setShortcut(shortcut, name)
        }
        bind("palette", config.launcher.hotkey, onTogglePalette)
        bind("clipboardHistory", config.clipboard.hotkey, onToggleClipboardHistory)
        for entry in config.hotkeys {
            bind("app." + entry.bundleID, entry.key) { AppLauncher.toggle(bundleID: entry.bundleID) }
        }
        for layout in WindowLayout.allCases {
            bind("window." + layout.rawValue, config.windowShortcuts[layout.rawValue] ?? layout.defaultShortcut) {
                WindowActions.apply(layout)
            }
        }
        for (direction, delta) in [("up", 5), ("down", -5)] {
            bind("brightness." + direction, config.brightnessShortcuts[direction] ?? "control+option+cmd+" + direction) {
                BrightnessController.shared.submit(.step(delta))
            }
        }
        for id in config.commandShortcuts.keys.sorted() {
            if let action = commands[id], let spec = config.commandShortcuts[id] { bind(id, spec, action) }
        }
    }

    func unregisterAll() {
        actions.removeAll()
        bindings.removeAll()
        for name in names.values { setShortcut(nil, name) }
    }
}
