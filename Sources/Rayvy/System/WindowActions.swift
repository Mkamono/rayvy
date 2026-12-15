import AppKit
import ApplicationServices
import OSLog

enum WindowLayout: String, CaseIterable {
    case fill, left, right, bottom

    var title: String {
        switch self {
        case .fill: "Fill Screen"
        case .left: "Tile Window Left"
        case .right: "Tile Window Right"
        case .bottom: "Tile Window Bottom"
        }
    }

    var icon: String {
        switch self {
        case .fill: "rectangle.inset.filled"
        case .left: "rectangle.lefthalf.filled"
        case .right: "rectangle.righthalf.filled"
        case .bottom: "rectangle.bottomhalf.filled"
        }
    }

    var defaultShortcut: String {
        switch self {
        case .fill: "option+up"
        case .left: "option+left"
        case .right: "option+right"
        case .bottom: "option+down"
        }
    }

    /// Accessibility positions use a top-left origin.
    func target(in visible: CGRect) -> CGRect {
        let leftWidth = floor(visible.width / 2)
        let topHeight = floor(visible.height / 2)
        switch self {
        case .fill:
            return visible
        case .left:
            return CGRect(x: visible.minX, y: visible.minY, width: leftWidth, height: visible.height)
        case .right:
            return CGRect(x: visible.minX + leftWidth, y: visible.minY,
                          width: visible.width - leftWidth, height: visible.height)
        case .bottom:
            return CGRect(x: visible.minX, y: visible.minY + topHeight,
                          width: visible.width, height: visible.height - topHeight)
        }
    }

    /// Keep the chosen edge aligned when the app enforces a minimum size.
    func position(for size: CGSize, in visible: CGRect) -> CGPoint {
        let x = self == .right ? max(visible.minX, visible.maxX - size.width) : visible.minX
        let y = self == .bottom ? max(visible.minY, visible.maxY - size.height) : visible.minY
        return CGPoint(x: x, y: y)
    }

    func edgeCorrection(for frame: CGRect, in visible: CGRect) -> CGPoint? {
        guard (self == .right && frame.maxX > visible.maxX)
            || (self == .bottom && frame.maxY > visible.maxY) else { return nil }
        return position(for: frame.size, in: visible)
    }
}

enum WindowActions {
    private static let queue = DispatchQueue(label: "dev.rayvy.window-actions", qos: .userInitiated)
    private static let log = Logger(subsystem: "dev.rayvy.Rayvy", category: "window-actions")

    @MainActor
    static func apply(_ layout: WindowLayout, to app: NSRunningApplication? = nil) {
        guard AccessibilityPermission.ensureTrust(),
              let app = app ?? NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let primary = NSScreen.screens.first else { return }
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier ?? "unknown"
        let screens = NSScreen.screens.map { screen in
            (bounds: quartzRect(screen.frame, screenTop: primary.frame.maxY),
             visible: quartzRect(screen.visibleFrame, screenTop: primary.frame.maxY))
        }
        queue.async {
            arrange(layout, pid: pid, bundleID: bundleID, screens: screens)
        }
    }

    private static func quartzRect(_ rect: CGRect, screenTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: screenTop - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func arrange(_ layout: WindowLayout, pid: pid_t, bundleID: String,
                                screens: [(bounds: CGRect, visible: CGRect)]) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let focused = attribute(app, kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            log.notice("layout=\(layout.rawValue, privacy: .public) app=\(bundleID, privacy: .public) no focused window")
            return
        }
        let window = focused as! AXUIElement
        guard (attribute(window, "AXFullScreen") as? Bool) != true,
              isSettable(window, kAXPositionAttribute), isSettable(window, kAXSizeAttribute),
              let before = frame(of: window),
              let screen = screens.max(by: { overlap($0.bounds, before) < overlap($1.bounds, before) }) else {
            log.notice("layout=\(layout.rawValue, privacy: .public) app=\(bundleID, privacy: .public) window cannot be resized")
            return
        }

        // With enhanced UI enabled, an animated AX move can restore the pre-resize
        // width even when AXSize already reports the requested width.
        let enhancedUI = "AXEnhancedUserInterface"
        let wasEnhanced = attribute(app, enhancedUI) as? Bool == true
        if wasEnhanced {
            AXUIElementSetAttributeValue(app, enhancedUI as CFString, kCFBooleanFalse)
        }
        defer {
            // Electron can apply the change while returning an AX error.
            if wasEnhanced {
                AXUIElementSetAttributeValue(app, enhancedUI as CFString, kCFBooleanTrue)
            }
        }

        let target = layout.target(in: screen.visible)
        // Some apps clamp the resize to the space remaining at the current origin.
        let moveFirst = layout == .fill && before.origin != target.origin
        if moveFirst && !setPosition(target.origin, on: window) {
            log.error("layout=fill app=\(bundleID, privacy: .public) move failed")
            return
        }
        guard setSize(target.size, on: window) else {
            if moveFirst { _ = setPosition(before.origin, on: window) }
            log.error("layout=\(layout.rawValue, privacy: .public) app=\(bundleID, privacy: .public) resize failed")
            return
        }
        let actualSize = frame(of: window)?.size ?? target.size
        let position = layout.position(for: actualSize, in: screen.visible)
        guard setPosition(position, on: window) else {
            _ = setSize(before.size, on: window)
            _ = setPosition(before.origin, on: window)
            log.error("layout=\(layout.rawValue, privacy: .public) app=\(bundleID, privacy: .public) move failed")
            return
        }
        if let moved = frame(of: window),
           let correction = layout.edgeCorrection(for: moved, in: screen.visible) {
            _ = setPosition(correction, on: window)
        }
        if let after = frame(of: window) {
            log.notice("layout=\(layout.rawValue, privacy: .public) app=\(bundleID, privacy: .public) before=\(before.width, privacy: .public)x\(before.height, privacy: .public) after=\(after.width, privacy: .public)x\(after.height, privacy: .public) position=\(after.minX, privacy: .public),\(after.minY, privacy: .public) display=\(screen.visible.minX, privacy: .public),\(screen.visible.minY, privacy: .public),\(screen.visible.width, privacy: .public)x\(screen.visible.height, privacy: .public)")
        }
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let shared = a.intersection(b)
        return shared.isNull ? 0 : shared.width * shared.height
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func isSettable(_ window: AXUIElement, _ name: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(window, name as CFString, &settable) == .success
            && settable.boolValue
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        guard let position = attribute(window, kAXPositionAttribute),
              let dimensions = attribute(window, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(),
              CFGetTypeID(dimensions) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    private static func setSize(_ size: CGSize, on window: AXUIElement) -> Bool {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success
    }

    private static func setPosition(_ position: CGPoint, on window: AXUIElement) -> Bool {
        var position = position
        guard let value = AXValueCreate(.cgPoint, &position) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }
}
