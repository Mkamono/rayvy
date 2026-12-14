import AppKit

/// One pending request per process. A cancelled quit never retries until the next switch.
@MainActor
final class AutoQuit: NSObject {
    static let validSeconds = 1...86_400
    private var delays: [String: Int] = [:]
    private var timers: [pid_t: Timer] = [:]

    override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(deactivated), name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
        for event in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(activatedOrTerminated), name: event, object: nil)
        }
    }

    func update(_ rules: [String: Int]) {
        let old = delays
        delays = rules.filter { Self.validSeconds.contains($0.value) && Self.canConfigure($0.key) }
        guard old != delays else { return }
        for app in SystemActions.runningApplications() {
            guard let id = app.bundleIdentifier, old[id] != delays[id] else { continue }
            cancel(app.processIdentifier)
            if !app.isActive { schedule(app) }
        }
    }

    static func canConfigure(_ id: String) -> Bool {
        !id.isEmpty && id != "com.apple.finder" && id != Bundle.main.bundleIdentifier
    }

    @objc private func deactivated(_ event: Notification) {
        guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        schedule(app)
    }

    @objc private func activatedOrTerminated(_ event: Notification) {
        guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        cancel(app.processIdentifier)
    }

    private func cancel(_ pid: pid_t) {
        timers.removeValue(forKey: pid)?.invalidate()
    }

    private func schedule(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, let seconds = delays[id], app.activationPolicy == .regular else { return }
        let pid = app.processIdentifier
        cancel(pid)
        timers[pid] = Timer.scheduledTimer(withTimeInterval: Double(seconds), repeats: false) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.timers[pid] === timer else { return }
                self.timers[pid] = nil
                guard self.delays[id] == seconds, !app.isTerminated, !app.isActive,
                      app.activationPolicy == .regular, NSWorkspace.shared.frontmostApplication != app,
                      ConfigLoader.reload()?.autoQuit[id] == seconds else { return }
                app.terminate()
            }
        }
    }
}
