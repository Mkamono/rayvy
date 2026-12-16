import AppKit
import ApplicationServices

/// Capture before opening the palette. If focus cannot be verified, leave the
/// item on the clipboard for manual paste.
struct PasteTarget {
    let app: NSRunningApplication
    private let field: AXUIElement

    private static func focus(_ pid: pid_t) -> AXUIElement? {
        let target = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(target, 0.08)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(target, kAXFocusedUIElementAttribute as CFString, &raw) == .success,
              let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return raw as! AXUIElement
    }

    init?(_ app: NSRunningApplication) {
        guard AXIsProcessTrusted(), let field = Self.focus(app.processIdentifier) else { return nil }
        self.app = app
        self.field = field
    }

    @MainActor func paste() {
        let count = NSPasteboard.general.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let pid = app.processIdentifier
            guard !app.isTerminated, NSWorkspace.shared.frontmostApplication == app,
                  let current = Self.focus(pid), CFEqual(current, field),
                  NSWorkspace.shared.frontmostApplication == app,
                  NSPasteboard.general.changeCount == count,
                  let source = CGEventSource(stateID: .hidSystemState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else { return }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(pid)
            up.postToPid(pid)
        }
    }
}
