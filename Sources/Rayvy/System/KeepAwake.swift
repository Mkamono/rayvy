import AppKit

@MainActor
final class KeepAwake: NSObject {
    static let shared = KeepAwake()
    static let commandID = "system.keepAwake"
    private var process: Process?
    private(set) var statusItem: NSStatusItem?

    var isActive: Bool { process?.isRunning == true }

    func toggle() throws {
        if isActive {
            stop()
            return
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        // Also release assertions if Rayvy crashes or is force-quit.
        child.arguments = ["-dims", "-w", String(ProcessInfo.processInfo.processIdentifier)]
        child.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async {
                guard let self, self.process === finished else { return }
                self.stop()
            }
        }
        try child.run()
        process = child
        guard statusItem == nil else { return }
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: "Keep Awake")
        status.button?.toolTip = "Rayvy · Keep Awake"
        let menu = NSMenu()
        menu.addItem(withTitle: "Stop Keeping Awake", action: #selector(stop), keyEquivalent: "").target = self
        status.menu = menu
        statusItem = status
    }

    @objc private func stop() {
        if let process, process.isRunning { process.terminate() }
        process = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    func item() -> PaletteItem {
        let active = isActive
        return PaletteItem(
            id: Self.commandID,
            section: .commands,
            title: active ? "Stop Keeping Awake" : "Keep Awake",
            subtitle: active ? "On · Allow automatic sleep" : "Off · Prevent display and Mac sleep",
            icon: NSImage(systemSymbolName: active ? "cup.and.saucer.fill" : "cup.and.saucer",
                          accessibilityDescription: nil),
            searchTerms: "keep awake caffeinate caffainate -dims スリープ防止",
            action: {
                do { try self.toggle() }
                catch { NSAlert(error: error).runModal() }
            }
        )
    }
}
