import XCTest
@testable import Rayvy

final class KeepAwakeTests: XCTestCase {
    func testToggleAndSearch() throws {
        let controller = KeepAwake()
        defer { if controller.isActive { try? controller.toggle() } }
        XCTAssertEqual(controller.item().title, "Keep Awake")
        try controller.toggle()
        XCTAssertTrue(controller.isActive)
        let item = controller.item()
        XCTAssertEqual(item.title, "Stop Keeping Awake")
        for query in ["keep awake", "caffeinate", "スリープ防止"] {
            XCTAssertTrue(PaletteSearch.matches(item, query: query))
        }
        item.action()
        XCTAssertFalse(controller.isActive)
    }
}
