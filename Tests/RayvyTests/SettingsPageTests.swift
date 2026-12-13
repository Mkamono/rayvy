import AppKit
import XCTest
@testable import Rayvy

final class SettingsPageTests: XCTestCase {
    @MainActor
    func testSettingsSearch() {
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        @MainActor func pages(_ model: PaletteViewModel) -> [PaletteItem] {
            model.sections.first { $0.0 == .settings }?.1 ?? []
        }
        XCTAssertTrue(pages(model).isEmpty)
        for query in ["設定", "settings"] {
            model.setQuery(query)
            XCTAssertEqual(Set(pages(model).map(\.id)).count, SettingsPage.pages.count)
        }
        for (query, title) in [("wifi", "Wi-Fi"), ("マイク", "サウンド"), ("DISPLAY", "ディスプレイ")] {
            model.setQuery(query)
            XCTAssertEqual(pages(model).first?.title, title)
            XCTAssertFalse(pages(model).first?.dismissesToPreviousApp ?? true)
        }
        model.reset(scopedToClipboard: true)
        model.setQuery("設定")
        XCTAssertTrue(pages(model).isEmpty)
    }

    @MainActor
    func testShortcutReload() {
        let apps = AppIndex()
        guard let app = apps.apps.first else { return XCTFail("Missing apps") }
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: apps, clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        model.updateDirectHotkeys([HotkeyEntry(key: "option+t", bundleID: app.id)], labels: ["window.fill": "⌥↑"])
        XCTAssertEqual(model.selectedItem?.shortcut, HotkeySpec.display("option+t"))
        model.setQuery("Fill Screen")
        XCTAssertEqual(model.selectedItem?.shortcut, "⌥↑")
        model.updateDirectHotkeys([])
        XCTAssertNil(model.selectedItem?.shortcut)
        model.reset()
        XCTAssertNil(model.selectedItem?.shortcut)
    }
}
