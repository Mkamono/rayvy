import ApplicationServices
import Foundation

/// Synthesizes a ⌘V keystroke into whatever app is frontmost, used so selecting a Clipboard
/// History item pastes it immediately instead of just leaving it on the pasteboard for the user to
/// paste themselves.
enum PasteSimulator {
    private static let vKeyCode: CGKeyCode = 9 // ANSI "v"

    @MainActor
    static func pasteIntoFrontmostApp() {
        guard AccessibilityPermission.ensureTrust() else { return }

        // The palette's hide (which restores focus to the app the paste should land in) is still
        // settling when the caller's action runs, so give it a moment before posting the keys.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard let source = CGEventSource(stateID: .hidSystemState) else { return }

            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true)
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
            keyDown?.flags = .maskCommand
            keyUp?.flags = .maskCommand

            keyDown?.post(tap: .cghidEventTap)
            keyUp?.post(tap: .cghidEventTap)
        }
    }
}
