import Combine
import Foundation

final class DailyCheckSchedule {
    static let launchDelay: TimeInterval = 60
    static let interval: TimeInterval = 24 * 60 * 60

    private(set) var lastCheck: Date?
    var isEnabled: () -> Bool = { true }
    var onDue: () -> Void = {}
    var willChange: () -> Void = {}

    var runInBackground: (DispatchQoS.QoSClass, @escaping () -> Void) -> Void = { priority, work in
        DispatchQueue.global(qos: priority).async(execute: work)
    }
    var deliver: (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }
    var now: () -> Date = Date.init
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var scheduleCheck: (TimeInterval, @escaping () -> Void) -> () -> Void = { interval, fire in
        // Wall-clock time, so a Mac that slept still checks when due.
        let item = DispatchWorkItem(block: fire)
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + interval, execute: item)
        return item.cancel
    }

    private let defaults: UserDefaults
    private let lastCheckKey: String
    private var cancelScheduledCheck: (() -> Void)?
    private var launchedAt: TimeInterval?
    private var observations: [AnyCancellable] = []

    init(defaults: UserDefaults, lastCheckKey: String) {
        self.defaults = defaults
        self.lastCheckKey = lastCheckKey
        lastCheck = defaults.object(forKey: lastCheckKey) as? Date
        // When the user or the network changes the clock, the next check is
        // due at another wall-clock time.
        NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
            .sink { [weak self] _ in
                let reschedule = { [weak self] in
                    guard let self, self.hasStarted else { return }
                    self.reschedule()
                }
                if Thread.isMainThread { reschedule() } else { DispatchQueue.main.async(execute: reschedule) }
            }
            .store(in: &observations)
    }

    var hasStarted: Bool { launchedAt != nil }

    /// When the last check started, never later than now: a check recorded
    /// before the clock was set back is shown as just made.
    var shownLastCheck: Date? { lastCheck.map { min($0, now()) } }

    func start() {
        launchedAt = uptime()
        reschedule()
    }

    /// Records that a check starts now, before asking, so a check cut short
    /// by quitting still counts as the day's check.
    func recordCheck() {
        let started = now()
        willChange()
        lastCheck = started
        defaults.set(started, forKey: lastCheckKey)
    }

    func reschedule() {
        cancelScheduledCheck?()
        cancelScheduledCheck = nil
        guard isEnabled() else { return }
        let wait = max(due.timeIntervalSince(now()), Self.launchDelay - (launchedAt.map { uptime() - $0 } ?? 0), 0)
        cancelScheduledCheck = scheduleCheck(wait) { [weak self] in self?.fired() }
    }

    /// A last check in the future, after the clock was set back, counts as now.
    private var due: Date {
        let now = now()
        return lastCheck.map { min($0, now) + Self.interval } ?? now
    }

    private func fired() {
        cancelScheduledCheck = nil
        guard isEnabled() else { return }
        guard now() >= due else { return reschedule() }
        onDue()
    }
}
