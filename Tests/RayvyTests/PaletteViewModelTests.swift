import Foundation
import XCTest
@testable import Rayvy

final class PaletteViewModelTests: XCTestCase {
    @MainActor
    func testFinderSearchWithoutOtherCoreServicesApps() {
        let index = AppIndex()
        let coreApps = index.apps.filter { $0.url.deletingLastPathComponent().path == "/System/Library/CoreServices" }
        XCTAssertEqual(coreApps.map(\.id), ["com.apple.finder"])

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = ClipboardHistory(storageURL: url)
        defer { history.flush(); try? FileManager.default.removeItem(at: url) }
        let model = PaletteViewModel(appIndex: index, clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        model.setQuery("finder")
        let apps = model.sections.first { $0.0 == .applications }?.1 ?? []
        XCTAssertEqual(apps.filter { $0.id == "app.com.apple.finder" }.count, 1)
    }

    @MainActor
    func testClipboardRefreshAndSelection() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = ClipboardHistory(storageURL: url)
        defer { history.flush(); try? FileManager.default.removeItem(at: url) }
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        history.add(text: "first")
        history.add(text: "second")
        model.reset(scopedToClipboard: true)
        XCTAssertEqual(model.selectedItem?.title, "second")
        XCTAssertFalse(model.sections.contains { $0.0 == .applications || $0.0 == .commands })
        model.moveSelection(by: 1)
        XCTAssertEqual(model.selectedItem?.title, "first")
        model.setQuery("SEC")
        XCTAssertEqual(model.selectedItem?.title, "second")
        model.setQuery("missing")
        XCTAssertNil(model.selectedItem)
        history.add(text: "missing piece")
        model.setQuery("missing p")
        XCTAssertEqual(model.selectedItem?.title, "missing piece")
        model.toggleActionMenu()
        model.activateActionMenuSelection()
        XCTAssertNil(model.selectedItem)
        model.reset()
        XCTAssertTrue(model.query.isEmpty)
        XCTAssertTrue(model.sections.contains { $0.0 == .commands })
        model.setQuery("Open Rayvy Settings")
        XCTAssertEqual(model.selectedID, "system.openSettings")
    }

    @MainActor
    func testHotkeyRefreshAndIconReuse() {
        let apps = AppIndex()
        guard let app = apps.apps.first else { return XCTFail("No system applications") }
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: apps, clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        let icon = model.selectedItem?.loadIcon?()
        XCTAssertNotNil(icon)
        XCTAssertFalse(model.selectedItem?.actions.contains { $0.id == "removeHotkey" } == true)
        model.updateDirectHotkeys([HotkeyEntry(key: "option+t", bundleID: app.id)])
        model.reset()
        XCTAssertTrue(model.selectedItem?.loadIcon?() === icon)
        XCTAssertTrue(model.selectedItem?.actions.contains { $0.title.hasPrefix("Change Hotkey") } == true)
        XCTAssertEqual(model.selectedItem?.actions.last?.title, "Remove Hotkey")
        model.updateDirectHotkeys([])
        model.reset()
        XCTAssertEqual(model.selectedItem?.actions.last?.title, "Assign Hotkey…")
    }

    @MainActor
    func testLimitsAndFullHistorySearch() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = ClipboardHistory(storageURL: url)
        defer { history.flush(); try? FileManager.default.removeItem(at: url) }
        let apps = AppIndex()
        let model = PaletteViewModel(appIndex: apps, clipboardHistory: history, onQuitRayvy: {})
        history.add(text: String(repeating: "あ", count: 350) + "Needle")
        for number in 0..<12 { history.add(text: "item \(number)") }
        model.reset()
        XCTAssertEqual(model.sections.first { $0.0 == .applications }?.1.count, min(10, apps.apps.count))
        XCTAssertEqual(model.sections.first { $0.0 == .commands }?.1.count, 5)
        XCTAssertEqual(model.sections.first { $0.0 == .clipboard }?.1.count, 5)
        model.setQuery("needle")
        XCTAssertTrue(model.selectedItem?.title.hasSuffix("Needle") == true)
        model.reset(scopedToClipboard: true)
        XCTAssertEqual(model.sections.last?.1.count, 13)
        model.moveSelection(by: 100)
        XCTAssertTrue(model.selectedItem?.title.hasSuffix("Needle") == true)
        model.toggleActionMenu()
        model.closeActionMenu()
        XCTAssertTrue(model.selectedItem?.title.hasSuffix("Needle") == true)
        model.reset()
        XCTAssertEqual(model.selectedID, model.firstResultID)
    }

    func testAsyncWritesPreserveLatestSnapshot() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let history = ClipboardHistory(maxItems: 4, storageURL: url)
        for i in 0..<15 { history.add(text: "entry \(i)") }
        history.remove(history.items[1])
        history.flush()
        XCTAssertEqual(ClipboardHistory(storageURL: url).items, history.items)
    }
}
