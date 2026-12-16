import AppKit
import KeyboardShortcuts

@MainActor
final class PaletteViewModel {
    struct HotkeyCaptureState {
        let id: String
        let name: String
        let currentKey: String?
        var preview = ""
        var pending: (code: UInt16, spec: String)?
        var conflict: (id: String, spec: String)?
        var errorMessage: String?
    }

    private(set) var query: String = ""
    private(set) var sections: [(PaletteSection, [PaletteItem])] = []
    private(set) var selectedIndex: Int?
    var selectedID: String? { selectedItem?.id }
    enum Update { case rows, selection, icons }
    var onUpdate: ((Update) -> Void)?
    private struct SavedPage {
        let section: PaletteSection?
        let query: String
        let selection: String?
        let editor: DelayEditor?
        let actions: String?
        let actionIndex: Int
    }
    private var savedPage: SavedPage?
    private var previousQuery = ""
    private(set) var scopedSection: PaletteSection?
    private var actionQuery: String?
    var isActionMenuOpen: Bool { actionQuery != nil }
    var searchText: String { actionQuery ?? query }
    var filteredActions: [PaletteAction] {
        guard let actionQuery, let item = selectedItem else { return [] }
        let term = actionQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? item.actions : item.actions.filter { $0.title.localizedCaseInsensitiveContains(term) }
    }
    private(set) var actionMenuSelectedIndex = 0
    private(set) var hotkeyCapture: HotkeyCaptureState? {
        didSet { KeyboardShortcuts.isEnabled = hotkeyCapture == nil }
    }
    private var alerts: [PaletteItem] = []
    var canPaste: Bool { alerts.isEmpty }

    var showsSearch: Bool { hotkeyCapture == nil }
    var firstResultID: String? { sections.first(where: { $0.0 != .alerts })?.1.first?.id }
    var hasResults: Bool { firstResultID != nil }

    private let appIndex: AppIndex
    private let clipboardHistory: ClipboardHistory
    private let onQuitRayvy: () -> Void
    private let settingsItems = SettingsPage.pages.map { $0.item() }
    var clipboardShortcut: String? { directHotkeys["clipboardHistory"].map(HotkeySpec.display) }
    var autoQuit: [String: Int] = [:]
    private var directHotkeys: [String: String] = [:]
    /// Called after an action fires to dismiss the palette; passes whether the previously
    /// frontmost app should be reactivated (see `PaletteItem.dismissesToPreviousApp`).
    var pasteTarget: PasteTarget?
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
        savedPage = nil
        brightness = nil
        brightnessFailed = false
        applyingBrightness = false
        query = ""
        alerts = PermissionAlert.makeItems()
        if let index = commandItems.firstIndex(where: { $0.id == KeepAwake.commandID }) {
            commandItems[index] = withHotkey(KeepAwake.shared.item())
        }
        actionQuery = nil
        hotkeyCapture = nil
        editor = nil
        scopedSection = scopedToClipboard ? .clipboard : nil
        recomputeItems()
    }

    func switchScope(toClipboard: Bool) {
        let current = SavedPage(section: scopedSection, query: query, selection: selectedID,
                                editor: editor, actions: actionQuery, actionIndex: actionMenuSelectedIndex)
        let prior = savedPage
        reset(scopedToClipboard: toClipboard)
        savedPage = current
        guard let prior else { return }
        scopedSection = prior.section
        editor = prior.editor
        setQuery(prior.query)
        recomputeItems(keeping: prior.selection)
        if let actions = prior.actions, selectedID == prior.selection, selectedItem?.actions.isEmpty == false {
            actionQuery = actions
            actionMenuSelectedIndex = max(0, min(prior.actionIndex, filteredActions.count - 1))
            onUpdate?(.rows)
        }
    }

    func goBack() {
        if hotkeyCapture != nil { cancelHotkeyCapture() }
        else if isActionMenuOpen { closeActionMenu() }
        else if inAutoQuit { backFromAutoQuit() }
        else if scopedSection == .hotkeys { leaveHotkeys() }
        else { dismiss() }
    }

    // Update results in the same event as the edit, before a following Return.
    func setQuery(_ value: String) {
        if isActionMenuOpen {
            guard value != actionQuery else { return }
            actionQuery = value
            actionMenuSelectedIndex = 0
            onUpdate?(.rows)
            return
        }
        guard value != query else { return }
        let previous = brightnessRequest
        applyingBrightness = false
        brightnessFailed = false
        query = value
        if brightnessRequest == .read && previous != .read {
            brightness = nil
            BrightnessController.shared.submit(.read)
        }
        if let editor, value.isEmpty {
            recomputeItems(keeping: "delay.\(autoQuit[editor.id] ?? 0)")
        } else {
            recomputeItems()
        }
    }

    func updateHotkeys(_ bindings: [String: String]) {
        directHotkeys = bindings
        refreshApplications()
        if showsSearch && !isActionMenuOpen { recomputeItems(keeping: selectedID) }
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
        commandItems.append(PaletteItem(
            id: "system.manageAutoQuit", section: .commands, title: "Manage Auto Quit", subtitle: nil,
            icon: NSImage(systemSymbolName: "timer", accessibilityDescription: nil),
            searchTerms: "autoquit 自動終了", action: { [weak self] in self?.manageAutoQuit() }
        ))
        commandItems = commandItems.map(withHotkey)
    }

    private func withHotkey(_ item: PaletteItem) -> PaletteItem {
        guard !item.id.hasPrefix("system.quit.") else { return item }
        var result = item
        result.shortcut = directHotkeys[item.id].map(HotkeySpec.display) ?? item.shortcut
        result.actions += hotkeyActions(id: item.id, name: item.title)
        return result
    }

    func commandActions(showPalette: @escaping () -> Void) -> [String: () -> Void] {
        var actions: [String: () -> Void] = [:]
        for item in commandItems where !item.id.hasPrefix("system.quit.") && !item.id.hasPrefix("window.") {
            actions[item.id] = {
                if item.id == "system.manageHotkeys" || item.id == "system.manageAutoQuit" { showPalette() }
                item.action()
            }
        }
        for command in customCommands {
            actions[command.id] = { [weak self] in
                if let alias = command.alias {
                    showPalette()
                    self?.setQuery(alias + " ")
                } else {
                    command.run("")
                }
            }
        }
        return actions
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
        let directions = [("brightness.down", "Brightness Down"), ("brightness.up", "Brightness Up")]
        let keys = directions.compactMap { directHotkeys[$0.0].map(HotkeySpec.display) }
        let actions = directions.flatMap { hotkeyActions(id: $0.0, name: $0.1, prefix: $0.1 + " · ") }
        return PaletteItem(id: "system.brightness", section: .commands, title: title, subtitle: hint,
                           icon: NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil),
                           shortcut: request == .read && !keys.isEmpty ? keys.joined(separator: "   ") : nil,
                           brightnessLevel: level, actions: actions, action: { BrightnessController.shared.submit(request) })
    }

    var customCommands: [CustomCommand] = []

    private func customItem(_ command: CustomCommand) -> PaletteItem {
        withHotkey(PaletteItem(id: command.id, section: .commands, title: command.name, subtitle: command.description,
                    icon: NSImage(systemSymbolName: "terminal", accessibilityDescription: nil),
                    searchTerms: command.alias, shortcut: command.alias, dismissesToPreviousApp: false, action: {}))
    }

    private var appItems: [PaletteItem] = []
    private var commandItems: [PaletteItem] = []
    private var clipboardItems: [PaletteItem] = []

    private func recomputeItems(keeping id: String? = nil) {
        sections.removeAll(keepingCapacity: true)
        if !inAutoQuit && !alerts.isEmpty { sections.append((.alerts, alerts)) }
        func append(_ section: PaletteSection, _ items: [PaletteItem], limit: Int) {
            var rows: [PaletteItem] = []
            for item in items where PaletteSearch.matches(item, query: query) {
                rows.append(item)
                if rows.count == limit { break }
            }
            if !rows.isEmpty { sections.append((section, rows)) }
        }
        if scopedSection == .autoQuit {
            append(.autoQuit, ruleItems(), limit: autoQuit.count)
        } else if scopedSection == .delay {
            let choices = delayItems()
            if !choices.isEmpty { sections.append((.delay, choices)) }
        } else if scopedSection == .clipboard {
            append(.clipboard, clipboardItems, limit: clipboardItems.count)
        } else if scopedSection == .hotkeys {
            append(.hotkeys, makeHotkeyItems(), limit: Int.max)
        } else {
            // Explicit input actions lead, but never hide other matches.
            var results: [PaletteItem] = []
            if let command = customCommands.first(where: { $0.input(for: query) != nil }) {
                results.append(customItem(command))
            } else if let url = Self.webURL(query) {
                results.append(PaletteItem(id: "web.open", section: .commands, title: "Open URL",
                    subtitle: "既定のブラウザで開く", icon: NSImage(systemSymbolName: "globe", accessibilityDescription: nil),
                    dismissesToPreviousApp: false, action: { NSWorkspace.shared.open(url) }))
            } else if let position = NotificationCommand.position(query) {
                results.append(NotificationCommand.numberedItem(position))
            } else if let request = brightnessRequest {
                results.append(brightnessItem(request))
            }
            let firstID = results.first?.id
            let candidates = commandItems + customCommands.map(customItem) + settingsItems
            let ranked = AppUsage.shared.results(appItems, commands: candidates, query: query)
            results += ranked.filter { $0.id != firstID }
            if query.isEmpty { results = Array(results.prefix(15)) }
            if !results.isEmpty { sections.append((.results, results)) }
            append(.clipboard, clipboardItems, limit: query.isEmpty ? 5 : clipboardItems.count)
        }
        flatItems = sections.flatMap { $0.1 }
        selectedIndex = id.flatMap { id in flatItems.firstIndex { $0.id == id } }
            ?? (inAutoQuit ? (flatItems.isEmpty ? nil : 0) : (hasResults ? alerts.count : (query.isEmpty && !alerts.isEmpty ? 0 : nil)))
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
            actions += hotkeyActions(id: "app." + app.id, name: app.name)
            if AutoQuit.canConfigure(app.id) {
                let delay = autoQuit[app.id]
                let title = "Auto Quit (\(AutoQuitDelay.label(delay)))…"
                actions.append(PaletteAction(id: "autoQuit", title: title) { [weak self] in
                    self?.editDelay(id: app.id, name: app.name)
                })
            }

            return PaletteItem(
                id: "app.\(app.id)",
                section: .applications,
                title: app.name,
                subtitle: nil,
                searchTerms: app.searchTerms,
                shortcut: directHotkeys["app." + app.id].flatMap(HotkeySpec.parse)?.description,
                loadIcon: { app.icon },
                actions: actions,
                action: { [weak self] in AppLauncher.launch(app, query: self?.query ?? "") }
            )
        }
    }

    var playbackProtection: [String: Bool] = [:]
    var saveAutoQuit: (Int?, String, Bool) throws -> Void = { seconds, id, protect in
        try ConfigWriter.setAutoQuit(seconds: seconds, bundleID: id, protectPlayback: protect)
    }
    private struct DelayEditor {
        let id: String
        let name: String
        let fromList: Bool
        let query: String
        var protect: Bool
        var custom = false
        var failed = false
    }
    private var editor: DelayEditor?
    var inAutoQuit: Bool { scopedSection == .autoQuit || scopedSection == .delay }
    var autoQuitPrompt: String? {
        if let editor {
            return editor.custom ? "Enter a duration · 90s, 3m, 1h" : "Type a duration · 90s, 3m, 1h"
        }
        return scopedSection == .autoQuit ? "Search Auto Quit apps…" : nil
    }
    var autoQuitHeading: String? {
        guard let editor else { return nil }
        return editor.failed ? "Could not save config.toml · Try again" : "Auto Quit · " + editor.name
    }

    private func manageAutoQuit() {
        previousQuery = query
        query = ""
        scopedSection = .autoQuit
        recomputeItems()
    }

    func editDelay(id: String, name: String) {
        editor = DelayEditor(id: id, name: name, fromList: scopedSection == .autoQuit,
                             query: query, protect: playbackProtection[id] ?? false)
        scopedSection = .delay
        query = ""
        recomputeItems(keeping: "delay.\(autoQuit[id] ?? 0)")
    }

    func backFromAutoQuit() {
        if let current = editor {
            if !query.isEmpty || current.custom {
                query = ""
                editor?.custom = false
                editor?.failed = false
                recomputeItems(keeping: "delay.\(autoQuit[current.id] ?? 0)")
                return
            }
            editor = nil
            scopedSection = current.fromList ? .autoQuit : nil
            query = current.query
            recomputeItems(keeping: (current.fromList ? "rule." : "app.") + current.id)
        } else {
            scopedSection = nil
            query = previousQuery
            recomputeItems(keeping: "system.manageAutoQuit")
        }
    }

    private func ruleItems() -> [PaletteItem] {
        let apps = Dictionary(appIndex.apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return autoQuit.map { id, seconds in
            let app = apps[id]
            let name = app?.name ?? id
            return PaletteItem(id: "rule." + id, section: .autoQuit, title: name,
                               subtitle: playbackProtection[id] == true ? "Skip during playback" : nil,
                               searchTerms: id, shortcut: AutoQuitDelay.label(seconds), loadIcon: { app?.icon },
                               action: { [weak self] in self?.editDelay(id: id, name: name) })
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func delayItems() -> [PaletteItem] {
        guard let editor else { return [] }
        let current = autoQuit[editor.id] ?? 0
        func choice(_ seconds: Int) -> PaletteItem {
            let symbol = seconds == current ? "checkmark.circle.fill" : "circle"
            return PaletteItem(id: "delay.\(seconds)", section: .delay,
                               title: AutoQuitDelay.label(seconds == 0 ? nil : seconds), subtitle: nil,
                               icon: NSImage(systemSymbolName: symbol, accessibilityDescription: seconds == current ? "Selected" : nil),
                               action: { [weak self] in self?.applyDelay(seconds) })
        }
        if !query.isEmpty || editor.custom {
            if let seconds = AutoQuitDelay.parse(query) { return [choice(seconds)] }
            return []
        }
        var values = [0] + AutoQuitDelay.presets
        if current > 0 && !values.contains(current) { values.append(current); values.sort() }
        var items = values.map(choice)
        items.append(PaletteItem(id: "delay.custom", section: .delay, title: "Custom…", subtitle: "Type seconds, minutes or hours",
                                 icon: NSImage(systemSymbolName: "timer", accessibilityDescription: nil),
                                 action: { [weak self] in
            self?.editor?.custom = true
            self?.recomputeItems()
        }))
        items.insert(PaletteItem(id: "delay.playback", section: .delay, title: "Skip during playback",
                                 subtitle: current == 0 ? "Choose a delay to apply this preference" : "Audio output or display kept awake",
                                 icon: NSImage(systemSymbolName: "play.circle", accessibilityDescription: nil),
                                 shortcut: editor.protect ? "On" : "Off", action: { [weak self] in
            guard let self else { return }
            self.editor?.protect.toggle()
            if current > 0 { self.applyDelay(current, stay: true) }
            else { self.recomputeItems(keeping: "delay.playback") }
        }), at: 0)
        return items
    }

    private func applyDelay(_ seconds: Int, stay: Bool = false) {
        guard let current = editor else { return }
        let value = seconds == 0 ? nil : seconds
        do {
            if autoQuit[current.id] != value || (value != nil && playbackProtection[current.id] != current.protect) {
                try saveAutoQuit(value, current.id, current.protect)
                autoQuit[current.id] = value
                playbackProtection[current.id] = value == nil ? nil : current.protect
                refreshApplications()
            }
        } catch {
            editor?.failed = true
            if stay { editor?.protect.toggle() }
            recomputeItems(keeping: selectedID)
            return
        }
        editor?.failed = false
        if stay {
            recomputeItems(keeping: "delay.playback")
        } else if current.fromList {
            query = ""
            editor?.custom = false
            backFromAutoQuit()
        } else {
            dismiss()
        }
    }

    func leaveHotkeys() {
        scopedSection = nil
        query = previousQuery
        recomputeItems(keeping: "system.manageHotkeys")
    }

    private func makeHotkeyItems() -> [PaletteItem] {
        let apps = Dictionary(appIndex.apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let commands = commandItems + customCommands.map(customItem)
        let brightness = ["brightness.up": "Brightness Up", "brightness.down": "Brightness Down"]
        let builtins = ["palette": "Rayvy Launcher", "clipboardHistory": "Clipboard History"]
        return Set(directHotkeys.keys).union(builtins.keys).map { id -> PaletteItem in
            let key = directHotkeys[id] ?? ""
            let bundle = id.hasPrefix("app.") ? String(id.dropFirst(4)) : nil
            let app = bundle.flatMap { apps[$0] }
            let command = commands.first { $0.id == id }
            let name = builtins[id] ?? app?.name ?? bundle ?? command?.title ?? brightness[id] ?? id
            let label = key.isEmpty ? "Unassigned" : HotkeySpec.display(key)
            return PaletteItem(
                id: "hotkey." + id, section: .hotkeys, title: name,
                subtitle: app == nil ? nil : bundle, icon: command?.icon, searchTerms: "\(key) \(label)", shortcut: label,
                loadIcon: { app?.icon }, actions: hotkeyActions(id: id, name: name),
                action: { [weak self] in self?.toggleActionMenu() }
            )
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func hotkeyActions(id: String, name: String, prefix: String = "") -> [PaletteAction] {
        var actions: [PaletteAction] = []
        let hotkeyActionTitle = directHotkeys[id].map { "Change Hotkey (\(HotkeySpec.display($0)))…" } ?? "Assign Hotkey…"
        actions.append(PaletteAction(id: "assignHotkey", title: prefix + hotkeyActionTitle) { [weak self] in
            self?.beginHotkeyCapture(id: id, name: name)
        })

        if directHotkeys[id] != nil {
            actions.append(PaletteAction(id: "removeHotkey", title: prefix + "Remove Hotkey") { [weak self] in
                do {
                    try self?.saveDirectHotkey(nil, id: id)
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
                    if AccessibilityPermission.ensureTrust() { self?.pasteTarget?.paste() }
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
        if let command = customCommands.first(where: { $0.id == item.id }) {
            let input = command.input(for: query) ?? ""
            if let alias = command.alias, input.isEmpty {
                setQuery(alias + " ")
                return
            }
            dismiss()
            command.run(input)
            return
        }
        if item.id == "system.brightness", let request = brightnessRequest {
            if request == .read && brightness != nil { dismiss(); return }
            guard !applyingBrightness else { return }
            applyingBrightness = request != .read
            brightnessFailed = false
            recomputeItems(keeping: item.id)
            item.action()
            return
        }
        if inAutoQuit { item.action(); return }
        let scope = scopedSection
        if item.section == .settings || commandItems.contains(where: { $0.id == item.id }) {
            AppUsage.shared.record(id: item.id, query: query)
        }
        item.action()
        guard scopedSection == scope, !isActionMenuOpen else { return }
        onActivate?(item.dismissesToPreviousApp)
    }

    func dismiss() {
        onActivate?(true)
    }

    /// Opens (or closes, if already open) the ⌘K action menu for the selected item. No-ops for
    /// items with no secondary actions.
    func toggleActionMenu() {
        guard let item = selectedItem, !item.actions.isEmpty else { return }
        actionQuery = isActionMenuOpen ? nil : ""
        actionMenuSelectedIndex = 0
        onUpdate?(.rows)
    }

    func closeActionMenu() {
        actionQuery = nil
        onUpdate?(.rows)
    }

    func moveActionSelection(by offset: Int) {
        let count = filteredActions.count
        guard count > 0 else { return }
        actionMenuSelectedIndex = min(max(actionMenuSelectedIndex + offset, 0), count - 1)
        onUpdate?(.selection)
    }

    func activateActionMenuSelection() {
        let actions = filteredActions
        guard let item = selectedItem, actions.indices.contains(actionMenuSelectedIndex) else { return }
        let action = actions[actionMenuSelectedIndex]
        actionQuery = nil
        action.perform()
        // "Assign Hotkey…" leaves the palette open in capture mode instead of dismissing it, so
        // skip the usual close-on-action behavior when it just opened the capture screen.
        if !inAutoQuit && hotkeyCapture == nil && item.section != .hotkeys {
            onActivate?(action.dismissesToPreviousApp)
        }
    }

    /// Opens the "Assign Hotkey…" screen in place of the results list, replacing the ⌘K action
    /// menu. `PaletteWindowController`'s key monitor routes the next key event to
    /// `handleHotkeyCapture(event:)` instead of normal palette navigation while this is non-nil.
    func beginHotkeyCapture(id: String, name: String) {
        actionQuery = nil
        hotkeyCapture = HotkeyCaptureState(id: id, name: name, currentKey: directHotkeys[id],
                                           preview: HotkeySpec.modifierLabel(NSEvent.modifierFlags))
        onUpdate?(.rows)
    }

    func cancelHotkeyCapture() {
        hotkeyCapture = nil
        onUpdate?(.rows)
    }

    // Record the combination at key-down, even if a modifier is released first.
    func handleHotkeyCapture(event: NSEvent) {
        guard var capture = hotkeyCapture else { return }
        let modifiers = HotkeySpec.modifierLabel(event.modifierFlags)
        switch event.type {
        case .flagsChanged:
            guard capture.pending == nil else { return }
            if capture.conflict == nil { capture.preview = modifiers }
        case .keyDown:
            guard !event.isARepeat else { return }
            if event.keyCode == 53 && modifiers.isEmpty {
                cancelHotkeyCapture()
                return
            }
            if modifiers.isEmpty, [36, 76].contains(event.keyCode), capture.conflict != nil {
                confirmTransfer()
                return
            }
            capture.conflict = nil
            guard capture.pending == nil, let shortcut = KeyboardShortcuts.Shortcut(event: event) else { return }
            capture.preview = shortcut.description
            if modifiers.isEmpty {
                capture.errorMessage = "Add a modifier key (⌘⌥⌃⇧)"
            } else if let owner = directHotkeys.first(where: { $0.key != capture.id && HotkeySpec.parse($0.value) == shortcut }) {
                let name = makeHotkeyItems().first { $0.id == "hotkey." + owner.key }?.title ?? owner.key
                capture.conflict = (owner.key, owner.value)
                capture.errorMessage = "Assigned to " + name + " · Return to move"
            } else if let spec = HotkeySpec.describe(shortcut) {
                capture.errorMessage = nil
                capture.pending = (event.keyCode, spec)
            } else {
                capture.errorMessage = "Unsupported key"
            }
        case .keyUp:
            if let pending = capture.pending {
                guard event.keyCode == pending.code else { return }
                do {
                    try saveDirectHotkey(pending.spec, id: capture.id)
                    return
                } catch {
                    capture.errorMessage = "Failed to save config.toml"
                    capture.pending = nil
                }
            }
            if capture.conflict == nil { capture.preview = modifiers }
        default:
            return
        }
        hotkeyCapture = capture
        onUpdate?(.rows)
    }

    func confirmTransfer() {
        guard let capture = hotkeyCapture, let conflict = capture.conflict else { return }
        guard directHotkeys[conflict.id] == conflict.spec else {
            hotkeyCapture?.conflict = nil
            hotkeyCapture?.errorMessage = "Assignment changed. Press the keys again."
            return
        }
        do {
            try saveDirectHotkey(conflict.spec, id: capture.id, replacing: conflict.id)
        } catch {
            hotkeyCapture?.errorMessage = "Failed to save config.toml"
        }
    }

    private func saveDirectHotkey(_ key: String?, id: String, replacing owner: String? = nil) throws {
        try ConfigWriter.setHotkey(key, id: id, replacing: owner)
        if let owner { directHotkeys[owner] = nil }
        directHotkeys[id] = key
        refreshApplications()
        hotkeyCapture = nil
        recomputeItems(keeping: selectedID)
    }
}
