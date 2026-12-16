import XCTest
import TOMLKit
@testable import Rayvy

final class CustomCommandTests: XCTestCase {
    func testAvailabilityAndURLArgument() throws {
        let config = try TOMLDecoder().decode(Config.self, from: """
        [[commands]]
        name = "Search"
        command = "/usr/bin/open"
        args = ["https://www.google.com/search?q={urlQuery}"]
        alias = "g"
        [[commands]]
        name = "Missing"
        command = "/not/a/command"
        [[commands]]
        name = "Missing dependency"
        command = "/usr/bin/open"
        requires = ["/missing/RayvyTest.app"]
        """)
        let commands = CustomCommand.available(config.commands)
        XCTAssertEqual(commands.map(\.name), ["Search"])
        let command = try XCTUnwrap(commands.first)
        XCTAssertNil(command.input(for: "git status"))
        XCTAssertEqual(command.input(for: "G　 文字 列 "), "文字 列")
        XCTAssertEqual(command.arguments("a +&?#日"), ["https://www.google.com/search?q=a%20%2B%26%3F%23%E6%97%A5"])
    }

    @MainActor
    func testAliasDoesNotRunUntilInputAndKeepsClipboardSearchSeparate() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = ClipboardHistory(storageURL: url)
        defer { history.flush(); try? FileManager.default.removeItem(at: url) }
        let model = PaletteViewModel(appIndex: AppIndex(), clipboardHistory: history, onQuitRayvy: {})
        model.customCommands = [CustomCommand(name: "Example Command", command: "/usr/bin/true", alias: "c")]
        model.onActivate = { _ in XCTFail("Unexpected execution") }
        model.reset()
        model.setQuery("Example Command")
        model.activateSelected()
        XCTAssertEqual(model.query, "c ")
        model.activateSelected()
        model.setQuery("c Lock Screen")
        XCTAssertEqual(model.firstResultID, "custom.c")
        model.reset(scopedToClipboard: true)
        model.setQuery("c Lock Screen")
        XCTAssertNil(model.firstResultID)
    }
}
