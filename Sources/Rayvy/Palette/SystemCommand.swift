import AppKit
import Foundation

enum SystemCommand {
    /// Builds the "Commands" section: system power actions, running-app management, and quitting
    /// Rayvy itself. Updated on workspace changes.
    @MainActor
    static func makeItems(
        runningApps: [NSRunningApplication],
        onQuitRayvy: @escaping () -> Void,
        onManageHotkeys: @escaping () -> Void,
        onArrangeWindow: @escaping (WindowLayout) -> Void
    ) -> [PaletteItem] {
        var items: [PaletteItem] = [
            PaletteItem(
                id: "system.sleep",
                section: .commands,
                title: "Sleep",
                subtitle: nil,
                icon: NSImage(systemSymbolName: "moon.fill", accessibilityDescription: nil),
                action: SystemActions.sleep
            ),
            KeepAwake.shared.item(),
            PaletteItem(
                id: "system.lockScreen", section: .commands, title: "Lock Screen", subtitle: nil,
                icon: NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil),
                searchTerms: "画面ロック ロック画面 スクリーンロック screen lock", dismissesToPreviousApp: false,
                action: SystemActions.lockScreen
            ),
            PaletteItem(
                id: "system.manageHotkeys", section: .commands, title: "Manage Hotkeys", subtitle: nil,
                icon: NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil),
                searchTerms: "manage hot keys ホットキー ショートカット", action: onManageHotkeys
            ),
            PaletteItem(
                id: "system.restart",
                section: .commands,
                title: "Restart",
                subtitle: nil,
                icon: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil),
                searchTerms: "再起動 リスタート",
                action: SystemActions.restart
            ),
            PaletteItem(
                id: "system.shutdown",
                section: .commands,
                title: "Shut Down",
                subtitle: nil,
                icon: NSImage(systemSymbolName: "power", accessibilityDescription: nil),
                action: SystemActions.shutdown
            ),
            PaletteItem(
                id: "system.quitAll",
                section: .commands,
                title: "Quit All Applications",
                subtitle: nil,
                icon: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil),
                action: SystemActions.quitAll
            ),
            PaletteItem(
                id: "system.openSettings",
                section: .commands,
                title: "Open Rayvy Settings",
                subtitle: ConfigLoader.configFileURL.path,
                icon: NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil),
                dismissesToPreviousApp: false,
                action: { NSWorkspace.shared.open(ConfigLoader.configFileURL) }
            ),
            PaletteItem(
                id: "system.openDocs",
                section: .commands,
                title: "Rayvy Docs",
                subtitle: "Opens the README on GitHub in your default browser",
                icon: NSImage(systemSymbolName: "book", accessibilityDescription: nil),
                dismissesToPreviousApp: false,
                action: {
                    guard let url = URL(string: "https://github.com/Mkamono/rayvy#readme") else { return }
                    NSWorkspace.shared.open(url)
                }
            ),
            PaletteItem(
                id: "system.quitRayvy",
                section: .commands,
                title: "Quit Rayvy",
                subtitle: nil,
                icon: NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil),
                action: onQuitRayvy
            )
        ]

        items += NotificationCommand.allCases.map { $0.item }

        for layout in WindowLayout.allCases {
            items.append(PaletteItem(
                id: "window.\(layout.rawValue)",
                section: .commands,
                title: layout.title,
                subtitle: nil,
                icon: NSImage(systemSymbolName: layout.icon, accessibilityDescription: nil),
                action: { onArrangeWindow(layout) }
            ))
        }

        for app in runningApps {
            items.append(
                PaletteItem(
                    id: "system.quit.\(app.bundleIdentifier ?? app.processIdentifier.description)",
                    section: .commands,
                    title: "Quit \(app.localizedName ?? "Unknown")",
                    subtitle: nil,
                    icon: app.icon,
                    action: { SystemActions.quit(app) }
                )
            )
        }

        return items
    }
}
