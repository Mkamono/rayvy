import AppKit

@MainActor
enum AutoQuitDialog {
    static func label(_ seconds: Int?) -> String {
        guard let seconds else { return "Off" }
        return seconds.isMultiple(of: 60) ? "\(seconds / 60) min" : "\(seconds) sec"
    }

    static let presets = [30, 60, 180, 300, 600, 1800]
    static func parse(_ text: String) -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value == "Off" { return 0 }
        if let preset = presets.first(where: { label($0) == value }) { return preset }
        guard let seconds = Int(value), AutoQuit.validSeconds.contains(seconds) else { return nil }
        return seconds
    }

    static func show(name: String, bundleID: String, current: Int?) {
        let alert = NSAlert()
        alert.messageText = "Auto Quit — \(name)"
        alert.informativeText = "Quit after you switch away. Returning to the app cancels the timer. Choose a delay or type seconds (1–86400)."
        let input = NSComboBox(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        input.addItems(withObjectValues: ["Off"] + presets.map { label($0) })
        input.numberOfVisibleItems = input.numberOfItems
        if let current, !presets.contains(current) {
            input.stringValue = String(current)
        } else {
            input.selectItem(withObjectValue: label(current))
        }
        alert.accessoryView = input
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = input
        while alert.runModal() == .alertFirstButtonReturn {
            guard let seconds = parse(input.stringValue) else {
                alert.informativeText = "Choose Off, a preset, or enter a whole number of seconds from 1 to 86400."
                continue
            }
            let delay = seconds == 0 ? nil : seconds
            guard delay != current else { return }
            do {
                try ConfigWriter.setAutoQuit(seconds: delay, bundleID: bundleID)
                return
            } catch {
                alert.informativeText = "Could not save config.toml. Check the file and try again."
            }
        }
    }
}
