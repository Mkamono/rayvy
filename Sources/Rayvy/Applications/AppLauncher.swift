import AppKit
import Foundation

@MainActor
enum AppLauncher {
    private static var pending = PendingLaunches()

    static func launch(_ app: InstalledApp, query: String) {
        launch(at: app.url, bundleID: app.id, query: query)
    }

    static func launch(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            FileHandle.standardError.write(Data("[Rayvy] hotkeys: no application found for bundle id \(bundleID)\n".utf8))
            return
        }
        launch(at: url, bundleID: bundleID, query: "")
    }

    /// Restore a minimized window before applying the usual activate/hide toggle.
    static func toggle(bundleID: String) {
        guard let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
            if pending.enqueue(bundleID) { flushWhenReleased() }
            return
        }
        if let window = minimizedWindowToRestore(in: running) {
            if running.isHidden { running.unhide() }
            running.activate()
            if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success {
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                AppUsage.shared.record(bundleID: bundleID)
            }
        } else if running.isActive {
            running.hide()
        } else if running.activate() {
            AppUsage.shared.record(bundleID: bundleID)
        }
    }

    private static func minimizedWindowToRestore(in app: NSRunningApplication) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2)
        func read(_ target: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(target, attribute as CFString, &value) == .success else { return nil }
            return value
        }
        guard let windows = read(element, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return windowToRestore(windows) { window in
            AXUIElementSetMessagingTimeout(window, 0.2)
            if read(window, kAXSubroleAttribute) as? String == kAXFloatingWindowSubrole { return nil }
            return read(window, kAXMinimizedAttribute) as? Bool
        }
    }

    // AX lists windows front to back. Leave other minimized documents in the Dock.
    nonisolated static func windowToRestore<Window>(_ windows: [Window], minimized: (Window) -> Bool?) -> Window? {
        var candidate: Window?
        for window in windows {
            guard let isMinimized = minimized(window) else { continue }
            guard isMinimized else { return nil }
            if candidate == nil { candidate = window }
        }
        return candidate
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

    private static func launch(at url: URL, bundleID: String, query: String) {
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            if let error {
                FileHandle.standardError.write(Data("[Rayvy] failed to launch \(url.path): \(error)\n".utf8))
            } else if app != nil {
                DispatchQueue.main.async {
                    AppUsage.shared.record(bundleID: bundleID, query: query)
                }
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
