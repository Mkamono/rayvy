import XCTest
@testable import Rayvy

final class AppUsageTests: XCTestCase {
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let now = Date(timeIntervalSince1970: 1700000000)

    private func app(_ name: String) -> PaletteItem {
        PaletteItem(id: "app." + name, section: .applications, title: name, subtitle: nil, action: {})
    }

    @MainActor
    func testRankingAndPersistence() {
        defer { try? FileManager.default.removeItem(at: url) }
        let usage = AppUsage(url: url)
        let apps = ["Slack", "Slack Helper", "Studio"].map(app)
        XCTAssertEqual(usage.results(apps, query: "s").map(\.title), apps.map(\.title))
        usage.record(bundleID: "Studio", query: "s", now: now)
        usage.record(bundleID: "Slack Helper", query: "slack", now: now)
        for _ in 0..<3 { usage.record(bundleID: "Slack Helper", now: now) }
        usage.flush()
        let saved = AppUsage(url: url)
        XCTAssertEqual(saved.results(apps, query: "S", now: now).first?.title, "Studio")
        XCTAssertEqual(saved.results(apps, query: "SLACK", now: now).first?.title, "Slack")
        XCTAssertEqual(saved.results(apps, query: "sl", now: now).first?.title, "Slack Helper")
        XCTAssertEqual(saved.results(apps, query: "", now: now).first?.title, "Slack Helper")
        XCTAssertTrue(saved.results(apps, query: "xyz").isEmpty)
    }

    @MainActor
    func testMixedRanking() {
        let usage = AppUsage(url: url)
        defer { usage.flush(); try? FileManager.default.removeItem(at: url) }
        let lock = PaletteItem(id: "system.lockScreen", section: .commands, title: "Lock Screen", subtitle: nil, action: {})
        let apps = [app("Clock"), app("Locksmith")]
        func first(_ query: String) -> String? {
            usage.results(apps, commands: [lock], query: query, now: now).first?.title
        }
        XCTAssertEqual(first("loc"), "Locksmith")
        usage.record(id: lock.id, query: "loc", now: now)
        XCTAssertEqual(first("LOC"), "Lock Screen")
        XCTAssertEqual(first("lock"), "Lock Screen")
        usage.record(bundleID: "Clock", query: "lock", now: now)
        XCTAssertEqual(first("lock"), "Clock")
    }

    @MainActor
    func testFrequentSettingsAndCommandsRankWithoutTyping() {
        let usage = AppUsage(url: url)
        defer { usage.flush(); try? FileManager.default.removeItem(at: url) }
        let settings = PaletteItem(id: "settings.wifi", section: .settings, title: "Wi-Fi", subtitle: nil, action: {})
        let lock = PaletteItem(id: "system.lockScreen", section: .commands, title: "Lock Screen", subtitle: nil, action: {})
        usage.record(id: lock.id, query: "lock", now: now)
        usage.record(id: settings.id, query: "wifi", now: now)
        usage.record(id: settings.id, query: "wifi", now: now)
        XCTAssertEqual(usage.results([app("A")], commands: [lock, settings], query: "", now: now).map(\.id),
                       [settings.id, lock.id, "app.A"])
    }

    @MainActor
    func testDisruptiveCommandsRequireSearchRegardlessOfUsage() {
        let usage = AppUsage(url: url)
        defer { usage.flush(); try? FileManager.default.removeItem(at: url) }
        let commands = ["system.restart", "system.shutdown", "system.quitAll", "system.lockScreen"].map {
            PaletteItem(id: $0, section: .commands, title: "Test " + $0, subtitle: nil, action: {})
        }
        for item in commands { usage.record(id: item.id, query: "test", now: now) }
        for query in ["", " "] {
            XCTAssertEqual(usage.results([], commands: commands, query: query, now: now).map { $0.id }, ["system.lockScreen"])
        }
        XCTAssertEqual(usage.results([], commands: commands, query: "test", now: now).count, 4)
    }

    @MainActor
    func testRankingRetainsMatchesAndDecays() {
        let usage = AppUsage(url: url)
        defer { usage.flush(); try? FileManager.default.removeItem(at: url) }
        let apps = (0...11).map { app("Item \($0)") }
        for _ in 0..<3 { usage.record(bundleID: "Item 11", now: now) }
        let later = now.addingTimeInterval(60 * 86400)
        let first = usage.results(apps, query: "", now: now)
        XCTAssertEqual(first.count, apps.count)
        let commands = (0..<8).map { PaletteItem(id: String($0), section: .commands, title: "Item", subtitle: nil, action: {}) }
        XCTAssertEqual(usage.results(apps, commands: commands, query: "item").count, 20)
        XCTAssertEqual(first.first?.title, "Item 11")
        usage.record(bundleID: "Item 3", now: later)
        XCTAssertEqual(usage.results(apps, query: "", now: later).first?.title, "Item 3")
    }
}
