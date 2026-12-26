import Foundation

/// A Host-generated status entry for a resource that outlives a Plugin View.
/// Its adapter owns the stopping policy; stopping a future Task need not
/// mean release or rollback. No Plugin-supplied menu content is accepted.
public struct HostActivity: Equatable {
    public enum Kind: Equatable {
        case keepAwake(KeepAwakeEnd)
        case task(HostTask)
        /// Work an earlier Host left that this one cannot account for. It is
        /// shown to the user, and no Stop request can prove it ended.
        case unaccountedWork(HostText)
    }

    /// What ends a Keep Awake effect, besides Stop.
    public enum KeepAwakeEnd: Equatable {
        case stopOnly
        /// Whole seconds left from the resource's monotonic clock, not wall time.
        case after(seconds: Int, expiresAt: Date?)
        case appExit(String)
    }

    public let id: String
    public let owner: PluginID
    public let pluginName: String
    public internal(set) var kind: Kind

    public init(id: String, owner: PluginID, pluginName: String, kind: Kind) {
        self.id = id
        self.owner = owner
        self.pluginName = pluginName
        self.kind = kind
    }

    public var task: HostTask? {
        if case .task(let task) = kind { return task }
        return nil
    }

    public var isKeepAwake: Bool {
        if case .keepAwake = kind { return true }
        return false
    }

    public var remainingSeconds: Int? {
        if case .keepAwake(.after(let seconds, _)) = kind { return seconds }
        return nil
    }

    public var canStop: Bool {
        switch kind {
        case .keepAwake: return true
        case .task(let task): return task.state == .running
        case .unaccountedWork: return false
        }
    }

    /// What it is, without the Plugin it belongs to.
    public var titleText: HostText {
        switch kind {
        case .keepAwake: return HostText("Keep Awake")
        case .task(let task): return task.nameText
        case .unaccountedWork: return HostText("Activity")
        }
    }

    public var nameText: HostText { HostText("%@ — %@", .verbatim(String(pluginName.prefix(128))), titleText) }

    public var statusText: HostText {
        switch kind {
        case .keepAwake(.stopOnly): return HostText("Until stopped")
        case .keepAwake(.after(let seconds, _)): return Self.remaining(seconds)
        case .keepAwake(.appExit(let app)): return HostText("While %@ is running", .verbatim(app))
        case .task(let task): return task.statusText
        case .unaccountedWork(let status): return status
        }
    }

    public var name: String { nameText.english }
    public var status: String { statusText.english }

    /// What the owning Plugin reads.
    public var json: JSONValue {
        let kindName: String, expiresAt: Date?
        switch kind {
        case .task(let task): return task.json(id: id)
        case .keepAwake(.after(_, let date)): (kindName, expiresAt) = ("keep_awake", date)
        case .keepAwake: (kindName, expiresAt) = ("keep_awake", nil)
        case .unaccountedWork: (kindName, expiresAt) = ("native_lane", nil)
        }
        return .object(["id": .string(id), "kind": .string(kindName), "name": .string(name), "status": .string(status),
                        "expires_at": expiresAt.map { .number($0.timeIntervalSince1970) } ?? .null])
    }

    private static func remaining(_ seconds: Int) -> HostText {
        func padded(_ value: Int) -> HostText { .verbatim(String(format: "%02d", value)) }
        if seconds >= 3_600 {
            return HostText("%@h %@m %@s remaining", .verbatim(String(seconds / 3_600)), padded((seconds / 60) % 60), padded(seconds % 60))
        }
        if seconds >= 60 { return HostText("%@m %@s remaining", .verbatim(String(seconds / 60)), padded(seconds % 60)) }
        return HostText("%@s remaining", .verbatim(String(seconds)))
    }
}

/// What the Host knows about one Task: its own windows and menus show it, and
/// the Plugin that started it reads it as JSON.
public struct HostTask: Equatable {
    public enum State: Equatable {
        case running, stopping
        case ended(Outcome)
    }

    /// How a Task ended, as reviewed-tools.schema.json lists it.
    public enum Outcome: String {
        case completed, failed, stopped, interrupted, unknown

        var text: HostText {
            switch self {
            case .completed: return HostText("completed")
            case .failed: return HostText("failed")
            case .stopped: return HostText("stopped")
            case .interrupted: return HostText("interrupted")
            case .unknown: return HostText("unknown")
            }
        }
    }

    public struct Package: Equatable {
        public let name: String
        public let kind: String
        public init(name: String, kind: String) { self.name = name; self.kind = kind }
    }

    /// The operation's title, such as Upgrade.
    public var title: HostText
    public var tool = "homebrew"
    public var operation = "unknown"
    public var package: Package?
    public var state: State
    public var stage = ""
    /// The tool's own result, once the Task ended.
    public var result: JSONValue?
    public var preventsIdleSleep = true
    public var log: [String] = []
    public var output: String?
    public var isOutputTruncated = false
    public var elapsedSeconds = 0
    public var startedAt: Date?
    public var endedAt: Date?
    /// How many packages an upgrade covers.
    public var packageCount: Int?

    public init(title: HostText, state: State = .running, stage: String = "") {
        self.title = title
        self.state = state
        self.stage = stage
    }

    public var isEnded: Bool {
        if case .ended = state { return true }
        return false
    }

    public var outcome: Outcome? {
        if case .ended(let outcome) = state { return outcome }
        return nil
    }

    /// It ended, and macOS must restart to finish what it did. The outcome of
    /// such a Task is failed; its stage says what it waits for.
    public var awaitsRestart: Bool { isEnded && stage == "awaiting restart" }

    /// A Task is named by its operation, then its package, which stays as it is.
    public var nameText: HostText {
        guard let package else { return title }
        return HostText("%@ %@", title, .verbatim(String(package.name.prefix(128))))
    }

    /// The stage stays as the Task runner reports it.
    var statusText: HostText {
        switch (state, preventsIdleSleep) {
        case (.ended(let outcome), _): return HostText("Ended: %@", outcome.text)
        case (.running, true): return HostText("Running: %@ — prevents idle system sleep", .verbatim(stage))
        case (.running, false): return HostText("Running: %@ — idle sleep prevention unavailable", .verbatim(stage))
        case (.stopping, true): return HostText("Stopping: %@ — prevents idle system sleep", .verbatim(stage))
        case (.stopping, false): return HostText("Stopping: %@ — idle sleep prevention unavailable", .verbatim(stage))
        }
    }

    func json(id: String) -> JSONValue {
        let status: String
        switch state {
        case .running: status = "running"
        case .stopping: status = "stopping"
        case .ended: status = "ended"
        }
        var fields: [String: JSONValue] = [
            "id": .string(id), "kind": .string("task"), "tool": .string(tool),
            "name": .string(String(nameText.english.prefix(256))), "status": .string(status),
            "operation": .string(operation), "stage": .string(state == .stopping ? "stopping" : stage),
            "elapsed_seconds": .number(Double(elapsedSeconds)), "log": .array(log.map(JSONValue.string)),
            "prevents_idle_sleep": .bool(preventsIdleSleep)
        ]
        if let package { fields["package"] = .object(["name": .string(package.name), "kind": .string(package.kind)]) }
        if let output {
            fields["output"] = .string(output)
            fields["output_truncated"] = .bool(isOutputTruncated)
        }
        if isEnded, let result { fields["result"] = result }
        return .object(fields)
    }
}
