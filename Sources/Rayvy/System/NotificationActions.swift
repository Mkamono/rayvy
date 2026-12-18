import AppKit

enum NotificationCommand: String, CaseIterable {
    case dismiss, banners, clear, open

    @MainActor
    var item: PaletteItem {
        let title: String, detail: String, symbol: String, aliases: String
        switch self {
        case .dismiss:
            (title, detail, symbol, aliases) = ("Dismiss Notification", "右上の先頭の通知を閉じる（グループは展開）", "bell.slash", "close notification 通知を消す 通知を閉じる")
        case .banners:
            (title, detail, symbol, aliases) = ("Dismiss All Banners", "右上の通知だけをまとめて閉じる", "rectangle.stack.badge.minus", "notifications 通知 バナー 通知をまとめて消す")
        case .clear:
            (title, detail, symbol, aliases) = ("Clear All Notifications…", "通知センターの履歴もすべて消去", "trash", "通知を全部消す 全通知 通知を全消去")
        case .open:
            (title, detail, symbol, aliases) = ("Open Notification Center", "通知センターを開く", "bell", "通知一覧")
        }
        return PaletteItem(id: "notifications." + rawValue, section: .commands, title: title,
                           subtitle: detail, icon: NSImage(systemSymbolName: symbol, accessibilityDescription: nil),
                           searchTerms: aliases, action: { NotificationActions.run(self) })
    }

    static func position(_ query: String) -> Int? {
        let parts = query.lowercased().split(whereSeparator: { $0.isWhitespace })
        guard parts.count == 2, ["通知", "notification", "dismiss"].contains(String(parts[0])),
              let number = Int(parts[1]), number > 0 else { return nil }
        return number
    }

    @MainActor
    static func numberedItem(_ number: Int) -> PaletteItem {
        PaletteItem(id: "notifications.dismiss.\(number)", section: .commands,
                    title: "Dismiss Notification #\(number)", subtitle: "上から\(number)件目の通知を閉じる（グループは展開）",
                    icon: NSImage(systemSymbolName: "bell.slash", accessibilityDescription: nil),
                    action: { NotificationActions.run(.dismiss, position: number) })
    }

    func targets<T>(_ items: [T], position: Int) -> ArraySlice<T> {
        if self == .banners { return items[...] }
        guard self == .dismiss, position > 0, position <= items.count else { return [] }
        return items[(position-1)..<position]
    }

    static func isBanner(_ subrole: String?) -> Bool {
        subrole == "AXNotificationCenterAlert" || subrole == "AXNotificationCenterBanner"
    }

    static func isStack(_ subrole: String?) -> Bool {
        subrole == "AXNotificationCenterBannerStack" || subrole == "AXNotificationCenterAlertStack"
    }

    static func topDown<T>(_ items: [(item: T, y: CGFloat)]) -> [T] {
        items.sorted { $0.y < $1.y }.map(\.item)
    }

    static func isClose(_ label: String) -> Bool {
        ["閉じる", "Close", "Dismiss"].contains(label)
    }

    static func isClearAll(_ label: String) -> Bool {
        ["すべての通知を消去", "Clear All Notifications"].contains(label)
    }
}

@MainActor
enum NotificationActions {
    private static var busy = false
    private static let clockID = "com.apple.menuextra.clock"

    static func run(_ command: NotificationCommand, position: Int = 1) {
        guard !busy else { return }
        busy = true
        // Wait for the palette to return focus before opening system UI.
        Task { @MainActor in
            defer { busy = false }
            if command != .dismiss { try? await Task.sleep(nanoseconds: 150_000_000) }
            guard AccessibilityPermission.ensureTrust() else { return }
            guard let center = process("com.apple.notificationcenterui") else { NSSound.beep(); return }
            switch command {
            case .dismiss, .banners:
                let targets = visible(in: center, includeStacks: command == .dismiss)
                let selected = command.targets(targets, position: position)
                guard !selected.isEmpty else { NSSound.beep(); return }
                for target in selected {
                    let role = attr(target, "AXSubrole") as? String
                    if command == .dismiss, NotificationCommand.isStack(role) {
                        // Press expands a stack, but would open an individual notification.
                        guard expanded(center) == false, perform(target, "AXPress") else { NSSound.beep(); return }
                        return
                    }
                    guard NotificationCommand.isBanner(role), let action = closeAction(target),
                          expanded(center) == false,
                          command == .dismiss ? closeOne(target, action) : perform(target, action) else {
                        NSSound.beep()
                        continue
                    }
                }
            case .open:
                if !(await openCenter(center)) { NSSound.beep() }
            case .clear:
                guard confirmClear() else { return }
                let wasClosed = expanded(center) == false
                guard await openCenter(center) else { NSSound.beep(); return }
                let cleared = await clearHistory(center)
                if wasClosed {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    if expanded(center) == true { _ = clickClock() }
                }
                if !cleared { NSSound.beep() }
            }
        }
    }

    // Notification Center interprets Option + Close as closing the whole group.
    // Change only the session flags, keeping the physical keys available for restoration.
    private static func closeOne(_ target: AXUIElement, _ action: String) -> Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        guard flags.contains(.maskAlternate) else { return perform(target, action) }
        let left: UInt64 = 0x20, right: UInt64 = 0x40 // NX_DEVICELALTKEYMASK, NX_DEVICERALTKEYMASK
        let option = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | left | right)
        let key: CGKeyCode = flags.rawValue & right != 0 ? 61 : 58
        guard let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true) else { return false }
        up.type = .flagsChanged
        up.flags = flags.subtracting(option)
        up.post(tap: .cgSessionEventTap)
        defer {
            let held = CGEventSource.flagsState(.hidSystemState).intersection(option)
            if held.contains(.maskAlternate) {
                down.type = .flagsChanged
                down.setIntegerValueField(.keyboardEventKeycode, value: held.rawValue & right != 0 ? 61 : 58)
                down.flags = CGEventSource.flagsState(.combinedSessionState).union(held)
                down.post(tap: .cgSessionEventTap)
            }
        }
        // Posting is asynchronous. Never issue Close while Option is still active.
        for _ in 0..<20 {
            if !CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate) {
                return perform(target, action)
            }
            usleep(500)
        }
        return false
    }

    private static func confirmClear() -> Bool {
        let alert = NSAlert()
        alert.messageText = "すべての通知を消去しますか？"
        alert.informativeText = "右上の通知と通知センターの履歴を消去します。この操作は取り消せません。"
        alert.addButton(withTitle: "キャンセル")
        alert.addButton(withTitle: "すべて消去").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    private static func process(_ id: String) -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2)
        return element
    }

    private static func attr(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }

    private static func children(_ element: AXUIElement, _ name: String = "AXChildren") -> [AXUIElement] {
        attr(element, name) as? [AXUIElement] ?? []
    }

    private static func perform(_ element: AXUIElement, _ name: String) -> Bool {
        AXUIElementPerformAction(element, name as CFString) == .success
    }

    private static func expanded(_ center: AXUIElement) -> Bool? {
        attr(center, "AXExpanded") as? Bool
    }

    // Do not descend into notifications, widgets, or the foreground app's menu.
    private static func find(_ id: String, in node: AXUIElement, depth: Int = 0) -> AXUIElement? {
        let identifier = attr(node, "AXIdentifier") as? String
        if identifier == id { return node }
        guard depth < 7, let role = attr(node, "AXRole") as? String,
              ["AXGroup", "AXWindow", "AXScrollArea"].contains(role),
              identifier != "AXNotificationListItems",
              identifier != "widgets-overlay-view" else { return nil }
        for child in children(node) {
            if let hit = find(id, in: child, depth: depth + 1) { return hit }
        }
        return nil
    }

    private static func control(_ id: String, in center: AXUIElement) -> AXUIElement? {
        for window in children(center, "AXWindows") where attr(window, "AXSubrole") as? String == "AXSystemDialog" {
            if let hit = find(id, in: window) { return hit }
        }
        return nil
    }

    private static func top(_ item: AXUIElement) -> CGFloat {
        // Expanded alerts can share the stack's origin. Their text frames track the visible rows.
        func y(_ element: AXUIElement) -> CGFloat? {
            guard let value = attr(element, "AXPosition"), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero
            return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point.y : nil
        }
        let text = children(item).first { attr($0, "AXRole") as? String == "AXStaticText" }
        return text.flatMap(y) ?? y(item) ?? .infinity
    }

    static func visible(in center: AXUIElement, includeStacks: Bool = false) -> [AXUIElement] {
        guard expanded(center) == false else { return [] }
        // macOS 27 can omit AXNotificationListItems on the banner scroll area.
        // Walk only system dialogs and stop at each banner, before its content.
        var items: [AXUIElement] = []
        var seen = Set<AXUIElement>()
        func visit(_ node: AXUIElement, depth: Int) {
            guard depth <= 8, seen.insert(node).inserted else { return }
            let subrole = attr(node, "AXSubrole") as? String
            if NotificationCommand.isStack(subrole), !includeStacks { return }
            if NotificationCommand.isBanner(subrole) || NotificationCommand.isStack(subrole) {
                if attr(node, "AXHidden") as? Bool != true { items.append(node) }
                return
            }
            guard let role = attr(node, "AXRole") as? String,
                  ["AXGroup", "AXWindow", "AXScrollArea"].contains(role),
                  attr(node, "AXIdentifier") as? String != "widgets-overlay-view" else { return }
            for child in children(node) { visit(child, depth: depth + 1) }
        }
        for window in children(center, "AXWindows") where attr(window, "AXSubrole") as? String == "AXSystemDialog" {
            visit(window, depth: 0)
        }
        if items.count > 1 {
            items = NotificationCommand.topDown(items.map { ($0, top($0)) })
        }
        return expanded(center) == false ? items : []
    }

    static func closeAction(_ item: AXUIElement) -> String? {
        var names: CFArray?
        AXUIElementCopyActionNames(item, &names)
        for name in names as? [String] ?? [] where name != "AXPress" {
            var description: CFString?
            AXUIElementCopyActionDescription(item, name as CFString, &description)
            if let description, NotificationCommand.isClose(description as String) { return name }
        }
        return nil
    }

    // The clock's AXPress reports success without opening the center on macOS 27.
    // Only click when the live hit test confirms the clock itself.
    private static func clickClock() -> Bool {
        guard let agent = process("com.apple.MenuBarAgent"),
              let bar = attr(agent, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return false }
        for group in children(bar as! AXUIElement) {
            guard let clock = find(clockID, in: group), let p = attr(clock, "AXPosition"), let s = attr(clock, "AXSize"),
                  CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { continue }
            var point = CGPoint.zero, size = CGSize.zero
            guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { continue }
            point.x += size.width / 2
            point.y += size.height / 2
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
                  let hit, CFEqual(hit, clock), let original = CGEvent(source: nil)?.location,
                  let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
                  let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else { continue }
            down.flags = []
            up.flags = []
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            CGWarpMouseCursorPosition(original)
            return true
        }
        return false
    }

    private static func openCenter(_ center: AXUIElement) async -> Bool {
        if expanded(center) == true { return true }
        guard expanded(center) == false, clickClock() else { return false }
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 80_000_000)
            if expanded(center) == true { return true }
        }
        return false
    }

    private static func clearHistory(_ center: AXUIElement) async -> Bool {
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard expanded(center) == true, let button = control("xmark", in: center),
              attr(button, "AXRole") as? String == "AXMenuButton", perform(button, "AXShowMenu") else { return false }
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 60_000_000)
            for menu in children(button) where attr(menu, "AXRole") as? String == "AXMenu" {
                for item in children(menu) where attr(item, "AXRole") as? String == "AXMenuItem" {
                    if let title = attr(item, "AXTitle") as? String, NotificationCommand.isClearAll(title),
                       perform(item, "AXPress") { return true }
                }
                _ = perform(menu, "AXCancel")
                return false
            }
        }
        return false
    }
}
