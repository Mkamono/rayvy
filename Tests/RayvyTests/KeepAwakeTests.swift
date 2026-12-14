import AppKit
import XCTest
@testable import Rayvy

final class KeepAwakeTests: XCTestCase {
    @MainActor
    func testToggleAndSearch() async throws {
        _ = NSApplication.shared
        let controller = KeepAwake()
        defer { if controller.isActive { try? controller.toggle() } }
        XCTAssertEqual(controller.item().title, "Keep Awake")
        XCTAssertNil(controller.statusItem)
        try controller.toggle()
        XCTAssertNotNil(controller.statusItem?.button?.image)
        XCTAssertEqual(controller.statusItem?.menu?.items.first?.title, "Stop Keeping Awake")
        XCTAssertTrue(controller.isActive)
        let item = controller.item()
        XCTAssertEqual(item.title, "Stop Keeping Awake")
        for query in ["keep awake", "caffeinate", "スリープ防止"] {
            XCTAssertTrue(PaletteSearch.matches(item, query: query))
        }
        item.action()
        XCTAssertFalse(controller.isActive)
        XCTAssertNil(controller.statusItem)

        try controller.toggle()
        await Task.yield()
        let menu = try XCTUnwrap(controller.statusItem?.menu)
        menu.performActionForItem(at: 0)
        XCTAssertFalse(controller.isActive)
        XCTAssertNil(controller.statusItem)
    }
}
