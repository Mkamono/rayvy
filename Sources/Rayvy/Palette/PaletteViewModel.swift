import AppKit
import KeyboardShortcuts

@MainActor
final class PaletteViewModel {
    /// State for the "Assign Hotkey…" screen (opened from an app's ⌘K action menu). Holds the
    /// bundle ID being assigned, its current key spec (if any) for display, and a transient
    /// validation error shown after an unusable key press.
    struct HotkeyCaptureState {
        let bundleID: String
        let appName: String
        var currentKey: String?
        var errorMessage: String?
    }

    private(set) var query: String = ""
    private(set) var sections: [(PaletteSection, [PaletteItem])] = []
    private(set) var selectedIndex: Int?
    var selectedID: String? { selectedItem?.id }
    enum Update { case rows, selection, icons }
    var onUpdate: ((Update) -> Void)?
    private var previousQuery = ""
    private(set) var scopedSection: PaletteSection?
    private(set) var isActionMenuOpen = false
    private(set) var actionMenuSelectedIndex = 0
    private(set) var hotkeyCapture: HotkeyCaptureState?
    private var alerts: [PaletteItem] = []
    var canPaste: Bool { alerts.isEmpty }

    var showsSearch: Bool { !isActionMenuOpen && hotkeyCapture == nil }
    var firstResultID: String? { sections.first(where: { $0.0 != .alerts })?.1.first?.id }
    var hasResults: Bool { firstResultID != nil }

    private let appIndex: AppIndex
    private let clipboardHistory: ClipboardHistory
    private let onQuitRayvy: () -> Void
    /// bundle ID -> configured Direct Hotkey spec, kept in sync with `Config.hotkeys` by
    /// `PaletteWindowController.updateConfig(_:)` so "Assign Hotkey…" can show the current binding.
    private let settingsItems = SettingsPage.pages.map { $0.item() }
    private var shortcutLabels: [String: String] = [:]
    var clipboardShortcut: String? { shortcutLabels["clipboard"] }
    var autoQuit: [String: Int] = [:]
    private var directHotkeys: [String: String] = [:]
    /// Called after an action fires to dismiss the palette; passes whether the previously
    /// frontmost app should be reactivated (see `PaletteItem.dismissesToPreviousApp`).
    var onActivate: ((Bool) -> Void)?
    var onArrangeWindow: ((WindowLayout) -> Void)?

    init(appIndex: AppIndex, clipboardHistory: ClipboardHistory, onQuitRayvy: @escaping () -> Void) {
        self.appIndex = appIndex
        self.clipboardHistory = clipboardHistory
        self.onQuitRayvy = onQuitRayvy
        BrightnessController.shared.onResult = { [weak self] request, result in
            guard let self, let active = self.brightnessRequest else { return }
            if case .set = active {
                guard request == active, self.applyingBrightness else { return }
                self.applyingBrightness = false
                if result != nil {
                    self.dismiss()
                    return
                }
            }
            self.brightness = result
            self.brightnessFailed = result == nil
            self.recomputeItems(keeping: self.selectedID)
        }
        refreshApplications()
        clipboardItems = makeClipboardItems()
        clipboardHistory.onChange = { [weak self] in
            guard let self else { return }
            self.clipboardItems = self.makeClipboardItems()
        }
        appIndex.onRefresh = { [weak self] in self?.refreshApplications() }
        appIndex.onIconsReady = { [weak self] in self?.onUpdate?(.icons) }
    }

    /// Each opening starts a new selection. Pass `scopedToClipboard: true`
    /// for the Clipboard History hotkey, which opens straight into a clipboard-only view.
    func reset(scopedToClipboard: Bool = false) {
        brightness = nil
        brightnessFailed = false
        applyingBrightness = false
        query = ""
        alerts = PermissionAlert.makeItems()
        if let index = commandItems.firstIndex(where: { $0.id == KeepAwake.commandID }) {
            commandItems[index] = KeepAwake.shared.item()
            commandItems[index].shortcut = shortcutLabels[KeepAwake.commandID]
        }
        isActionMenuOpen = false
        hotkeyCapture = nil
        scopedSection = scopedToClipboard ? .clipboard : nil
        recomputeItems()
    }

    // Update results in the same event as the edit, before a following Return.
    func setQuery(_ value: String) {
        guard value != query else { return }
        let previous = brightnessRequest
        applyingBrightness = false
        brightnessFailed = false
        query = value
        if brightnessRequest == .read && previous != .read {
            brightness = nil
            BrightnessController.shared.submit(.read)
        }
        recomputeItems()
    }

    /// Keeps the "Assign Hotkey…" action's displayed current binding in sync with `Config`.
    /// Called by `PaletteWindowController.updateConfig(_:)` on load and every hot-reload.
    func updateDirectHotkeys(_ entries: [HotkeyEntry], labels: [String: String] = [:]) {
        shortcutLabels = labels
        directHotkeys = Dictionary(entries.map { ($0.bundleID, $0.key) }, uniquingKeysWith: { _, latest in latest })
        refreshApplications()
        if showsSearch { recomputeItems(keeping: selectedID) }
    }

    // Keep the displayed rows stable while the user is choosing an action.
    // The next edit/open reads the latest snapshot, including workspace events.
    func refreshApplications() {
        let running = SystemActions.runningApplications()
        appItems = makeAppItems(runningBundleIDs: Set(running.compactMap(\.bundleIdentifier)))
        commandItems = SystemCommand.makeItems(runningApps: running, onQuitRayvy: onQuitRayvy, onManageHotkeys: { [weak self] in
            guard let self else { return }
            self.previousQuery = self.query
            self.query = ""
            self.scopedSection = .hotkeys
            self.recomputeItems()
        }) { [weak self] layout in
            self?.onArrangeWindow?(layout)
        }
        for index in commandItems.indices {
            commandItems[index].shortcut = shortcutLabels[commandItems[index].id]
        }
    }

    private var brightnessRequest: MonitorBrightness.Request? {
        scopedSection == nil ? MonitorBrightness.Request.parse(query) : nil
    }
    private var brightness: Int?
    private var applyingBrightness = false
    private var brightnessFailed = false

    func adjustBrightness(by delta: Int) -> Bool {
        guard selectedID == "system.brightness", brightnessRequest == .read else { return false }
        BrightnessController.shared.submit(.step(delta))
        return true
    }

    private func brightnessItem(_ request: MonitorBrightness.Request) -> PaletteItem {
        let title: String
        let hint: String
        let level: Int?
        if case .set(let percent) = request {
            title = "Set Brightness to \(percent)%"
            hint = applyingBrightness ? "Applying…" :
                (brightnessFailed ? "Could not verify · Return to retry" : "Return to apply")
            level = percent
        } else {
            title = brightness.map { "Brightness   \($0)%" } ?? "Brightness"
            hint = brightnessFailed ? "Display unavailable · Return to retry" :
                (brightness == nil ? "Reading display…" : "←  →   Adjust by 5%    ·    brightness 80")
            level = brightness
        }
        let keys = ["brightness.down", "brightness.up"].compactMap { shortcutLabels[$0] }
        return PaletteItem(id: "system.brightness", section: .commands, title: title, subtitle: hint,
                           icon: NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil),
                           shortcut: request == .read && !keys.isEmpty ? keys.joined(separator: "   ") : nil,
                           brightnessLevel: level, action: { BrightnessController.shared.submit(request) })
    }

    private var appItems: [PaletteItem] = []
    private var commandItems: [PaletteItem] = []
    private var clipboardItems: [PaletteItem] = []

    private func recomputeItems(keeping id: String? = nil) {
        sections.removeAll(keepingCapacity: true)
        if !alerts.isEmpty { sections.append((.alerts, alerts)) }
        func append(_ section: PaletteSection, _ items: [PaletteItem], limit: Int) {
            var rows: [PaletteItem] = []
            for item in items where PaletteSearch.matches(item, query: query) {
                rows.append(item)
                if rows.count == limit { break }
            }
            if !rows.isEmpty { sections.append((section, rows)) }
        }
        if scopedSection == .clipboard {
            append(.clipboard, clipboardItems, limit: clipboardItems.count)
        } else if scopedSection == .hotkeys {
            append(.hotkeys, makeHotkeyItems(), limit: directHotkeys.count)
        } else if let request = brightnessRequest {
            sections.append((.commands, [brightnessItem(request)]))
        } else {
            let apps = AppUsage.shared.results(appItems, query: query)
            if !apps.isEmpty { sections.append((.applications, apps)) }
            append(.commands, commandItems, limit: 5)
            if !query.isEmpty {
                if ["settings", "system settings"].contains(query.lowercased()) {
                    sections.append((.settings, settingsItems))
                } else {
                    append(.settings, settingsItems, limit: settingsItems.count)
                }
            }
            append(.clipboard, clipboardItems, limit: 5)
        }
        flatItems = sections.flatMap { $0.1 }
        selectedIndex = id.flatMap { id in flatItems.firstIndex { $0.id == id } }
            ?? (hasResults ? alerts.count : (query.isEmpty && !alerts.isEmpty ? 0 : nil))
        onUpdate?(.rows)
    }

    private func makeAppItems(runningBundleIDs: Set<String>) -> [PaletteItem] {
        appIndex.apps.map { app -> PaletteItem in
            var actions: [PaletteAction] = []
            if runningBundleIDs.contains(app.id) {
                actions.append(PaletteAction(id: "quit", title: "Quit \(app.name)") {
                    guard let running = SystemActions.runningApplications().first(where: { $0.bundleIdentifier == app.id }) else { return }
                    SystemActions.quit(running)
                })
            }
            actions.append(PaletteAction(id: "reveal", title: "Reveal in Finder", dismissesToPreviousApp: false) {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
            })
            actions.append(PaletteAction(id: "copyBundleID", title: "Copy Bundle ID") {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(app.id, forType: .string)
            })
            actions += hotkeyActions(bundleID: app.id, name: app.name)
            if AutoQuit.canConfigure(app.id) {
                let delay = autoQuit[app.id]
                let title = "Auto Quit (\(AutoQuitDialog.label(delay)))…"
                actions.append(PaletteAction(id: "autoQuit", title: title, dismissesToPreviousApp: false) {
                    DispatchQueue.main.async {
                        AutoQuitDialog.show(name: app.name, bundleID: app.id, current: delay)
                    }
                })
            }

            return PaletteItem(
                id: "app.\(app.id)",
                section: .applications,
                title: app.name,
                subtitle: nil,
                shortcut: directHotkeys[app.id].flatMap(HotkeySpec.parse)?.description,
                loadIcon: { app.icon },
                actions: actions,
                action: { [weak self] in AppLauncher.launch(app, query: self?.query ?? "") }
            )
        }
    }

    func leaveHotkeys() {
        scopedSection = nil
        query = previousQuery
        recomputeItems(keeping: "system.manageHotkeys")
    }

    private func makeHotkeyItems() -> [PaletteItem] {
        let apps = Dictionary(appIndex.apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return directHotkeys.map { bundleID, key in
            let app = apps[bundleID]
            let name = app?.name ?? bundleID
            let label = HotkeySpec.display(key)
            return PaletteItem(
                id: "hotkey.\(bundleID)", section: .hotkeys, title: name,
                subtitle: app == nil ? nil : bundleID, searchTerms: "\(key) \(label)", shortcut: label,
                loadIcon: { app?.icon }, actions: hotkeyActions(bundleID: bundleID, name: name),
                action: { [weak self] in self?.toggleActionMenu() }
            )
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func hotkeyActions(bundleID: String, name: String) -> [PaletteAction] {
        var actions: [PaletteAction] = []
        let hotkeyActionTitle = directHotkeys[bundleID].map { "Change Hotkey (\(HotkeySpec.display($0)))…" } ?? "Assign Hotkey…"
        actions.append(PaletteAction(id: "assignHotkey", title: hotkeyActionTitle) { [weak self] in
            self?.beginHotkeyCapture(bundleID: bundleID, appName: name)
        })

        if directHotkeys[bundleID] != nil {
            actions.append(PaletteAction(id: "removeHotkey", title: "Remove Hotkey") { [weak self] in
                do {
                    try self?.saveDirectHotkey(nil, bundleID: bundleID)
                } catch {
                    let alert = NSAlert()
                    alert.messageText = "Could not remove hotkey"
                    alert.informativeText = "Failed to save config.toml"
                    alert.runModal()
                }
            })
        }
        return actions
    }

    static func webURL(_ text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = value.prefix(8).lowercased()
        guard prefix == "https://" || prefix.hasPrefix("http://"),
              value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: value), url.host?.isEmpty == false else { return nil }
        return url
    }

    private func makeClipboardItems() -> [PaletteItem] {
        let icon = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        return clipboardHistory.items.map { item -> PaletteItem in
            var actions: [PaletteAction] = []
            if let url = Self.webURL(item.text) {
                actions.append(PaletteAction(id: "openURL", title: "Open URL", dismissesToPreviousApp: false) {
                    NSWorkspace.shared.open(url)
                })
            }
            actions.append(PaletteAction(id: "remove", title: "Remove from History") { [weak self] in
                self?.clipboardHistory.remove(item)
                self?.recomputeItems()
            })
            return PaletteItem(
                id: "clipboard.\(item.id)", section: .clipboard, title: item.text, subtitle: nil,
                icon: icon, actions: actions,
                action: { [weak self] in
                    self?.clipboardHistory.recopy(item)
                    PasteSimulator.pasteIntoFrontmostApp()
                }
            )
        }
    }

    private var flatItems: [PaletteItem] = []
    var selectedItem: PaletteItem? { selectedIndex.map { flatItems[$0] } }

    func select(_ index: Int) {
        guard flatItems.indices.contains(index), selectedIndex != index else { return }
        selectedIndex = index
        onUpdate?(.selection)
    }

    func moveSelection(by offset: Int) {
        let current = selectedIndex ?? (offset > 0 ? -1 : flatItems.count)
        select(min(max(current + offset, 0), flatItems.count - 1))
    }

    func activateSelected() {
        guard let item = selectedItem else { return }
        if item.id == "system.brightness", let request = brightnessRequest {
            if request == .read && brightness != nil { dismiss(); return }
            guard !applyingBrightness else { return }
            applyingBrightness = request != .read
            brightnessFailed = false
            recomputeItems(keeping: item.id)
            item.action()
            return
        }
        let scope = scopedSection
        item.action()
        guard scopedSection == scope, !isActionMenuOpen else { return }
        onActivate?(item.dismissesToPreviousApp)
    }

    func dismiss() {
        onActivate?(true)
    }

    /// Opens (or closes, if already open) the ⌘K action menu for the selected item. No-ops for
    /// items with no secondary actions (currently: system commands).
    func toggleActionMenu() {
        guard let item = selectedItem, !item.actions.isEmpty else { return }
        isActionMenuOpen.toggle()
        actionMenuSelectedIndex = 0
        onUpdate?(.rows)
    }

    func closeActionMenu() {
        isActionMenuOpen = false
        onUpdate?(.rows)
    }

    func moveActionSelection(by offset: Int) {
        guard let item = selectedItem, !item.actions.isEmpty else { return }
        let count = item.actions.count
        actionMenuSelectedIndex = min(max(actionMenuSelectedIndex + offset, 0), count - 1)
        onUpdate?(.selection)
    }

    func activateActionMenuSelection() {
        guard let item = selectedItem, item.actions.indices.contains(actionMenuSelectedIndex) else { return }
        let action = item.actions[actionMenuSelectedIndex]
        isActionMenuOpen = false
        action.perform()
        // "Assign Hotkey…" leaves the palette open in capture mode instead of dismissing it, so
        // skip the usual close-on-action behavior when it just opened the capture screen.
        if hotkeyCapture == nil && item.section != .hotkeys {
            onActivate?(action.dismissesToPreviousApp)
        }
    }

    /// Opens the "Assign Hotkey…" screen in place of the results list, replacing the ⌘K action
    /// menu. `PaletteWindowController`'s key monitor routes the next key event to
    /// `handleHotkeyCapture(event:)` instead of normal palette navigation while this is non-nil.
    func beginHotkeyCapture(bundleID: String, appName: String) {
        isActionMenuOpen = false
        hotkeyCapture = HotkeyCaptureState(bundleID: bundleID, appName: appName, currentKey: directHotkeys[bundleID], errorMessage: nil)
        onUpdate?(.rows)
    }

    func cancelHotkeyCapture() {
        hotkeyCapture = nil
        onUpdate?(.rows)
    }

    /// Validates the pressed key combo and, if usable, writes it to `config.toml` as `bundleID`'s
    /// Direct Hotkey. An unusable combo (no modifier, or a key `HotkeySpec` doesn't recognize)
    /// shows an inline error and keeps capturing rather than closing the screen.
    func handleHotkeyCapture(event: NSEvent) {
        guard var capture = hotkeyCapture else { return }

        guard let shortcut = KeyboardShortcuts.Shortcut(event: event) else { return }

        guard !shortcut.modifiers.isEmpty else {
            capture.errorMessage = "Add a modifier key (\u{2318}\u{2325}\u{2303}\u{21e7})"
            hotkeyCapture = capture
            onUpdate?(.rows)
            return
        }

        guard let spec = HotkeySpec.describe(shortcut) else {
            capture.errorMessage = "Unsupported key"
            hotkeyCapture = capture
            onUpdate?(.rows)
            return
        }

        do {
            try saveDirectHotkey(spec, bundleID: capture.bundleID)
        } catch {
            capture.errorMessage = "Failed to save config.toml"
            hotkeyCapture = capture
            onUpdate?(.rows)
        }
    }

    private func saveDirectHotkey(_ key: String?, bundleID: String) throws {
        try ConfigWriter.setDirectHotkey(key: key, bundleID: bundleID)
        directHotkeys[bundleID] = key
        refreshApplications()
        hotkeyCapture = nil
        recomputeItems(keeping: selectedID)
    }
}
