import AppKit

/// Monotonic deadlines, with no dependency on AppKit or wall-clock time.
struct AutoQuitSchedule {
    private(set) var deadlines: [pid_t: TimeInterval] = [:]
    private(set) var foreground: pid_t?
    private(set) var asleep = false

    mutating func activate(_ pid: pid_t, rayvy: pid_t, previousDelay: Int?, now: TimeInterval) {
        guard pid != rayvy else { return }
        if let old = foreground, old != pid { reset(old, seconds: previousDelay, now: now) }
        foreground = pid
        deadlines[pid] = nil
    }

    mutating func reset(_ pid: pid_t, seconds: Int?, now: TimeInterval) {
        deadlines[pid] = seconds.map { now + Double($0) }
    }

    mutating func remove(_ pid: pid_t) {
        deadlines[pid] = nil
        if foreground == pid { foreground = nil }
    }

    mutating func sleep() { asleep = true }

    mutating func wake(now: TimeInterval, delay: (pid_t) -> Int?) {
        asleep = false
        for pid in Array(deadlines.keys) { reset(pid, seconds: delay(pid), now: now) }
    }

    mutating func takeDue(now: TimeInterval) -> [pid_t] {
        guard !asleep else { return [] }
        let due = deadlines.compactMap { $0.value <= now ? $0.key : nil }
        for pid in due { deadlines[pid] = nil }
        return due
    }
}

@MainActor
final class AutoQuit: NSObject {
    private var delays: [String: Int] = [:]
    private var protectPlayback: [String: Bool] = [:]
    private var apps: [pid_t: NSRunningApplication] = [:]
    private var schedule = AutoQuitSchedule()
    private var timer: Timer?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private var pendingConfig = false

    override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(activated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(terminated), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        if let front = NSWorkspace.shared.frontmostApplication { activate(front) }
    }

    static func canConfigure(_ id: String) -> Bool {
        !id.isEmpty && id != "com.apple.finder" && id != Bundle.main.bundleIdentifier
    }

    // Suspend expiry during the watcher's debounce, including invalid or deleted config.
    func configChanging() {
        pendingConfig = true
        timer?.invalidate()
    }

    func update(_ rules: [String: Int], playback: [String: Bool] = [:]) {
        pendingConfig = false
        let old = delays
        delays = rules.filter { AutoQuitDelay.validSeconds.contains($0.value) && Self.canConfigure($0.key) }
        protectPlayback = playback
        if old != delays {
            for app in SystemActions.runningApplications() {
                guard let id = app.bundleIdentifier, old[id] != delays[id] else { continue }
                let pid = app.processIdentifier
                apps[pid] = delays[id] == nil ? nil : app
                let active = app.isActive || schedule.foreground == pid
                schedule.reset(pid, seconds: active ? nil : delays[id], now: now)
            }
        }
        arm()
    }

    private func activate(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid != ownPID else { return }
        let previous = schedule.foreground.flatMap { apps[$0]?.bundleIdentifier }.flatMap { delays[$0] }
        schedule.activate(pid, rayvy: ownPID, previousDelay: previous, now: now)
        if app.activationPolicy == .regular, let id = app.bundleIdentifier, delays[id] != nil { apps[pid] = app }
        arm()
    }

    @objc private func activated(_ event: Notification) {
        if let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { activate(app) }
    }

    @objc private func terminated(_ event: Notification) {
        guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        apps[app.processIdentifier] = nil
        schedule.remove(app.processIdentifier)
        arm()
    }

    @objc private func sleep(_ event: Notification) {
        schedule.sleep()
        timer?.invalidate()
    }

    @objc private func wake(_ event: Notification) {
        if let front = NSWorkspace.shared.frontmostApplication { activate(front) }
        schedule.wake(now: now) { [apps, delays] pid in
            apps[pid]?.bundleIdentifier.flatMap { delays[$0] }
        }
        arm()
    }

    private func arm() {
        timer?.invalidate()
        timer = nil
        guard !pendingConfig, !schedule.asleep, let next = schedule.deadlines.values.min() else { return }
        timer = Timer.scheduledTimer(withTimeInterval: max(0.001, next - now), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.expire() }
        }
    }

    private func expire() {
        guard !pendingConfig else { return }
        for pid in schedule.takeDue(now: now) {
            guard let app = apps[pid], !app.isTerminated, app.activationPolicy == .regular,
                  let id = app.bundleIdentifier, let seconds = delays[id],
                  !app.isActive, app != NSWorkspace.shared.frontmostApplication else { continue }
            if protectPlayback[id] == true && PlaybackGuard.isBusy(app) {
                schedule.reset(pid, seconds: max(30, seconds), now: now)
            } else if !app.isActive && app != NSWorkspace.shared.frontmostApplication {
                app.terminate()
            }
        }
        arm()
    }
}
