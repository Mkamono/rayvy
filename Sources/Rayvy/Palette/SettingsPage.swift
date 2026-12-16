import AppKit

/// Identifiers of macOS System Settings pane extensions.
struct SettingsPage {
    let title: String
    let keywords: String
    let symbol: String
    let pane: String

    init(_ title: String, _ keywords: String, _ symbol: String, _ pane: String) {
        self.title = title
        self.keywords = keywords
        self.symbol = symbol
        self.pane = "com.apple." + pane
    }

    static let pages = [
        SettingsPage("Wi-Fi", "WiFi 無線LAN", "wifi", "wifi-settings-extension"),
        SettingsPage("Bluetooth", "ブルートゥース", "antenna.radiowaves.left.and.right", "BluetoothSettings"),
        SettingsPage("ディスプレイ", "Displays 画面 解像度 モニター", "display", "Displays-Settings.extension"),
        SettingsPage("サウンド", "Sound 音量 マイク 入力 出力", "speaker.wave.2", "Sound-Settings.extension"),
        SettingsPage("ネットワーク", "Network DNS Ethernet", "network", "Network-Settings.extension"),
        SettingsPage("キーボード", "Keyboard ショートカット 入力ソース", "keyboard", "Keyboard-Settings.extension"),
        SettingsPage("トラックパッド", "Trackpad ジェスチャ", "rectangle.and.hand.point.up.left", "Trackpad-Settings.extension"),
        SettingsPage("マウス", "Mouse", "computermouse", "Mouse-Settings.extension"),
        SettingsPage("通知", "Notifications", "bell", "Notifications-Settings.extension"),
        SettingsPage("集中モード", "Focus おやすみ", "moon", "Focus-Settings.extension"),
        SettingsPage("バッテリー", "Battery 電源 充電", "battery.75", "Battery-Settings.extension"),
        SettingsPage("ストレージ", "Storage 容量 ディスク", "internaldrive", "settings.Storage"),
        SettingsPage("ログイン項目と機能拡張", "Login Items Extensions 自動起動", "person.badge.key", "LoginItems-Settings.extension"),
        SettingsPage("プライバシーとセキュリティ", "Privacy Security 権限 画面収録", "hand.raised", "settings.PrivacySecurity.extension"),
        SettingsPage("アクセシビリティ", "Accessibility", "accessibility", "Accessibility-Settings.extension"),
        SettingsPage("デスクトップとDock", "Desktop ウインドウ", "dock.rectangle", "Desktop-Settings.extension"),
        SettingsPage("ロック画面", "Lock Screen スリープ", "lock", "Lock-Screen-Settings.extension"),
        SettingsPage("外観", "Appearance ダークモード", "circle.lefthalf.filled", "Appearance-Settings.extension"),
        SettingsPage("ソフトウェアアップデート", "Software Update 更新", "arrow.triangle.2.circlepath", "Software-Update-Settings.extension")
    ]

    var url: URL { URL(string: "x-apple.systempreferences:" + pane)! }

    func item() -> PaletteItem {
        PaletteItem(id: "settings." + pane, section: .settings, title: title,
                    subtitle: "システム設定",
                    icon: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
                        ?? NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil),
                    searchTerms: keywords + " System Settings",
                    dismissesToPreviousApp: false, action: {
                        if !NSWorkspace.shared.open(url) { NSSound.beep() }
                    })
    }
}
