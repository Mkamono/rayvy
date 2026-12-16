import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config: Config = .default
    private let appIndex = AppIndex()
    private lazy var clipboardHistory = ClipboardHistory(maxItems: config.clipboard.maxItems)
    private lazy var clipboardMonitor = ClipboardMonitor(
        history: clipboardHistory,
        isEnabled: config.clipboard.enabled,
        excludedBundleIDs: config.clipboard.excludedBundleIDs
    )
    private let autoQuit = AutoQuit()
    private let hotkeyManager = HotkeyManager()
    private var configWatcher: ConfigWatcher?
    private lazy var paletteWindowController = PaletteWindowController(
        appIndex: appIndex,
        clipboardHistory: clipboardHistory,
        onQuitRayvy: { NSApp.terminate(nil) }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        config = ConfigLoader.loadOrCreateDefault()

        // Force lazy properties (which capture `config`) to initialize with the loaded config
        // before anything else touches them.
        _ = clipboardHistory
        _ = clipboardMonitor
        _ = paletteWindowController

        clipboardMonitor.start()
        applyConfig(config, initial: true)

        let watcher = ConfigWatcher { [weak self] newConfig in
            self?.applyConfig(newConfig)
        }
        watcher.onPendingChange = { [weak self] in self?.autoQuit.configChanging() }
        watcher.start()
        configWatcher = watcher
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !paletteWindowController.isVisible { paletteWindowController.show() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardMonitor.stop()
        clipboardHistory.flush()
        AppUsage.shared.flush()
        hotkeyManager.unregisterAll()
        configWatcher?.stop()
    }

    private func applyConfig(_ newConfig: Config, initial: Bool = false) {
        let refreshKeys = !newConfig.hasSameHotkeys(as: config)
        config = newConfig

        clipboardHistory.maxItems = newConfig.clipboard.maxItems
        clipboardMonitor.isEnabled = newConfig.clipboard.enabled
        clipboardMonitor.excludedBundleIDs = Set(newConfig.clipboard.excludedBundleIDs)

        if initial || refreshKeys {
            let commands = paletteWindowController.commandActions(newConfig.commands)
            hotkeyManager.register(
                config: newConfig,
                onTogglePalette: { [weak self] in self?.paletteWindowController.toggle() },
                onToggleClipboardHistory: { [weak self] in self?.paletteWindowController.toggle(scopedToClipboard: true) },
                commands: commands
            )
        }
        autoQuit.update(config.autoQuit, playback: config.playbackProtection)
        paletteWindowController.updateConfig(config, bindings: hotkeyManager.bindings)
    }
}
