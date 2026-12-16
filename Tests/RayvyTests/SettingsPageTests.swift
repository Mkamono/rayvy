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
            model.sections.flatMap { $0.1 }.filter { $0.section == .settings }
        }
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
        @MainActor func selectApp() {
            model.reset()
            model.setQuery(app.name)
            guard let index = model.sections.flatMap({ $0.1 }).firstIndex(where: { $0.id == "app." + app.id }) else {
                return XCTFail("Expected app in search results")
            }
            model.select(index)
        }
        selectApp()
        model.updateHotkeys(["app." + app.id: "option+t", "window.fill": "option+up"])
        XCTAssertEqual(model.selectedItem?.shortcut, HotkeySpec.display("option+t"))
        model.setQuery("Fill Screen")
        XCTAssertEqual(model.selectedItem?.shortcut, "⌥↑")
        model.updateHotkeys([:])
        XCTAssertNil(model.selectedItem?.shortcut)
        selectApp()
        XCTAssertNil(model.selectedItem?.shortcut)
    }
}
