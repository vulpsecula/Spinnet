import Foundation

public enum ActionExecutionState: Equatable {
    case running(progressVisible: Bool)
    case finished(ActionOutcome)
}

/// Host-visible lifecycle. Callbacks and public methods belong to the same
/// serial UI executor. Execution itself must return immediately and finish
/// asynchronously on that executor, so a blocked service cannot block timers.
public final class ActionLifecycle {
    public typealias Schedule = (TimeInterval, @escaping () -> Void) -> Void
    public typealias Execute = (ActionConfiguration, ActionExecutionControl, @escaping (ActionOutcome) -> Void) -> Void

    public let action: ActionConfiguration
    public private(set) var state: ActionExecutionState = .running(progressVisible: false)
    private let title: (ActionConfiguration) -> String
    private let now: () -> TimeInterval
    private let schedule: Schedule
    private let execute: Execute
    private let preparesAppScripts: Bool
    private let onChange: (ActionExecutionState) -> Void
    private var control: ActionExecutionControl?
    private var startedAt: TimeInterval?

    public init(
        action: ActionConfiguration,
        title: @escaping (ActionConfiguration) -> String = { $0.title },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        schedule: @escaping Schedule = { delay, operation in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: operation)
        },
        preparesAppScripts: Bool = false,
        execute: @escaping Execute,
        onChange: @escaping (ActionExecutionState) -> Void
    ) {
        self.action = action
        self.title = title
        self.now = now
        self.schedule = schedule
        self.execute = execute
        self.preparesAppScripts = preparesAppScripts
        self.onChange = onChange
    }

    public func start() {
        guard startedAt == nil else { return }
        let control = ActionExecutionControl()
        self.control = control
        if preparesAppScripts { control.beginPreparation() }
        startedAt = now()
        onChange(state)
        schedule(ScriptedActionBudgets.progressDelay) { [weak self] in
            guard let self, case .running = self.state else { return }
            self.state = .running(progressVisible: true)
            self.onChange(self.state)
        }
        schedule(ScriptedActionBudgets.actionDeadline) { [weak self] in self?.checkDeadline() }
        execute(action, control) { [weak self] outcome in self?.finish(outcome) }
    }

    private func checkDeadline() {
        guard case .running = state else { return }
        if preparesAppScripts, let control {
            let remaining = control.deadline - ProcessInfo.processInfo.systemUptime
            if remaining > 0 {
                schedule(min(remaining, 0.25)) { [weak self] in self?.checkDeadline() }
                return
            }
        }
        stop(.timedOut)
    }

    public func cancel() { stop(.cancelled) }

    private func stop(_ error: PluginRuntimeError) {
        guard case .running = state else { return }
        control?.stop(error)
        publish(ActionOutcome(actionID: action.id, pluginID: action.pluginID, title: title(action),
            terminal: .failed(ActionFailure(pluginID: action.pluginID, actionID: action.id,
                category: error.failureCategory, message: error.description))))
    }

    private func finish(_ outcome: ActionOutcome) {
        guard case .running = state else { return }
        if preparesAppScripts ? ProcessInfo.processInfo.systemUptime >= (control?.deadline ?? .infinity) : (startedAt.map { now() - $0 >= ScriptedActionBudgets.actionDeadline } ?? false) {
            stop(.timedOut)
        } else {
            publish(outcome)
        }
    }

    private func publish(_ outcome: ActionOutcome) {
        state = .finished(outcome)
        onChange(state)
    }
}

/// A cancellation signal shared with the isolated execution. Registration and
/// stop are synchronized so cancellation during helper startup cannot be lost.
public final class ActionExecutionControl {
    private let lock = NSLock()
    private var error: PluginRuntimeError?
    private var termination: (() -> Void)?
    private var runnerTermination: (() -> Void)?
    private var runnerRetired: PluginRuntimeError?
    private var startedAt = ProcessInfo.processInfo.systemUptime
    private var preparing = false

    public init() {}

    public var deadline: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return preparing ? .infinity : startedAt + ScriptedActionBudgets.actionDeadline
    }

    /// Starts the deadline again now, for work that waited its turn before
    /// beginning, such as a View Event queued behind the Plugin's Action.
    public func restartDeadline() {
        lock.lock()
        preparing = false
        startedAt = ProcessInfo.processInfo.systemUptime
        lock.unlock()
    }

    public func beginPreparation() {
        lock.lock()
        preparing = true
        lock.unlock()
    }

    public func checkCancellation() throws {
        lock.lock()
        let failure = error
        lock.unlock()
        if let failure { throw failure }
    }

    public func check() throws {
        try checkCancellation()
        if ProcessInfo.processInfo.systemUptime >= deadline { throw PluginRuntimeError.timedOut }
    }

    public func stop(_ reason: PluginRuntimeError) {
        lock.lock()
        guard error == nil else { lock.unlock(); return }
        error = reason
        let terminate = termination
        let terminateRunner = runnerTermination
        lock.unlock()
        terminateRunner?()
        terminate?()
    }

    func registerTermination(_ operation: @escaping () -> Void) {
        lock.lock()
        termination = operation
        let stopped = error != nil
        lock.unlock()
        if stopped { operation() }
    }

    public func startRunner(start: () throws -> Void, terminate: @escaping () -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        if let error = error ?? runnerRetired { throw error }
        try start()
        runnerTermination = terminate
    }

    func retireRunner(_ reason: PluginRuntimeError) {
        lock.lock()
        runnerRetired = reason
        if error == nil, runnerTermination != nil { error = ProcessInfo.processInfo.systemUptime >= startedAt + ScriptedActionBudgets.actionDeadline ? .timedOut : reason }
        let terminate = runnerTermination
        lock.unlock()
        terminate?()
    }

    public func clearRunnerTermination() {
        lock.lock()
        runnerTermination = nil
        lock.unlock()
    }

    func clearTermination() {
        lock.lock()
        termination = nil
        lock.unlock()
    }
}

public extension ActionConfiguration {
    /// An explicit invocation (including Retry) never reuses an execution ID.
    func newInvocation() throws -> ActionConfiguration {
        try ActionConfiguration(id: ActionID(UUID().uuidString), pluginID: pluginID,
                                command: declaredCommand, input: input)
    }
}
