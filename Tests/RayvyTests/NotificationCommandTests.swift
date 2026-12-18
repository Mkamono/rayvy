import XCTest
@testable import Rayvy

final class NotificationCommandTests: XCTestCase {
    func testBannerSubrolesWithoutListIdentifier() {
        XCTAssertTrue(NotificationCommand.isBanner("AXNotificationCenterBanner"))
        XCTAssertTrue(NotificationCommand.isBanner("AXNotificationCenterAlert"))
        XCTAssertFalse(NotificationCommand.isBanner("AXNotificationListItems"))
        XCTAssertFalse(NotificationCommand.isBanner("AXSystemDialog"))
        XCTAssertFalse(NotificationCommand.isBanner(nil))
    }

    func testStacksAreDistinctFromIndividualNotifications() {
        for role in ["AXNotificationCenterAlertStack", "AXNotificationCenterBannerStack"] {
            XCTAssertTrue(NotificationCommand.isStack(role))
            XCTAssertFalse(NotificationCommand.isBanner(role))
        }
        for role in ["AXNotificationCenterAlert", "AXNotificationCenterBanner", "AXGroup", nil] {
            XCTAssertFalse(NotificationCommand.isStack(role))
        }
        XCTAssertFalse(NotificationCommand.isClose("すべて消去"))
    }

    func testExpandedAlertsFollowScreenOrder() {
        let rows = NotificationCommand.topDown([(1, 278), (2, 214), (3, 150), (4, 86)])
        XCTAssertEqual(rows, [4, 3, 2, 1])
        XCTAssertEqual(NotificationCommand.dismiss.targets(rows, position: 1), [4])
    }

    func testPositions() {
        XCTAssertEqual(NotificationCommand.position("通知 2"), 2)
        XCTAssertEqual(NotificationCommand.position("Notification  3"), 3)
        for query in ["通知", "通知 0", "通知 -1", "通知 2 3", "通知 all", "other 1"] {
            XCTAssertNil(NotificationCommand.position(query))
        }
        let banners = ["first", "second", "third"]
        XCTAssertEqual(NotificationCommand.dismiss.targets(banners, position: 2), ["second"])
        XCTAssertTrue(NotificationCommand.dismiss.targets(banners, position: 4).isEmpty)
        XCTAssertTrue(NotificationCommand.dismiss.targets([String](), position: 1).isEmpty)
        XCTAssertEqual(NotificationCommand.banners.targets(banners, position: 1), banners[...])
        XCTAssertTrue(NotificationCommand.clear.targets(banners, position: 1).isEmpty)
    }

    func testOnlyExplicitNotificationActions() {
        XCTAssertTrue(NotificationCommand.isClose("閉じる"))
        XCTAssertTrue(NotificationCommand.isClose("Close"))
        XCTAssertTrue(NotificationCommand.isClearAll("すべての通知を消去"))
        XCTAssertTrue(NotificationCommand.isClearAll("Clear All Notifications"))
        for action in ["AXPress", "開く", "バナーのみを消去", "詳細を表示", "Reply", ""] {
            XCTAssertFalse(NotificationCommand.isClose(action))
            XCTAssertFalse(NotificationCommand.isClearAll(action))
        }
    }

    @MainActor
    func testPaletteSearch() {
        let items = NotificationCommand.allCases.map { $0.item }
        XCTAssertEqual(PaletteSearch.filter(items, query: "通知").count, 4)
        XCTAssertEqual(PaletteSearch.filter(items, query: "notification").count, 4)
        let history = ClipboardHistory(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.reset()
        model.setQuery("通知 2")
        XCTAssertEqual(model.selectedID, "notifications.dismiss.2")
    }
}
