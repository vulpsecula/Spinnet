import Foundation

public struct HostOperationResult: Equatable {
    public let outcome: HostOperationOutcome
    public let message: String?

    public init(_ outcome: HostOperationOutcome, message: String? = nil) {
        self.outcome = outcome
        self.message = message
    }

    public static func refusal(_ error: Error) -> HostOperationResult {
        guard let error = error as? PluginHostServiceError else {
            return HostOperationResult(.refused(.commandUnavailable), message: error.localizedDescription)
        }
        let reason = HostOperationReason(error)
        return HostOperationResult(.refused(reason == .hostServiceFailed ? .commandUnavailable : reason),
                                   message: error.description)
    }

    func failure(for action: ActionConfiguration) -> ActionFailure? {
        let category: ActionFailureCategory
        switch outcome {
        case .succeeded: return nil
        case .declined where message == nil, .cancelled where message == nil: return nil
        case .declined, .expired, .cancelled: category = .cancelled
        case .refused(let reason), .failed(let reason):
            switch reason {
            case .capabilityDenied: category = .capabilityDenied
            case .systemPermissionDenied: category = .systemPermissionDenied
            case .automationPermissionDenied: category = .automationPermissionDenied
            case .externalAppMissing: category = .externalAppMissing
            case .externalAppOperationUnsupported: category = .externalAppOperationUnsupported
            case .commandUnavailable: category = .commandUnavailable
            case .targetChanged: category = .insertionTargetChanged
            case .toolMissing, .toolFailed, .toolTimedOut, .outputTooLarge, .toolBusy, .packageNotFound, .sourceNotAllowed, .alreadyInstalled, .notOutdated, .taskNotFound, .taskFinished, .planChanged, .hostServiceFailed, .targetNotShown, .noTarget, .secureInput, .targetUnresponsive, .targetProtected:
                category = .hostServiceFailed
            }
        }
        return ActionFailure(pluginID: action.pluginID, actionID: action.id, category: category,
                             message: message ?? "\(outcome.name) (\(outcome.reason?.rawValue ?? "no reason"))")
    }
}

public protocol HostOperationPerformer: AnyObject {
    func authorize(_ operation: RequestedHostOperation, for action: ActionConfiguration) throws
    func accept(_ operation: RequestedHostOperation, for action: ActionConfiguration) -> AcceptedHostOperationTarget
    func perform(_ operation: RequestedHostOperation, for action: ActionConfiguration,
                 target: InsertionTargetCapture, accepted: AcceptedHostOperationTarget,
                 completion: @escaping (HostOperationResult) -> Void)
    func perform(_ operation: RequestedHostOperation, for action: ActionConfiguration,
                 target: InsertionTargetCapture, accepted: AcceptedHostOperationTarget,
                 progress: @escaping (String) -> Void, completion: @escaping (HostOperationResult) -> Void)
    func abandon(_ pluginID: PluginID, because reason: PluginViewSessionEnd)
}

public extension HostOperationPerformer {
    func perform(_ operation: RequestedHostOperation, for action: ActionConfiguration,
                 target: InsertionTargetCapture, accepted: AcceptedHostOperationTarget,
                 progress: @escaping (String) -> Void, completion: @escaping (HostOperationResult) -> Void) {
        perform(operation, for: action, target: target, accepted: accepted, completion: completion)
    }
    func accept(_ operation: RequestedHostOperation, for action: ActionConfiguration) -> AcceptedHostOperationTarget {
        .none
    }

    func abandon(_ pluginID: PluginID, because reason: PluginViewSessionEnd) {}
}

public enum AcceptedHostOperationTarget: Hashable {
    case none
    case appInFront(RunningAppIdentity?)
    /// #84: ownership/authority captured when the effect request commits,
    /// before waiting or off-main dispatch. No incarnation is refreshed.
    case keepAwakeOwner(KeepAwakeAdmission?)
    case reviewedTaskOwner(PluginOwnerAdmission?, Int)
}

final class HostOperationRequests {
    private struct Request {
        /// The Host's own request ID, never shown to the Plugin: a completion
        /// for any other is stale and ignored.
        let serial: Int
        let operation: RequestedHostOperation
        let action: ActionConfiguration
        weak var owner: PluginViewSession?
        let target: InsertionTargetCapture
        let accepted: AcceptedHostOperationTarget
        let deliversAfterClose: Bool
        var ownerEnded: (state: JSONValue, reason: PluginViewSessionEnd)?
    }

    private enum Phase {
        case executing
        case awaitingAnswer
    }

    private let performer: HostOperationPerformer
    private let schedule: PluginViewSession.Schedule
    private let report: (ActionConfiguration, String) -> Void
    private var serials = 0
    private var active: [PluginID: (request: Request, phase: Phase)] = [:]
    private var waiting: [PluginID: [Request]] = [:]
    private var slotWaiters: [PluginID: [() -> Void]] = [:]
    var onSlotFree: (PluginID) -> Void = { _ in }
    var deliverAfterClose: (ActionConfiguration, PluginViewEvent, JSONValue, @escaping () -> Void) -> Void = { _, _, _, done in
        done()
    }

    init(performer: HostOperationPerformer, schedule: @escaping PluginViewSession.Schedule,
         report: @escaping (ActionConfiguration, String) -> Void) {
        self.performer = performer
        self.schedule = schedule
        self.report = report
    }

    func isBusy(_ pluginID: PluginID) -> Bool {
        active[pluginID] != nil || !(waiting[pluginID] ?? []).isEmpty
    }

    func whenFree(_ pluginID: PluginID, _ work: @escaping () -> Void) {
        guard isBusy(pluginID) else { return work() }
        slotWaiters[pluginID, default: []].append(work)
    }

    func authorize(_ operation: RequestedHostOperation, for action: ActionConfiguration) throws {
        try performer.authorize(operation, for: action)
    }

    func commit(_ operation: RequestedHostOperation, for action: ActionConfiguration, owner: PluginViewSession?,
                target: InsertionTargetCapture, deliversAfterClose: Bool = false) {
        serials += 1
        let request = Request(serial: serials, operation: operation, action: action, owner: owner, target: target,
                              accepted: performer.accept(operation, for: action),
                              deliversAfterClose: deliversAfterClose)
        waiting[action.pluginID, default: []].append(request)
        startNext(action.pluginID)
    }

    func ownerEnded(_ session: PluginViewSession, because reason: PluginViewSessionEnd) {
        let pluginID = session.pluginID
        let (cancelled, kept) = (waiting[pluginID] ?? []).partitioned { $0.owner === session }
        waiting[pluginID] = kept
        for request in cancelled { cancel(request, because: reason) }
        if var current = active[pluginID], current.request.owner === session {
            if current.phase == .awaitingAnswer {
                return release(pluginID, serial: current.request.serial)
            }
            current.request.ownerEnded = (session.state, reason)
            active[pluginID] = current
            performer.abandon(pluginID, because: reason)
        }
        freeIfIdle(pluginID)
    }

    func cancelWaiting(of pluginID: PluginID, because reason: PluginViewSessionEnd) {
        let cancelled = waiting.removeValue(forKey: pluginID) ?? []
        for request in cancelled { cancel(request, because: reason) }
        if active[pluginID]?.phase == .executing { performer.abandon(pluginID, because: reason) }
        freeIfIdle(pluginID)
    }

    func resultAnswered(_ pluginID: PluginID, serial: Int) {
        guard let current = active[pluginID], current.request.serial == serial, current.phase == .awaitingAnswer else { return }
        release(pluginID, serial: serial)
    }

    private func startNext(_ pluginID: PluginID) {
        guard active[pluginID] == nil, var queue = waiting[pluginID], !queue.isEmpty else { return }
        let request = queue.removeFirst()
        waiting[pluginID] = queue
        active[pluginID] = (request, .executing)
        let serial = request.serial
        schedule(ScriptedActionBudgets.progressDelay) { [weak self] in
            guard let self, let current = self.active[pluginID], current.request.serial == serial,
                  current.phase == .executing else { return }
            current.request.owner?.setPerformingOperation(true)
        }
        performer.perform(request.operation, for: request.action, target: request.target,
                          accepted: request.accepted, progress: { [weak self] message in
            guard let self, let current = self.active[pluginID], current.request.serial == serial,
                  current.phase == .executing else { return }
            current.request.owner?.setOperationProgress(message)
        }) { [weak self] result in
            self?.finish(pluginID, serial: serial, with: result)
        }
    }

    private func finish(_ pluginID: PluginID, serial: Int, with result: HostOperationResult) {
        // Each request reaches one outcome, reported at most once.
        guard let current = active[pluginID], current.request.serial == serial, current.phase == .executing else { return }
        let request = current.request
        let owner = request.owner.flatMap { $0.isEnded ? nil : $0 }
        owner?.setPerformingOperation(false)
        if let owner {
            owner.show(result, of: request.operation, for: request.action)
        } else if let failure = result.failure(for: request.action) {
            report(request.action, failure.message)
        }
        // Delivered only while the session exists and the requesting Action
        // still handles it, so Commands do not combine authority through
        // shared state.
        if request.operation.notify, let owner, !owner.isEnded, owner.action.isSameConfiguration(as: request.action) {
            active[pluginID] = (request, .awaitingAnswer)
            owner.deliver(.operationFinished(id: request.operation.id, perform: request.operation.perform,
                                             outcome: result.outcome, item: request.operation.item,
                                             items: request.operation.items),
                          answering: serial, requestedBy: request.action)
            return
        }
        if request.operation.notify, request.deliversAfterClose, result.outcome != .cancelled,
           let ended = active[pluginID]?.request.ownerEnded, ended.reason == .viewClosed || ended.reason == .closedByPlugin {
            active[pluginID]?.phase = .awaitingAnswer
            deliverAfterClose(request.action,
                              .operationFinished(id: request.operation.id, perform: request.operation.perform,
                                                 outcome: result.outcome, viewClosed: true, item: request.operation.item,
                                                 items: request.operation.items),
                              ended.state) { [weak self] in
                self?.resultAnswered(pluginID, serial: serial)
            }
            return
        }
        release(pluginID, serial: serial)
    }

    private func cancel(_ request: Request, because reason: PluginViewSessionEnd) {
        guard reason != .viewClosed else { return }
        let message = request.operation.perform == "selection.replace"
            ? "Nothing was inserted: \(reason.explanation)"
            : "\(request.operation.perform) was cancelled: \(reason.explanation)"
        report(request.action, message)
    }

    private func release(_ pluginID: PluginID, serial: Int) {
        guard active[pluginID]?.request.serial == serial else { return }
        active[pluginID] = nil
        startNext(pluginID)
        freeIfIdle(pluginID)
    }

    private func freeIfIdle(_ pluginID: PluginID) {
        guard !isBusy(pluginID) else { return }
        let waiters = slotWaiters.removeValue(forKey: pluginID) ?? []
        onSlotFree(pluginID)
        waiters.forEach { $0() }
    }
}

extension Array {
    func partitioned(by belongs: (Element) -> Bool) -> ([Element], [Element]) {
        var matching: [Element] = []
        var rest: [Element] = []
        for element in self {
            if belongs(element) { matching.append(element) } else { rest.append(element) }
        }
        return (matching, rest)
    }
}
