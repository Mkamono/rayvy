import AppKit

/// A borderless `NSPanel` normally can't become the key window (Apple's default is `false` unless
/// the panel is titled), which would leave the search field unable to receive keyboard focus.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Owns the borderless floating panel that hosts the Command Palette, and the show/hide
/// choreography: activate Rayvy + focus the search field and switch to Roman input on show,
/// restore the previously frontmost app and input source on hide (Spotlight-style).
@MainActor
final class PaletteWindowController: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private let viewModel: PaletteViewModel
    private var previouslyActiveApp: NSRunningApplication?
    private var previousInputSourceID: String?
    private var keyEventMonitor: Any?
    private let palette: PaletteView
    // Guards against `hide()` re-entering itself: ordering the panel out below can synchronously
    // trigger `windowDidResignKey`, which would otherwise call back into `hide()` mid-call and
    // null out `previouslyActiveApp` before the outer call gets to read it.
    private var isHiding = false

    var isVisible: Bool { panel.isVisible }

    init(appIndex: AppIndex, clipboardHistory: ClipboardHistory, onQuitRayvy: @escaping () -> Void) {
        let viewModel = PaletteViewModel(
            appIndex: appIndex,
            clipboardHistory: clipboardHistory,
            onQuitRayvy: onQuitRayvy
        )
        self.viewModel = viewModel

        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: PaletteLayout.width, height: PaletteLayout.height),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let backdrop = NSVisualEffectView(frame: NSRect(origin: .zero, size: panel.frame.size))
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = PaletteLayout.cornerRadius
        backdrop.layer?.cornerCurve = .continuous
        backdrop.layer?.masksToBounds = true

        palette = PaletteView(viewModel: viewModel)
        backdrop.addSubview(palette)
        panel.contentView = backdrop
        self.panel = panel

        super.init()

        panel.delegate = self
        viewModel.onArrangeWindow = { [weak self] layout in
            guard let target = self?.previouslyActiveApp else { return }
            // Let the palette close and reactivate the target before querying its focused window.
            DispatchQueue.main.async { WindowActions.apply(layout, to: target) }
        }

        viewModel.onActivate = { [weak self] dismissesToPreviousApp in
            self?.hide(restorePreviousApp: dismissesToPreviousApp)
        }

        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.didWakeNotification] {
            center.addObserver(self, selector: #selector(workspaceChanged(_:)), name: event, object: nil)
        }
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        viewModel.refreshApplications()
    }

    /// Clicking outside the panel (or ⌘-Tabbing away) makes another window key, which resigns key
    /// status from `panel` — treat that the same as an explicit dismiss. Doesn't restore the
    /// previously-frontmost app: whatever the user clicked on is already frontmost, and reactivating
    /// it would fight that.
    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible else { return }
        hide(restorePreviousApp: false)
    }

    func commandActions(_ commands: [CustomCommand]) -> [String: () -> Void] {
        viewModel.customCommands = CustomCommand.available(commands)
        return viewModel.commandActions { [weak self] in
            guard let self else { return }
            if self.isVisible { self.viewModel.reset() } else { self.show() }
        }
    }

    func updateConfig(_ config: Config, bindings: [String: String]) {
        viewModel.playbackProtection = config.playbackProtection
        viewModel.autoQuit = config.autoQuit
        viewModel.updateHotkeys(bindings)
    }

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    /// Toggles the palette scoped straight to Clipboard History (the Clipboard History hotkey).
    func toggleClipboardHistory() {
        if panel.isVisible {
            hide()
        } else {
            showClipboardHistory()
        }
    }

    func show() {
        present(scopedToClipboard: false)
    }

    func showClipboardHistory() {
        present(scopedToClipboard: true)
    }

    private func present(scopedToClipboard: Bool) {
        previouslyActiveApp = NSWorkspace.shared.frontmostApplication
        viewModel.pasteTarget = previouslyActiveApp.flatMap(PasteTarget.init)
        previousInputSourceID = InputSourceSwitcher.switchToAlphabetInput()

        if let screenFrame = NSScreen.main?.visibleFrame {
            let top = screenFrame.midY + screenFrame.height * 0.15 + PaletteLayout.headerHeight / 2
            panel.setFrameOrigin(NSPoint(x: screenFrame.midX - PaletteLayout.width / 2,
                                         y: max(screenFrame.minY, top - PaletteLayout.height)))
        }

        viewModel.reset(scopedToClipboard: scopedToClipboard)

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        palette.focusSearch()
        installKeyEventMonitor()
    }

    /// `restorePreviousApp: false` skips reactivating the app that was frontmost before the
    /// palette opened — for an action that handed focus to a specific other app or system pane
    /// (see `PaletteItem.dismissesToPreviousApp`), so that app keeps the foreground instead of
    /// losing a race against this (effectively synchronous) reactivation.
    func hide(restorePreviousApp: Bool = true) {
        guard !isHiding else { return }
        isHiding = true
        defer { isHiding = false }

        removeKeyEventMonitor()
        if viewModel.hotkeyCapture != nil { viewModel.cancelHotkeyCapture() }
        panel.orderOut(nil)
        if restorePreviousApp {
            previouslyActiveApp?.activate()
        }
        viewModel.pasteTarget = nil
        previouslyActiveApp = nil
        InputSourceSwitcher.restore(to: previousInputSourceID)
        previousInputSourceID = nil
    }

    private func installKeyEventMonitor() {
        removeKeyEventMonitor()
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }

            if self.viewModel.hotkeyCapture != nil {
                if event.keyCode == 53 { // Escape
                    self.viewModel.cancelHotkeyCapture()
                } else {
                    self.viewModel.handleHotkeyCapture(event: event)
                }
                return nil
            }

            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            // This accessory app has no Edit menu to dispatch field-editor shortcuts.
            if modifiers == .command, let editor = self.panel.firstResponder as? NSTextView,
               editor.isFieldEditor {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "v": editor.pasteAsPlainText(nil); return nil
                case "a": editor.selectAll(nil); return nil
                case "c": editor.copy(nil); return nil
                case "x": editor.cut(nil); return nil
                default: break
                }
            }
            if event.keyCode == 40, modifiers == .command { // ⌘K
                self.viewModel.toggleActionMenu()
                return nil
            }

            if (self.panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return event }
            guard modifiers.isEmpty else { return event }

            switch event.keyCode {
            case 53: // Escape
                if self.viewModel.isActionMenuOpen {
                    self.viewModel.closeActionMenu()
                } else if self.viewModel.inAutoQuit {
                    self.viewModel.backFromAutoQuit()
                } else if self.viewModel.scopedSection == .hotkeys {
                    self.viewModel.leaveHotkeys()
                } else {
                    self.hide()
                }
                return nil
            case 123, 124:
                return self.viewModel.adjustBrightness(by: event.keyCode == 123 ? -5 : 5) ? nil : event
            case 125: // Down arrow
                if self.viewModel.isActionMenuOpen {
                    self.viewModel.moveActionSelection(by: 1)
                } else {
                    self.viewModel.moveSelection(by: 1)
                }
                return nil
            case 126: // Up arrow
                if self.viewModel.isActionMenuOpen {
                    self.viewModel.moveActionSelection(by: -1)
                } else {
                    self.viewModel.moveSelection(by: -1)
                }
                return nil
            case 36, 76: // Return and numeric keypad Enter
                if self.viewModel.isActionMenuOpen {
                    self.viewModel.activateActionMenuSelection()
                } else {
                    self.viewModel.activateSelected()
                }
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyEventMonitor() {
        if let keyEventMonitor {
            NSEvent.removeMonitor(keyEventMonitor)
        }
        keyEventMonitor = nil
    }
}
