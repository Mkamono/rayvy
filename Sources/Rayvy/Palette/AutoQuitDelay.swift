import Foundation

enum AutoQuitDelay {
    static let validSeconds = 1...
    static let presets = [30, 60, 180, 300, 600, 1800]

    static func label(_ seconds: Int?) -> String {
        guard let seconds else { return "Off" }
        if seconds.isMultiple(of: 3600) { return "\(seconds / 3600) hr" }
        return seconds.isMultiple(of: 60) ? "\(seconds / 60) min" : "\(seconds) sec"
    }

    static func parse(_ text: String) -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value == "off" { return 0 }
        let digits = value.prefix { $0.isASCII && $0.isNumber }
        guard let number = Int(digits), validSeconds.contains(number) else { return nil }
        let factor: Int
        switch value.dropFirst(digits.count).trimmingCharacters(in: .whitespaces) {
        case "", "s", "sec": factor = 1
        case "m", "min": factor = 60
        case "h", "hr": factor = 3600
        default: return nil
        }
        let (seconds, overflow) = number.multipliedReportingOverflow(by: factor)
        return overflow ? nil : seconds
    }
}
