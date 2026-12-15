import Foundation
import XCTest
@testable import Rayvy

final class WebAppTests: XCTestCase {
    @MainActor
    func testBrowserAppsAreSearchableAndKeepStandardActions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = AppIndex(userApplications: root)
        let id = "test.webapp." + UUID().uuidString
        func add(_ path: String, _ bundleID: String, shim: Bool = true) throws {
            let dir = root.appendingPathComponent(path + ".app/Contents")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var info = ["CFBundleIdentifier": bundleID, "CFBundleName": "SampleCalendar", "CFBundlePackageType": "APPL"]
            if shim {
                info["CrAppModeShortcutID"] = "test"
                info["CrAppModeShortcutName"] = "試験用カレンダー"
            }
            try PropertyListEncoder().encode(info).write(to: dir.appendingPathComponent("Info.plist"))
        }
        try add("Brave Browser Apps.localized/WorkCalendar", id)
        try add("Chrome Apps/Copy", id)
        try add("Chrome Apps/Helper", id + ".helper", shim: false)
        try add("Other/Nested", id + ".other")
        index.refresh()
        XCTAssertEqual(index.apps.filter { $0.id.hasPrefix(id) }.map(\.id), [id])
        let history = ClipboardHistory(storageURL: root.appendingPathComponent("history"))
        let model = PaletteViewModel(appIndex: index, clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        for query in ["SampleCalendar", "試験用カレンダー", "WorkCalendar"] {
            model.setQuery(query)
            XCTAssertEqual(model.selectedItem?.id, "app." + id)
        }
        let actions = try XCTUnwrap(model.selectedItem).actions.map(\.id)
        XCTAssertTrue(actions.contains("assignHotkey"))
        XCTAssertTrue(actions.contains("autoQuit"))
        try FileManager.default.removeItem(at: root)
        index.refresh()
        XCTAssertFalse(index.apps.contains { $0.id == id })
    }
}
