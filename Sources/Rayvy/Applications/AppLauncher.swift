import AppKit
import Foundation

enum AppLauncher {
    private static var pending = PendingLaunches()

    static func launch(_ app: InstalledApp) {
        launch(at: app.url)
    }

    static func launch(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            FileHandle.standardError.write(Data("[Rayvy] hotkeys: no application found for bundle id \(bundleID)\n".utf8))
            return
        }
        launch(at: url)
    }

    /// Direct Hotkey behavior: if the app isn't running, launch it. If it's running but not
    /// frontmost, bring it to the front. If it's already frontmost, hide it (⌘H-equivalent) so a
    /// second press of the same hotkey acts as a toggle.
    static func toggle(bundleID: String) {
        guard let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
            if pending.enqueue(bundleID) { flushWhenReleased() }
            return
        }
        if running.isActive {
            running.hide()
        } else {
            running.activate()
        }
    }

    // Some apps interpret held modifiers at startup (e.g. Option starts Zen in
    // troubleshooting mode). Check live state even when Rayvy isn't frontmost.
    private static func flushWhenReleased() {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        guard let ids = pending.drain(ifReleased: flags) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16)) {
                flushWhenReleased()
            }
            return
        }
        for id in ids { launch(bundleID: id) }
    }

    private static func launch(at url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error {
                FileHandle.standardError.write(Data("[Rayvy] failed to launch \(url.path): \(error)\n".utf8))
            }
        }
    }
}

struct PendingLaunches {
    private var ids: [String] = []

    /// Only the first request starts a release check.
    mutating func enqueue(_ id: String) -> Bool {
        guard !ids.contains(id) else { return false }
        ids.append(id)
        return ids.count == 1
    }

    mutating func drain(ifReleased flags: CGEventFlags) -> [String]? {
        guard flags.intersection([.maskAlternate, .maskCommand, .maskControl, .maskShift]).isEmpty
        else { return nil }
        defer { ids.removeAll() }
        return ids
    }
}
