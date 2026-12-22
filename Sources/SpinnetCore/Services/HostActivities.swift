import Foundation

/// A Host-generated status entry for a resource that outlives a Plugin View.
/// Its adapter owns the stopping policy; stopping a future Task need not
/// mean release or rollback. No Plugin-supplied menu content is accepted.
public struct HostActivity: Equatable {
    public let id: String
    public let owner: PluginID
    public let pluginName: String
    public let kind: String
    public let status: String
    public let expiresAt: Date?
    /// Whole seconds left from the resource's monotonic clock, not wall time.
    public let remainingSeconds: Int?
    public var detail: JSONValue? = nil
    public var taskStartedAt: Date? = nil
    public var taskEndedAt: Date? = nil
    public var taskPackageCount: Int? = nil
    public var canStop: Bool { kind != "native_lane" && (kind != "task" || detail?.value(atPointer: "/status") == .string("running")) }

    public var name: String {
        if kind == "inspection" { return "\(pluginName.prefix(128)) — Native Inspection" }
        if kind == "task", case .string(let task)? = detail?.value(atPointer: "/name") { return "\(pluginName.prefix(128)) — \(task.prefix(128))" }
        return "\(pluginName) — \(kind == "keep_awake" ? "Keep Awake" : "Activity")"
    }
    public var json: JSONValue {
        if let detail { return detail }
        return .object(["id": .string(id), "kind": .string(kind), "name": .string(name),
                 "status": .string(status), "expires_at": expiresAt.map { .number($0.timeIntervalSince1970) } ?? .null])
    }
}

/// Thread-safe, in-memory ownership and Status Item controls. The Host may
/// stop any entry; Plugins can see/stop only their own. Registration is
/// bounded and explicit. Nothing is recovered when the Host starts again.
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
    public func register(owner: PluginID, pluginName: String, kind: String, status: String,
                         expiresAt: Date? = nil, remainingSeconds: (() -> Int)? = nil,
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
                                    owner: owner, pluginName: String(pluginName.prefix(256)), kind: kind,
                                    status: status, expiresAt: expiresAt, remainingSeconds: remainingSeconds?())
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
            let held = entry.activity
            let remaining = entry.remainingSeconds.map { max(0, $0()) }
            var snapshot = HostActivity(id: held.id, owner: held.owner, pluginName: held.pluginName, kind: held.kind,
                                status: remaining.map(Self.remainingStatus) ?? held.status,
                                expiresAt: held.expiresAt, remainingSeconds: remaining)
            snapshot.detail = held.detail
            snapshot.taskStartedAt = held.taskStartedAt
            snapshot.taskEndedAt = held.taskEndedAt
            snapshot.taskPackageCount = held.taskPackageCount
            return snapshot
        }
    }

    private static func sorted(_ activities: [HostActivity]) -> [HostActivity] {
        activities.sorted {
            let leftEnded = $0.detail?.value(atPointer: "/status") == .string("ended")
            let rightEnded = $1.detail?.value(atPointer: "/status") == .string("ended")
            if leftEnded != rightEnded { return !leftEnded }
            return $0.id < $1.id
        }
    }

    private static func remainingStatus(_ seconds: Int) -> String {
        let secondsPart = String(format: "%02d", seconds % 60)
        if seconds >= 3_600 {
            let minutesPart = String(format: "%02d", (seconds / 60) % 60)
            return "\(seconds / 3_600)h \(minutesPart)m \(secondsPart)s remaining"
        }
        if seconds >= 60 { return "\(seconds / 60)m \(secondsPart)s remaining" }
        return "\(seconds)s remaining"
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

    /// The resource chooses when to call this: effects release on any owner
    /// change; future mutating Tasks may instead detach. View closure never
    /// calls it.
    public func invalidate(_ owner: PluginID) {
        list(for: owner).forEach { stop($0.id, for: owner) }
    }

    public func updateTask(_ id: String, status: String, detail: JSONValue, detached: Bool = false,
                           endedAt: Date? = nil, startedAt: Date? = nil, packageCount: Int? = nil) {
        lock.lock()
        guard var entry = entries[id], entry.activity.kind == "task" else { lock.unlock(); return }
        let held = entry.activity
        entry.activity = HostActivity(id: id, owner: held.owner, pluginName: held.pluginName, kind: "task", status: status, expiresAt: nil, remainingSeconds: nil)
        entry.activity.detail = detail
        entry.visibleToOwner = !detached
        if detail.value(atPointer: "/status") == .string("ended") {
            if entry.endedOrder == nil { nextEndedOrder &+= 1; entry.endedOrder = nextEndedOrder }
            entry.endedAt = endedAt ?? entry.endedAt ?? now()
        } else { entry.endedOrder = nil; entry.endedAt = nil }
        entry.activity.taskStartedAt = startedAt ?? held.taskStartedAt
        entry.activity.taskEndedAt = entry.endedAt
        entry.activity.taskPackageCount = packageCount ?? held.taskPackageCount
        for key in observations.keys where observations[key]?.owner == held.owner {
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

    /// Private Host resources retain their Stop entry until their adapter
    /// proves completion. Updating text never changes Plugin visibility.
    public func updateStatus(_ id: String, status: String) {
        lock.lock()
        guard var entry = entries[id] else { lock.unlock(); return }
        let held = entry.activity
        entry.activity = HostActivity(id: held.id, owner: held.owner, pluginName: held.pluginName, kind: held.kind,
            status: String(status.prefix(512)), expiresAt: held.expiresAt, remainingSeconds: held.remainingSeconds,
            detail: held.detail, taskStartedAt: held.taskStartedAt, taskEndedAt: held.taskEndedAt,
            taskPackageCount: held.taskPackageCount)
        entries[id] = entry
        let changed = Array(observers.values); lock.unlock(); changed.forEach { $0() }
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
        guard let entry = entries[id], entry.activity.kind == "task",
              entry.activity.detail?.value(atPointer: "/status") == .string("ended") else {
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
        list().filter { $0.kind == "task" && $0.detail?.value(atPointer: "/status") == .string("ended") }
            .forEach { clearEndedTask($0.id) }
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
