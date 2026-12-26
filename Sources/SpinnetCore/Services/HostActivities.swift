import Foundation

public enum EndedTaskRetention: String, CaseIterable {
    case immediately, oneHour, oneDay, sevenDays, never

    public var interval: TimeInterval? {
        switch self {
        case .immediately: return 0
        case .oneHour: return 3_600
        case .oneDay: return 86_400
        case .sevenDays: return 604_800
        case .never: return nil
        }
    }
}

/// Thread-safe, in-memory ownership and Status Item controls. The Host may
/// stop any entry; Plugins can see/stop only their own. Registration is
/// bounded and explicit. Nothing is recovered when the Host starts again.
public final class HostActivities {
    public static let maximumPerPlugin = 8
    public static let maximumTotal = 64
    public static let visibleRefreshInterval: TimeInterval = 1
    private struct Entry { var activity: HostActivity; let remainingSeconds: (() -> Int)?; let stop: () -> Void; var visibleToOwner = true; let removesOnStop: Bool; let onClear: (() -> Void)?; var endedOrder: UInt64? = nil; var endedAt: Date? = nil }
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var observers: [UUID: () -> Void] = [:]
    private var nextEndedOrder: UInt64 = 0
    private struct Completion { let activity: HostActivity; let order: UInt64 }
    private struct ObservationState {
        let owner: PluginID
        var completions: [String: Completion] = [:]
    }
    private var observations: [UUID: ObservationState] = [:]

    /// A visible source's bounded completion mailbox. Task history may be
    /// cleared before the next sample; that must not erase the workflow's result.
    public final class Observation {
        private weak var activities: HostActivities?
        private let id: UUID
        fileprivate init(activities: HostActivities, id: UUID) {
            self.activities = activities; self.id = id
        }
        public func list() -> [HostActivity] { activities?.observedList(id) ?? [] }
        public func cancel() { activities?.removeObservation(id) }
        deinit { cancel() }
    }

    public func observe(for owner: PluginID) -> Observation {
        lock.lock(); defer { lock.unlock() }
        let id = UUID()
        observations[id] = ObservationState(owner: owner)
        return Observation(activities: self, id: id)
    }

    private func removeObservation(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        observations[id] = nil
    }

    private func observedList(_ id: UUID) -> [HostActivity] {
        lock.lock()
        guard let observation = observations[id] else { lock.unlock(); return [] }
        let current = entries.values.filter { $0.visibleToOwner && $0.activity.owner == observation.owner }
        var completions = observation.completions
        for entry in current where entry.endedOrder != nil {
            completions[entry.activity.id] = Completion(activity: entry.activity, order: entry.endedOrder!)
        }
        lock.unlock()
        let active = Self.snapshots(current.filter { $0.endedOrder == nil })
        let ended = completions.values.sorted { $0.order > $1.order }
            .prefix(max(0, Self.maximumPerPlugin - active.count)).map(\.activity)
        return Self.sorted(active + ended)
    }

    private let now: () -> Date
    private var retention: EndedTaskRetention

    public init(retention: EndedTaskRetention = .oneHour, now: @escaping () -> Date = Date.init) {
        self.retention = retention
        self.now = now
    }

    public func setEndedTaskRetention(_ value: EndedTaskRetention) {
        lock.lock(); retention = value; lock.unlock()
        expireEndedTasks()
    }

    public func shouldExpireEndedTask(at endedAt: Date?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if retention == .immediately { return true }
        guard let endedAt, let interval = retention.interval else { return false }
        return endedAt <= now().addingTimeInterval(-interval)
    }

    /// Remove expired history through the same adapter as explicit clearing.
    public func expireEndedTasks() {
        lock.lock()
        guard let interval = retention.interval else { lock.unlock(); return }
        let cutoff = now().addingTimeInterval(-interval)
        let expired = entries.values.filter { $0.endedAt.map { retention == .immediately || $0 <= cutoff } ?? false }
        expired.forEach { entries[$0.activity.id] = nil }
        let changed = expired.isEmpty ? [] : Array(observers.values)
        lock.unlock()
        expired.forEach { $0.onClear?() }
        changed.forEach { $0() }
    }

    @discardableResult
    public func register(owner: PluginID, pluginName: String, kind: HostActivity.Kind,
                         remainingSeconds: (() -> Int)? = nil,
                         id: String? = nil, visibleToOwner: Bool = true, removesOnStop: Bool = true,
                         onClear: (() -> Void)? = nil, stop: @escaping () -> Void) throws -> HostActivity {
        lock.lock()
        let active = entries.values.filter { $0.endedOrder == nil }
        guard active.count < Self.maximumTotal,
              active.filter({ $0.activity.owner == owner }).count < Self.maximumPerPlugin else {
            lock.unlock()
            throw PluginHostServiceError.failed("The Host activity limit was reached")
        }
        var evicted: [() -> Void] = []
        if entries.values.filter({ $0.activity.owner == owner }).count >= Self.maximumPerPlugin,
           let oldest = entries.values.filter({ $0.activity.owner == owner && $0.endedOrder != nil })
                .min(by: { $0.endedOrder! < $1.endedOrder! }) {
            entries[oldest.activity.id] = nil
            if let clear = oldest.onClear { evicted.append(clear) }
        }
        if entries.count >= Self.maximumTotal,
           let oldest = entries.values.filter({ $0.endedOrder != nil }).min(by: { $0.endedOrder! < $1.endedOrder! }) {
            entries[oldest.activity.id] = nil
            if let clear = oldest.onClear { evicted.append(clear) }
        }
        let activity = HostActivity(id: id ?? "activity_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
                                    owner: owner, pluginName: String(pluginName.prefix(256)), kind: kind)
        entries[activity.id] = Entry(activity: activity, remainingSeconds: remainingSeconds, stop: stop, visibleToOwner: visibleToOwner, removesOnStop: removesOnStop, onClear: onClear)
        let changed = Array(observers.values)
        lock.unlock()
        evicted.forEach { $0() }
        changed.forEach { $0() }
        return activity
    }

    public func list(for owner: PluginID? = nil) -> [HostActivity] {
        lock.lock()
        let snapshots = entries.values.filter { owner == nil || ($0.visibleToOwner && $0.activity.owner == owner) }
        lock.unlock()
        return Self.sorted(Self.snapshots(snapshots))
    }

    private static func snapshots(_ entries: [Entry]) -> [HostActivity] {
        entries.map { entry in
            var activity = entry.activity
            if let remaining = entry.remainingSeconds, case .keepAwake(.after(_, let expiresAt)) = activity.kind {
                activity.kind = .keepAwake(.after(seconds: max(0, remaining()), expiresAt: expiresAt))
            }
            return activity
        }
    }

    private static func sorted(_ activities: [HostActivity]) -> [HostActivity] {
        activities.sorted {
            let leftEnded = $0.task?.isEnded == true
            let rightEnded = $1.task?.isEnded == true
            if leftEnded != rightEnded { return !leftEnded }
            return $0.id < $1.id
        }
    }

    /// Removes the entry before calling its stop adapter, ensuring races
    /// among expiry, owner invalidation and explicit stop release once.
    @discardableResult
    public func stop(_ id: String, for owner: PluginID? = nil) -> Bool {
        lock.lock()
        guard let entry = entries[id], owner == nil || (entry.visibleToOwner && entry.activity.owner == owner) else {
            lock.unlock(); return false
        }
        if entry.removesOnStop { entries[id] = nil }
        let changed = Array(observers.values)
        lock.unlock()
        entry.stop()
        changed.forEach { $0() }
        return true
    }

    /// A Task that ends without a time of its own ends now.
    public func updateTask(_ id: String, _ task: HostTask, detached: Bool = false) {
        lock.lock()
        guard var entry = entries[id], let held = entry.activity.task else { lock.unlock(); return }
        let owner = entry.activity.owner
        var task = task
        entry.visibleToOwner = !detached
        if task.isEnded {
            if entry.endedOrder == nil { nextEndedOrder &+= 1; entry.endedOrder = nextEndedOrder }
            entry.endedAt = task.endedAt ?? entry.endedAt ?? now()
        } else { entry.endedOrder = nil; entry.endedAt = nil }
        task.startedAt = task.startedAt ?? held.startedAt
        task.endedAt = entry.endedAt
        entry.activity.kind = .task(task)
        for key in observations.keys where observations[key]?.owner == owner {
            if detached {
                observations[key]?.completions[id] = nil
            } else if let order = entry.endedOrder {
                observations[key]?.completions[id] = Completion(activity: entry.activity, order: order)
                if let completed = observations[key]?.completions, completed.count > Self.maximumPerPlugin,
                   let oldest = completed.min(by: { $0.value.order < $1.value.order })?.key {
                    observations[key]?.completions[oldest] = nil
                }
            }
        }
        let clearImmediately = entry.endedOrder != nil && retention == .immediately
        entries[id] = clearImmediately ? nil : entry
        let changed = Array(observers.values)
        lock.unlock()
        if clearImmediately { entry.onClear?() }
        changed.forEach { $0() }
    }

    public func removeEndedTask(_ id: String) {
        lock.lock()
        guard entries.removeValue(forKey: id) != nil else { lock.unlock(); return }
        let changed = Array(observers.values); lock.unlock(); changed.forEach { $0() }
    }

    /// Clearing history is a Host control, not a Plugin Stop request.
    @discardableResult
    public func clearEndedTask(_ id: String) -> Bool {
        lock.lock()
        guard let entry = entries[id], entry.activity.task?.isEnded == true else {
            lock.unlock(); return false
        }
        entries[id] = nil
        let changed = Array(observers.values)
        lock.unlock()
        entry.onClear?()
        changed.forEach { $0() }
        return true
    }

    public func clearEndedTasks() {
        list().filter { $0.task?.isEnded == true }.forEach { clearEndedTask($0.id) }
    }

    public func shutdown() { list().forEach { stop($0.id) } }

    @discardableResult
    public func observeChanges(_ changed: @escaping () -> Void) -> UUID {
        lock.lock(); defer { lock.unlock() }
        let token = UUID(); observers[token] = changed; return token
    }

    public func removeChangeObserver(_ token: UUID) {
        lock.lock(); observers[token] = nil; lock.unlock()
    }
}
