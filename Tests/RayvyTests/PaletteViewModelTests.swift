import AppKit
import Foundation
import XCTest
@testable import Rayvy

final class PaletteViewModelTests: XCTestCase {
    @MainActor
    func testHotkeyPreviewAndModifiedEscape() throws {
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        @MainActor func send(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, _ code: UInt16) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
            model.handleHotkeyCapture(event: event)
        }
        model.beginHotkeyCapture(id: "system.lockScreen", name: "Lock Screen")
        defer { model.cancelHotkeyCapture() }
        try send(.flagsChanged, .option, 58)
        XCTAssertEqual(model.hotkeyCapture?.preview, "⌥")
        try send(.keyDown, .option, 33)
        XCTAssertEqual(model.hotkeyCapture?.pending?.spec, "option+[")
        try send(.flagsChanged, [], 58)
        XCTAssertEqual(model.hotkeyCapture?.pending?.spec, "option+[")
        try send(.keyDown, [], 53)
        XCTAssertNil(model.hotkeyCapture)
        model.beginHotkeyCapture(id: "system.lockScreen", name: "Lock Screen")
        try send(.keyDown, .command, 53)
        XCTAssertEqual(model.hotkeyCapture?.pending?.spec, "cmd+escape")
        XCTAssertEqual(model.hotkeyCapture?.preview, "⌘⎋")
    }

    @MainActor
    func testCommandCaptureAndInputHotkey() throws {
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.customCommands = [CustomCommand(name: "Google Search", command: "/usr/bin/open", alias: "g")]
        model.reset()
        model.setQuery("Lock Screen")
        XCTAssertEqual(model.selectedItem?.actions.first?.title, "Assign Hotkey…")
        model.toggleActionMenu()
        model.activateActionMenuSelection()
        XCTAssertEqual(model.hotkeyCapture?.id, "system.lockScreen")
        model.cancelHotkeyCapture()
        model.updateHotkeys(["system.lockScreen": "ctrl+option+l"])
        XCTAssertEqual(model.selectedItem?.actions.last?.title, "Remove Hotkey")
        let actions = model.commandActions { model.reset() }
        for id in ["system.lockScreen", "system.sleep", "system.keepAwake", "system.shutdown", "system.restart"] {
            XCTAssertNotNil(actions[id])
        }
        try XCTUnwrap(actions["system.manageHotkeys"])()
        XCTAssertTrue(model.sections.flatMap { $0.1 }.contains { $0.title == "Lock Screen" })
        try XCTUnwrap(actions["custom.g"])()
        XCTAssertEqual(model.query, "g ")
        XCTAssertEqual(model.selectedID, "custom.g")
    }

    @MainActor
    func testActionSearchKeepsParentAndRunsOnlyVisibleAction() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = ClipboardHistory(storageURL: url)
        defer { history.flush(); try? FileManager.default.removeItem(at: url) }
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        history.add(text: "https://example.org")
        history.add(text: "example text")
        model.reset(scopedToClipboard: true)
        model.setQuery("example")
        model.moveSelection(by: 1)
        let target = model.selectedID
        model.toggleActionMenu()
        model.moveActionSelection(by: 1)
        model.setQuery("nothing matches")
        model.moveActionSelection(by: 1)
        model.activateActionMenuSelection()
        XCTAssertTrue(model.isActionMenuOpen)
        XCTAssertTrue(model.filteredActions.isEmpty)
        model.closeActionMenu()
        XCTAssertEqual(model.searchText, "example")
        XCTAssertEqual(model.selectedID, target)
        model.toggleActionMenu()
        XCTAssertEqual(model.searchText, "")
        XCTAssertEqual(model.filteredActions.count, 2)
        model.moveActionSelection(by: 1)
        model.setQuery("  ReMo  ")
        XCTAssertEqual(model.actionMenuSelectedIndex, 0)
        XCTAssertEqual(model.filteredActions.map(\.id), ["remove"])
        model.activateActionMenuSelection()
        XCTAssertFalse(model.isActionMenuOpen)
        XCTAssertEqual(model.searchText, "example")
        XCTAssertEqual(model.selectedItem?.title, "example text")
    }

    @MainActor
    func testWebURLAction() {
        for text in ["javascript:alert(1)", "file:///tmp/test", "https://", "see https://example.org", "http://a\nhttps://b"] {
            XCTAssertNil(PaletteViewModel.webURL(text))
        }
        XCTAssertEqual(PaletteViewModel.webURL(" https://example.org/foo?q=1\n")?.host, "example.org")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = ClipboardHistory(storageURL: url)
        defer { history.flush(); try? FileManager.default.removeItem(at: url) }
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        history.add(text: "plain")
        history.add(text: "http://example.org")
        model.reset()
        model.setQuery(" https://example.org?q=1&b=2\n")
        XCTAssertEqual(model.selectedID, "web.open")
        XCTAssertEqual(model.selectedItem?.dismissesToPreviousApp, false)
        model.setQuery("see https://example.org")
        XCTAssertNotEqual(model.selectedID, "web.open")
        model.setQuery("file:///tmp/test")
        XCTAssertNotEqual(model.selectedID, "web.open")
        model.reset(scopedToClipboard: true)
        XCTAssertEqual(model.selectedItem?.actions.map(\.id), ["openURL", "remove"])
        XCTAssertEqual(model.selectedItem?.actions.first?.dismissesToPreviousApp, false)
        model.moveSelection(by: 1)
        XCTAssertEqual(model.selectedItem?.actions.map(\.id), ["remove"])
    }

    @MainActor
    func testScopeSwitchAndConflict() throws {
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        model.setQuery("Lock Screen")
        model.switchScope(toClipboard: true)
        XCTAssertEqual(model.scopedSection, .clipboard)
        model.switchScope(toClipboard: false)
        XCTAssertEqual(model.selectedID, "system.lockScreen")
        model.updateHotkeys(["palette": "option+space"])
        model.beginHotkeyCapture(id: "system.lockScreen", name: "Lock Screen")
        defer { model.cancelHotkeyCapture() }
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .option,
            timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
            isARepeat: false, keyCode: 49))
        model.handleHotkeyCapture(event: event)
        XCTAssertEqual(model.hotkeyCapture?.conflict?.id, "palette")
        XCTAssertNil(model.hotkeyCapture?.pending)
    }

    @MainActor
    func testRestoreNestedPagesAfterClipboard() {
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        model.editDelay(id: "example", name: "Example")
        model.setQuery("90s")
        model.switchScope(toClipboard: true)
        model.setQuery("clipboard query")
        model.switchScope(toClipboard: false)
        XCTAssertEqual(model.scopedSection, .delay)
        XCTAssertEqual(model.selectedID, "delay.90")
        XCTAssertEqual(model.autoQuitHeading, "Auto Quit · Example")
        model.reset()
        model.setQuery("manage hot keys")
        model.activateSelected()
        model.setQuery("launcher")
        model.toggleActionMenu()
        model.setQuery("hotkey")
        model.switchScope(toClipboard: true)
        model.switchScope(toClipboard: false)
        XCTAssertEqual(model.searchText, "hotkey")
        XCTAssertEqual(model.selectedID, "hotkey.palette")
        model.goBack()
        XCTAssertEqual(model.scopedSection, .hotkeys)
        XCTAssertEqual(model.query, "launcher")
        model.goBack()
        XCTAssertEqual(model.query, "manage hot keys")
    }

    @MainActor
    func testManageHotkeysNavigationAndLockSearch() {
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.onActivate = { _ in XCTFail("Unexpected dismissal") }
        model.reset()
        model.setQuery("Lock Screen")
        XCTAssertEqual(model.firstResultID, "system.lockScreen")
        model.setQuery("manage hot keys")
        XCTAssertEqual(model.selectedID, "system.manageHotkeys")
        model.activateSelected()
        XCTAssertEqual(model.scopedSection, .hotkeys)
        XCTAssertEqual(Set(model.sections.last!.1.map(\.id)), ["hotkey.palette", "hotkey.clipboardHistory"])
        model.updateHotkeys(["app.missing.app": "option+t", "app.com.apple.finder": "cmd+b"])
        XCTAssertEqual(model.sections.last?.1.count, 4)
        model.setQuery("option+t")
        XCTAssertEqual(model.selectedItem?.title, "missing.app")
        XCTAssertEqual(model.selectedItem?.actions.map(\.id), ["assignHotkey", "removeHotkey"])
        model.activateSelected()
        XCTAssertTrue(model.isActionMenuOpen)
        model.activateActionMenuSelection()
        XCTAssertEqual(model.hotkeyCapture?.id, "app.missing.app")
        model.cancelHotkeyCapture()
        model.leaveHotkeys()
        XCTAssertEqual(model.query, "manage hot keys")
        XCTAssertEqual(model.selectedID, "system.manageHotkeys")
    }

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
        let apps = model.sections.flatMap { $0.1 }.filter { $0.section == .applications }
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
        XCTAssertTrue(model.sections.contains { $0.0 == .results })
        model.setQuery("Open Rayvy Settings")
        XCTAssertEqual(model.selectedID, "system.openSettings")
    }

    @MainActor
    func testHotkeyRefreshAndIconReuse() {
        let apps = AppIndex()
        guard let app = apps.apps.first else { return XCTFail("No system applications") }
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
        let icon = model.selectedItem?.loadIcon?()
        XCTAssertNotNil(icon)
        XCTAssertFalse(model.selectedItem?.actions.contains { $0.id == "removeHotkey" } == true)
        if AutoQuit.canConfigure(app.id) {
            XCTAssertEqual(model.selectedItem?.actions.first { $0.id == "autoQuit" }?.title, "Auto Quit (Off)…")
            model.autoQuit = [app.id: 180]
        }
        model.updateHotkeys(["app." + app.id: "option+t"])
        if AutoQuit.canConfigure(app.id) {
            XCTAssertEqual(model.selectedItem?.actions.first { $0.id == "autoQuit" }?.title, "Auto Quit (3 min)…")
        }
        selectApp()
        XCTAssertTrue(model.selectedItem?.loadIcon?() === icon)
        XCTAssertTrue(model.selectedItem?.actions.contains { $0.title.hasPrefix("Change Hotkey") } == true)
        XCTAssertEqual(model.selectedItem?.actions.first { $0.id == "removeHotkey" }?.title, "Remove Hotkey")
        model.updateHotkeys([:])
        selectApp()
        XCTAssertEqual(model.selectedItem?.actions.first { $0.id == "assignHotkey" }?.title, "Assign Hotkey…")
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
        XCTAssertEqual(model.sections.first { $0.0 == .results }?.1.count, 15)
        XCTAssertEqual(model.sections.first { $0.0 == .clipboard }?.1.count, 5)
        model.setQuery("item ")
        XCTAssertEqual(model.sections.first { $0.0 == .clipboard }?.1.count, 12)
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
