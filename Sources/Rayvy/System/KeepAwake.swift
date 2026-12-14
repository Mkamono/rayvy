import AppKit

final class KeepAwake {
    static let shared = KeepAwake()
    static let commandID = "system.keepAwake"
    private var process: Process?

    var isActive: Bool { process?.isRunning == true }

    func toggle() throws {
        if let process, process.isRunning {
            process.terminate()
            self.process = nil
            return
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        // Also release assertions if Rayvy crashes or is force-quit.
        child.arguments = ["-dims", "-w", String(ProcessInfo.processInfo.processIdentifier)]
        try child.run()
        process = child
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
