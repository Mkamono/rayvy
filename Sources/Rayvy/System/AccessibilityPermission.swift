import ApplicationServices

@MainActor
enum AccessibilityPermission {
    private static var hasPrompted = false

    nonisolated static var isTrusted: Bool { AXIsProcessTrusted() }

    static func ensureTrust() -> Bool {
        if isTrusted { return true }
        guard !hasPrompted else { return false }
        hasPrompted = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
