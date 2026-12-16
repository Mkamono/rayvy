import AppKit
import Foundation

/// Polls `NSPasteboard.general` for changes and forwards new text to `ClipboardHistory`.
/// Skips items marked concealed/transient (password managers) and copies made while an
/// excluded app is frontmost.
final class ClipboardMonitor {
    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let history: ClipboardHistory
    private var activation: NSObjectProtocol?
    private var previousApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    private var timer: Timer?
    private var lastChangeCount: Int
    var isEnabled: Bool
    var excludedBundleIDs: Set<String>

    init(history: ClipboardHistory, isEnabled: Bool, excludedBundleIDs: [String]) {
        self.history = history
        self.isEnabled = isEnabled
        self.excludedBundleIDs = Set(excludedBundleIDs)
        self.lastChangeCount = NSPasteboard.general.changeCount
    }

    func start() {
        stop()
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.pollPasteboard() }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.pollPasteboard()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        timer?.invalidate()
        timer = nil
    }

    static func allows(previous: String?, current: String?, excluded: Set<String>) -> Bool {
        guard !excluded.isEmpty else { return true }
        guard let previous, let current else { return false }
        return !excluded.contains(previous) && !excluded.contains(current)
    }

    private func pollPasteboard() {
        let current = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let previous = previousApp
        previousApp = current
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        guard isEnabled else { return }

        guard Self.allows(previous: previous, current: current, excluded: excludedBundleIDs) else { return }

        guard let item = pasteboard.pasteboardItems?.first else { return }
        if item.types.contains(Self.concealedType) || item.types.contains(Self.transientType) {
            return
        }

        guard let text = item.string(forType: .string), !text.isEmpty else { return }
        history.add(text: text)
    }
}
