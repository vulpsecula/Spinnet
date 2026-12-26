import Foundation

public struct PluginViewPresentation: Equatable {
    public let view: JSONValue
    public let page: PluginPage?
    public let isBusy: Bool
    public let error: ActionFailure?
    public let isPerformingOperation: Bool
    public let operationProgress: String?

    public init(view: JSONValue, isBusy: Bool, error: ActionFailure?, isPerformingOperation: Bool = false,
                page: PluginPage? = nil, operationProgress: String? = nil) {
        self.view = view
        self.page = page
        self.isBusy = isBusy
        self.error = error
        self.isPerformingOperation = isPerformingOperation
        self.operationProgress = operationProgress
    }
}

public enum PluginViewSessionEnd: Equatable {
    case viewClosed
    case closedByPlugin
    case pluginChanged
    case capabilityRevoked
    case failed(ActionFailure)

    var explanation: String {
        switch self {
        case .viewClosed: return "the view was closed"
        case .closedByPlugin: return "the Plugin closed its view"
        case .pluginChanged: return "the Plugin was updated, disabled or removed"
        case .capabilityRevoked: return "a Capability it uses was revoked"
        case .failed(let failure): return failure.message
        }
    }
}

public protocol PluginViewRenderer: AnyObject {
    func present(_ presentation: PluginViewPresentation, of session: PluginViewSession)
    func showToast(_ toast: String, in session: PluginViewSession)
    func close(_ session: PluginViewSession, because reason: PluginViewSessionEnd)
    func bringForward(_ session: PluginViewSession)
    func isPinned(_ session: PluginViewSession) -> Bool
}

public extension PluginViewRenderer {
    func bringForward(_ session: PluginViewSession) {}
    func isPinned(_ session: PluginViewSession) -> Bool { false }
}

/// Confined to one serial executor: `runEvent` and `schedule` call back on it.
/// Only the answer for the generation in flight is read, so a late one has no
/// effect.
public final class PluginViewSession {
    public typealias Schedule = (TimeInterval, @escaping () -> Void) -> Void
    public typealias RunEvent = (ActionConfiguration, ViewEventDelivery, ActionExecutionControl,
                                 _ started: @escaping () -> Void,
                                 _ finish: @escaping (ActionOutcome) -> Void) -> Void
    public typealias ReadView = (ActionConfiguration, JSONValue) throws -> Void
    public typealias Permitting = (ActionConfiguration) -> (PluginInterfaceMember) -> Bool

    public private(set) var action: ActionConfiguration
    public var pluginID: PluginID { action.pluginID }
    public private(set) var view: JSONValue
    public private(set) var page: PluginPage?
    public private(set) var state: JSONValue
    public private(set) var error: ActionFailure?
    public private(set) var errorEvent: PluginViewEvent?
    private var errorIsOperations = false
    public private(set) var generation = 0
    public private(set) var presentationCount = 1
    public private(set) var viewRevision = 1
    public private(set) var answeredEvent: PluginViewEvent?
    public private(set) var isEnded = false
    public var isBusy: Bool { inFlight != nil }
    public private(set) var isPerformingOperation = false
    public private(set) var operationProgress: String?
    public let permits: (PluginInterfaceMember) -> Bool

    private weak var renderer: PluginViewRenderer?
    private let runEvent: RunEvent
    private let readView: ReadView
    private let schedule: Schedule
    private let showFeedback: (String) -> Void
    private let onEnd: (PluginViewSession) -> Void
    private let sectionDelivery: (String, JSONValue, HostFetchedSections.Delivery) -> Void
    private struct Entry {
        let event: PluginViewEvent
        let insertionTarget: InsertionTargetCapture
        let result: (serial: Int, requestedBy: ActionConfiguration)?
        let origin: PageIdentity.Stamp?
        let call: ActionConfiguration?
        let sourceIsCurrent: (() -> Bool)?

        init(_ event: PluginViewEvent, insertionTarget: InsertionTargetCapture = .notShown,
             result: (serial: Int, requestedBy: ActionConfiguration)? = nil, origin: PageIdentity.Stamp? = nil,
             call: ActionConfiguration? = nil, sourceIsCurrent: (() -> Bool)? = nil) {
            self.event = event
            self.insertionTarget = insertionTarget
            self.result = result
            self.origin = origin
            self.call = call
            self.sourceIsCurrent = sourceIsCurrent
        }

        var isViewPayloadEvent: Bool {
            switch event {
            case .fieldChanged, .submitted, .actionChosen, .sectionDelivered: return true
            default: return false
            }
        }
    }

    private var inFlight: (generation: Int, control: ActionExecutionControl, entry: Entry)?
    private var queue: [Entry] = []
    private var debouncing: Entry?
    private var identity = PageIdentity()
    private var debounceToken = 0
    private weak var operations: HostOperationRequests?
    private let reportCall: (ActionConfiguration, String) -> Void
    private let commandChanged: () -> Void

    init(action: ActionConfiguration, view: JSONValue, page: PluginPage? = nil, state: JSONValue,
         renderer: PluginViewRenderer,
         runEvent: @escaping RunEvent, readView: @escaping ReadView, schedule: @escaping Schedule,
         showFeedback: @escaping (String) -> Void,
         sectionDelivery: @escaping (String, JSONValue, HostFetchedSections.Delivery) -> Void = { _, _, _ in },
         permits: @escaping (PluginInterfaceMember) -> Bool = { _ in false },
         operations: HostOperationRequests? = nil,
         reportCall: @escaping (ActionConfiguration, String) -> Void = { _, _ in },
         commandChanged: @escaping () -> Void = {},
         onEnd: @escaping (PluginViewSession) -> Void) {
        self.action = action
        self.view = view
        self.page = page
        self.state = state
        self.renderer = renderer
        self.runEvent = runEvent
        self.readView = readView
        self.schedule = schedule
        self.showFeedback = showFeedback
        self.sectionDelivery = sectionDelivery
        self.permits = permits
        self.operations = operations
        self.reportCall = reportCall
        self.commandChanged = commandChanged
        self.onEnd = onEnd
        identity.show(page)
    }

    public var showsInsertionTargets: Bool { permits(HostOperationsContract.executionTimeInsertionTarget) }

    public func send(_ event: PluginViewEvent, insertionTarget: InsertionTargetCapture = .notShown) {
        guard !isEnded else { return }
        var origin: PageIdentity.Stamp?
        if let made = event.pageOrigin {
            var component = made.component
            if case .pageActionChosen(_, let action, _, _) = event {
                guard let holder = page?.actionsComponent(holding: action) else { return }
                component = holder
            }
            guard let stamp = identity.stamp(page: made.page, component: component) else { return }
            origin = stamp
        }
        let entry = Entry(event, insertionTarget: event.isGesture ? insertionTarget : .notShown, origin: origin)
        if event.coalesces {
            debouncing = entry
            debounceToken += 1
            let token = debounceToken
            schedule(ScriptedActionBudgets.fieldChangeDebounce) { [weak self] in
                guard let self, !self.isEnded, self.debounceToken == token else { return }
                self.flushDebounced()
                self.dispatchNext()
            }
            return
        }
        // A pending change happened first, so it goes first.
        flushDebounced()
        enqueue(entry)
        dispatchNext()
    }

    public func isPending(where matches: (PluginViewEvent) -> Bool) -> Bool {
        debouncing.map { matches($0.event) } == true || queue.contains { matches($0.event) }
            || inFlight.map { matches($0.entry.event) } == true
    }

    public func isDispatched(where matches: (PluginViewEvent) -> Bool) -> Bool {
        inFlight.map { matches($0.entry.event) } == true
    }

    public var hasPendingFieldChange: Bool { isPending(where: \.coalesces) }

    public func flushFieldChanges() {
        guard !isEnded, debouncing != nil else { return }
        flushDebounced()
        dispatchNext()
    }

    public func perform(_ operation: RequestedHostOperation, insertionTarget: InsertionTargetCapture) {
        guard !isEnded else { return }
        do {
            guard let operations else {
                throw PluginHostServiceError.unavailable("This Host performs no Host Services for page actions")
            }
            try operations.authorize(operation, for: action)
        } catch {
            let refusal = error as? PluginHostServiceError ?? .failed(error.localizedDescription)
            self.error = ActionFailure(pluginID: action.pluginID, actionID: action.id,
                                       category: refusal.actionFailureCategory, message: refusal.description)
            errorEvent = nil
            present()
            return
        }
        operations?.commit(operation, for: action, owner: self, target: insertionTarget,
                           deliversAfterClose: permits(HostOperationsContract.outcomeAfterClose))
    }

    public func close() { end(.viewClosed) }

    /// Source provenance is tested on dispatch, even when queued behind a script.
    public func deliverSource(_ event: PluginViewEvent, stillCurrent: @escaping () -> Bool) {
        guard !isEnded else { return }
        enqueue(Entry(event, sourceIsCurrent: stillCurrent))
        dispatchNext()
    }

    func call(_ action: ActionConfiguration) {
        guard !isEnded else { return }
        // A pending change happened first, so it goes first.
        flushDebounced()
        enqueue(Entry(.called, call: action))
        renderer?.bringForward(self)
        dispatchNext()
    }

    func present() {
        guard !isEnded else { return }
        renderer?.present(PluginViewPresentation(view: view, isBusy: isBusy, error: error,
                                                 isPerformingOperation: isPerformingOperation, page: page,
                                                 operationProgress: operationProgress), of: self)
    }

    func showToast(_ toast: String?) {
        guard !isEnded, let toast else { return }
        renderer?.showToast(toast, in: self)
    }

    func replace(action: ActionConfiguration, view: JSONValue, page: PluginPage? = nil, state: JSONValue) {
        guard !isEnded else { return }
        let results = abandonEvents()
        self.action = action
        self.view = view
        self.page = page
        identity.show(page)
        self.state = state
        error = nil
        errorEvent = nil
        presentationCount += 1
        viewRevision += 1
        answeredEvent = nil
        present()
        // A committed operation is not the old view's: its result, not yet
        // dispatched, still reaches the Action that requested it, if that
        // Action handles the view that replaces it.
        for entry in results { queueResult(entry) }
    }

    func end(_ reason: PluginViewSessionEnd) {
        guard !isEnded else { return }
        isEnded = true
        let calls = ([inFlight?.entry].compactMap { $0 } + queue).compactMap(\.call)
        abandonEvents()
        for call in calls { reportCall(call, "Cancelled: \(reason.explanation)") }
        renderer?.close(self, because: reason)
        operations?.ownerEnded(self, because: reason)
        onEnd(self)
    }

    @discardableResult
    private func abandonEvents() -> [Entry] {
        generation += 1
        inFlight?.control.stop(.cancelled)
        // A delivery dropped with the old view is delivered again to the
        // one that replaces it; after the session ends nothing is. A result
        // already being answered is not delivered again: no outcome is
        // replayed.
        if let result = inFlight?.entry.result {
            operations?.resultAnswered(pluginID, serial: result.serial)
        }
        let dropped = ([inFlight?.entry].compactMap { $0 } + queue)
        let waitingResults = queue.filter { $0.result != nil }
        inFlight = nil
        queue.removeAll()
        if !isEnded {
            for case .sectionDelivered(let section, let response) in dropped.map(\.event) {
                sectionDelivery(section, response, .abandoned)
            }
        }
        debouncing = nil
        debounceToken += 1
        return waitingResults
    }

    private func flushDebounced() {
        guard let pending = debouncing else { return }
        debouncing = nil
        debounceToken += 1
        enqueue(pending)
    }

    private func enqueue(_ entry: Entry) {
        if entry.event.coalesces, let last = queue.last, last.event.coalesces {
            queue[queue.count - 1] = entry
        } else if let index = queue.firstIndex(where: { entry.event.replaces($0.event) }) {
            // A range the user scrolled away from before it was asked for
            // gives way to the one they look at now. A selection the user
            // moved on from gives way to where it is now, after what the
            // user did in between.
            if case .selectionChanged = entry.event {
                queue.remove(at: index)
                queue.append(entry)
            } else {
                queue[index] = entry
            }
        } else {
            queue.append(entry)
        }
    }

    /// Dispatches the next event that may run: the first waiting one, but
    /// while the Plugin has an operation outstanding the first that is no
    /// gesture, so typing never waits for an insertion and the requesting
    /// Action answers its result before the next gesture runs.
    func dispatchNext() {
        guard !isEnded, inFlight == nil else { return }
        let busy = operations?.isBusy(pluginID) ?? false
        guard let index = queue.firstIndex(where: { !busy || !$0.event.isGesture }) else { return }
        let entry = queue.remove(at: index)
        if entry.sourceIsCurrent?() == false { return dispatchNext() }
        if let origin = entry.origin, !identity.isCurrent(origin) {
            return dispatchNext()
        }
        if let result = entry.result, !action.isSameConfiguration(as: result.requestedBy) {
            // Another Command handles the view now; the outcome was shown by
            // the Host and is not this Command's to read.
            operations?.resultAnswered(pluginID, serial: result.serial)
            return dispatchNext()
        }
        generation += 1
        let dispatched = generation
        let control = ActionExecutionControl()
        inFlight = (dispatched, control, entry)
        present()
        // Each event is a new invocation, so it never reuses an Action ID. A
        // call runs the Action called; every other event the handler.
        let runner = entry.call ?? action
        let invocation = (try? runner.newInvocation()) ?? runner
        runEvent(invocation, ViewEventDelivery(event: entry.event, state: state, insertionTarget: entry.insertionTarget),
                 control, { [weak self] in
            self?.started(dispatched)
        }, { [weak self] outcome in
            self?.receive(outcome, for: dispatched)
        })
    }

    /// The event's budget starts when its script does, not while it waits
    /// behind another run of the Plugin.
    private func started(_ dispatched: Int) {
        guard !isEnded, let current = inFlight, current.generation == dispatched else { return }
        schedule(ScriptedActionBudgets.viewEventDeadline) { [weak self] in self?.expire(dispatched) }
    }

    private func expire(_ dispatched: Int) {
        guard let current = inFlight, current.generation == dispatched else { return }
        current.control.stop(.timedOut)
        inFlight = nil
        let error = PluginRuntimeError.timedOut
        let action = current.entry.call ?? self.action
        self.error = ActionFailure(pluginID: action.pluginID, actionID: action.id,
                                   category: error.failureCategory, message: error.description)
        errorEvent = current.entry.event
        present()
        finished(current.entry, .failed(error.description))
        dispatchNext()
    }

    private func receive(_ outcome: ActionOutcome, for dispatched: Int) {
        guard !isEnded, let current = inFlight, current.generation == dispatched else { return }
        inFlight = nil
        let event = current.entry.event
        let action = current.entry.call ?? self.action
        switch outcome.terminal {
        case .succeeded(let value):
            let answer: PluginScriptAnswer
            do {
                answer = try PluginScriptAnswer(parsing: value, answering: event, permits: permits)
                if let view = answer.view { try readView(action, view) }
            } catch {
                let violation = error as? PluginRuntimeError ?? .protocolViolation("The script's answer is invalid")
                finished(current.entry, nil)
                end(.failed(ActionFailure(pluginID: outcome.pluginID, actionID: outcome.actionID,
                                          category: violation.failureCategory, message: violation.description)))
                return
            }
            if let operation = answer.operation {
                do {
                    guard let operations else {
                        throw PluginHostServiceError.unavailable("This Host performs no Requested Host Operations")
                    }
                    if !HomebrewCatalogRefresh.isRefresh(operation) { try operations.authorize(operation, for: action) }
                } catch {
                    let refusal = error as? PluginHostServiceError ?? .failed(error.localizedDescription)
                    self.error = ActionFailure(pluginID: action.pluginID, actionID: action.id,
                                               category: refusal.actionFailureCategory, message: refusal.description)
                    errorEvent = event
                    present()
                    finished(current.entry, .failed(refusal.description))
                    dispatchNext()
                    return
                }
            }
            if answer.close {
                finished(current.entry, .answered)
                end(.closedByPlugin)
                if let toast = answer.toast { showFeedback(toast) }
                return
            }
            if let description = answer.description {
                // Only a view or page commits a call's Action as handler.
                if current.entry.call != nil { handOver(to: action) }
                self.view = description
                page = answer.page
                identity.show(answer.page)
                state = answer.state
                viewRevision += 1
                answeredEvent = event
            }
            if case .operationFinished = event, errorIsOperations {
            } else {
                error = nil
                errorEvent = nil
                errorIsOperations = false
            }
            present()
            showToast(answer.toast)
            // The request commits in the same turn as the view and state, so
            // nothing can see one without the other.
            if let operation = answer.operation {
                operations?.commit(operation, for: action, owner: self, target: current.entry.insertionTarget,
                                   deliversAfterClose: permits(HostOperationsContract.outcomeAfterClose))
            }
            finished(current.entry, .answered)
        case .failed(let failure):
            guard failure.category != .runtimeProtocolFailed else {
                finished(current.entry, nil)
                end(.failed(failure))
                return
            }
            // A refusal, a crash, a timeout or a script error keeps the view
            // and the last good state; the next event may succeed.
            error = failure
            errorEvent = event
            errorIsOperations = false
            present()
            finished(current.entry, .failed(failure.message))
        }
        dispatchNext()
    }

    /// Another Command's view may not rely on what the first one was allowed to
    /// fetch, so its sections end. Form and detail events have no page
    /// provenance and are dropped; page events, calls and results stay.
    private func handOver(to caller: ActionConfiguration) {
        if caller.commandID != action.commandID { commandChanged() }
        action = caller
        let (dropped, kept) = queue.partitioned { $0.isViewPayloadEvent }
        queue = kept
        if let pending = debouncing, pending.isViewPayloadEvent {
            debouncing = nil
            debounceToken += 1
        }
        for case .sectionDelivered(let section, let response) in dropped.map(\.event) {
            sectionDelivery(section, response, .abandoned)
        }
    }

    private func finished(_ entry: Entry, _ outcome: HostFetchedSections.Delivery?) {
        if let result = entry.result { operations?.resultAnswered(pluginID, serial: result.serial) }
        guard let outcome, !isEnded, case .sectionDelivered(let section, let response) = entry.event else { return }
        sectionDelivery(section, response, outcome)
    }

    func setPerformingOperation(_ performing: Bool) {
        guard !isEnded, isPerformingOperation != performing else { return }
        isPerformingOperation = performing
        if !performing { operationProgress = nil }
        present()
    }

    func setOperationProgress(_ message: String) {
        guard !isEnded, operationProgress != message else { return }
        operationProgress = message
        isPerformingOperation = true
        present()
    }

    func show(_ result: HostOperationResult, of operation: RequestedHostOperation, for requester: ActionConfiguration) {
        guard !isEnded else { return }
        if let failure = result.failure(for: requester) {
            error = failure
            errorEvent = nil
            errorIsOperations = true
            present()
        } else if operation.closesView, renderer?.isPinned(self) != true {
            end(.closedByPlugin)
        }
    }

    func deliver(_ event: PluginViewEvent, answering serial: Int, requestedBy requester: ActionConfiguration) {
        guard !isEnded else {
            operations?.resultAnswered(pluginID, serial: serial)
            return
        }
        enqueue(Entry(event, result: (serial, requester)))
        dispatchNext()
    }

    private func queueResult(_ entry: Entry) {
        guard let result = entry.result else { return }
        if action.isSameConfiguration(as: result.requestedBy) {
            enqueue(entry)
            dispatchNext()
        } else {
            operations?.resultAnswered(pluginID, serial: result.serial)
        }
    }
}

public final class PluginViewSessions {
    private let renderer: PluginViewRenderer
    private let runEvent: PluginViewSession.RunEvent
    private let readView: PluginViewSession.ReadView
    private let schedule: PluginViewSession.Schedule
    private let showFeedback: (String) -> Void
    private let fetchedSections: HostFetchedSections?
    private let sources: HostRunSources?
    private let permitting: PluginViewSession.Permitting
    private let operations: HostOperationRequests?
    private let report: (ActionConfiguration, String) -> Void
    private var sessions: [PluginID: PluginViewSession] = [:]
    private var registry: PluginRegistry?
    private var grantStore: PluginCapabilityGrantStore?
    private var registryObserver: UUID?
    private var grantObserver: UUID?

    public init(renderer: PluginViewRenderer, runEvent: @escaping PluginViewSession.RunEvent,
                schedule: @escaping PluginViewSession.Schedule, showFeedback: @escaping (String) -> Void,
                readView: @escaping PluginViewSession.ReadView = { _, _ in },
                fetchedSections: HostFetchedSections? = nil,
                sources: HostRunSources? = nil,
                permitting: @escaping PluginViewSession.Permitting = { _ in { _ in false } },
                operations performer: HostOperationPerformer? = nil,
                reportOperation: ((ActionConfiguration, String) -> Void)? = nil) {
        self.renderer = renderer
        self.runEvent = runEvent
        self.readView = readView
        self.schedule = schedule
        self.showFeedback = showFeedback
        self.fetchedSections = fetchedSections
        self.sources = sources
        self.permitting = permitting
        let report = reportOperation ?? { _, message in showFeedback(message) }
        self.report = report
        operations = performer.map {
            HostOperationRequests(performer: $0, schedule: schedule, report: report)
        }
        fetchedSections?.sessions = self
        sources?.onDelivery = { [weak self] action, event, current in
            self?.sessions[action.pluginID]?.deliverSource(event, stillCurrent: current)
        }
        operations?.onSlotFree = { [weak self] pluginID in self?.sessions[pluginID]?.dispatchNext() }
        operations?.deliverAfterClose = { [weak self] action, event, state, done in
            guard let self else { return done() }
            self.runAfterClose(action, event, state: state, done: done)
        }
    }

    private func runAfterClose(_ action: ActionConfiguration, _ event: PluginViewEvent, state: JSONValue,
                               done: @escaping () -> Void) {
        final class Progress {
            var started = false
            var ended = false
        }
        let progress = Progress()
        let control = ActionExecutionControl()
        let end = {
            guard !progress.ended else { return }
            progress.ended = true
            done()
        }
        schedule(HostOperationsContract.afterCloseStartDeadline) {
            guard !progress.started, !progress.ended else { return }
            control.stop(.cancelled)
            end()
        }
        let invocation = (try? action.newInvocation()) ?? action
        let permits = permitting(action)
        let report = self.report
        let showFeedback = self.showFeedback
        runEvent(invocation, ViewEventDelivery(event: event, state: state), control, { [schedule] in
            guard !progress.ended else { return }
            progress.started = true
            schedule(ScriptedActionBudgets.viewEventDeadline) {
                guard !progress.ended else { return }
                control.stop(.timedOut)
                report(action, PluginRuntimeError.timedOut.description)
                end()
            }
        }, { outcome in
            guard !progress.ended else { return }
            defer { end() }
            switch outcome.terminal {
            case .succeeded(let value):
                do {
                    let answer = try PluginScriptAnswer(parsing: value, answering: event, permits: permits)
                    guard answer.description == nil, !answer.close else {
                        throw PluginRuntimeError.protocolViolation(
                            "The script's answer to operation_finished after its view closed shows a view or closes one; "
                                + "there is no view")
                    }
                    if let toast = answer.toast { showFeedback(toast) }
                } catch {
                    let violation = error as? PluginRuntimeError ?? .protocolViolation("The script's answer is invalid")
                    report(action, violation.description)
                }
            case .failed(let failure):
                report(action, failure.message)
            }
        })
    }

    deinit {
        if let registryObserver { registry?.removeInvalidationObserver(registryObserver) }
        if let grantObserver { grantStore?.removeRevocationObserver(grantObserver) }
    }

    public func session(for pluginID: PluginID) -> PluginViewSession? { sessions[pluginID] }

    /// Ends a Plugin's session when the Plugin is updated, disabled or
    /// removed, or loses access it had. The observers fire on whichever
    /// thread made the change, so `executor` brings the ending onto the
    /// sessions' own.
    public func observe(registry: PluginRegistry, grantStore: PluginCapabilityGrantStore,
                        on executor: @escaping (@escaping () -> Void) -> Void) {
        self.registry = registry
        self.grantStore = grantStore
        registryObserver = registry.observeInvalidation { [weak self] pluginID in
            executor { self?.end(pluginID: pluginID, because: .pluginChanged) }
        }
        grantObserver = grantStore.observeRevocation { [weak self] pluginID in
            executor { self?.end(pluginID: pluginID, because: .capabilityRevoked) }
        }
    }

    public func whenOperationSlotFree(for pluginID: PluginID, _ work: @escaping () -> Void) {
        guard let operations else { return work() }
        operations.whenFree(pluginID, work)
    }

    public func call(_ action: ActionConfiguration) -> Bool {
        guard action.execution == .javascript, let session = sessions[action.pluginID], !session.isEnded,
              permitting(action)(CollectionsContract.repeatedCallsIntoSession) else { return false }
        session.call(action)
        return true
    }

    @discardableResult
    public func actionAnswered(_ action: ActionConfiguration, with value: JSONValue) throws -> Bool {
        let permits = permitting(action)
        let answer = try PluginScriptAnswer(parsing: value, permits: permits)
        if let operation = answer.operation {
            guard operation.perform != ReviewedToolTasksAddition.id || (HomebrewCatalogRefresh.isRefresh(operation) && permits(HomebrewCatalogRefresh.member)) else { throw PluginRuntimeError.protocolViolation("A reviewed Task starts only from a choice made in a Plugin Page") }
            guard let operations else {
                throw PluginHostServiceError.unavailable("This Host performs no Requested Host Operations")
            }
            if let view = answer.view { try readView(action, view) }
            if !HomebrewCatalogRefresh.isRefresh(operation) { try operations.authorize(operation, for: action) }
        }
        let existing = sessions[action.pluginID]
        if let view = answer.description {
            if answer.page == nil { try readView(action, view) }
            if let existing {
                // Another Command's view may not rely on what the first one
                // was allowed to fetch.
                if existing.action.commandID != action.commandID {
                    fetchedSections?.end(pluginID: action.pluginID)
                }
                existing.replace(action: action, view: view, page: answer.page, state: answer.state)
                existing.showToast(answer.toast)
                commit(answer.operation, for: action, owner: existing)
                return true
            }
            let pluginID = action.pluginID
            let session = PluginViewSession(action: action, view: view, page: answer.page, state: answer.state,
                                            renderer: renderer,
                                            runEvent: runEvent, readView: readView, schedule: schedule,
                                            showFeedback: showFeedback,
                                            sectionDelivery: { [weak fetchedSections] section, response, outcome in
                                                fetchedSections?.delivery(of: section, response: response,
                                                                          for: pluginID, outcome)
                                            },
                                            permits: permits,
                                            operations: operations,
                                            reportCall: report,
                                            commandChanged: { [weak fetchedSections] in
                                                fetchedSections?.end(pluginID: pluginID)
                                            },
                                            onEnd: { [weak self] ended in
                                                guard self?.sessions[ended.pluginID] === ended else { return }
                                                self?.sessions.removeValue(forKey: ended.pluginID)
                                                self?.fetchedSections?.end(pluginID: ended.pluginID)
                                                self?.sources?.end(pluginID: ended.pluginID)
                                            })
            sessions[action.pluginID] = session
            session.present()
            session.showToast(answer.toast)
            commit(answer.operation, for: action, owner: session)
            return true
        }
        if answer.close { existing?.end(.closedByPlugin) }
        if let toast = answer.toast { showFeedback(toast) }
        commit(answer.operation, for: action, owner: nil)
        return answer.toast != nil || (answer.close && existing != nil) || answer.operation != nil
    }

    private func commit(_ operation: RequestedHostOperation?, for action: ActionConfiguration, owner: PluginViewSession?) {
        guard let operation else { return }
        operations?.commit(operation, for: action, owner: owner, target: .notShown,
                           deliversAfterClose: permitting(action)(HostOperationsContract.outcomeAfterClose))
    }

    public func end(pluginID: PluginID, because reason: PluginViewSessionEnd) {
        sessions[pluginID]?.end(reason)
        if reason == .pluginChanged || reason == .capabilityRevoked {
            operations?.cancelWaiting(of: pluginID, because: reason)
        }
    }
}

struct PageIdentity {
    struct Stamp: Equatable {
        let page: Int
        let component: String
        let instance: Int
    }

    private(set) var pageID: String?
    private var pageInstance = 0
    private var components: [String: (kind: PluginPageComponent.Kind, instance: Int)] = [:]
    private var counter = 0

    mutating func show(_ page: PluginPage?) {
        guard let page else {
            pageID = nil
            counter += 1
            pageInstance = counter
            components = [:]
            return
        }
        if pageID != page.id || page.reset == .page {
            counter += 1
            pageInstance = counter
            components = [:]
        }
        pageID = page.id
        var shown: [String: (kind: PluginPageComponent.Kind, instance: Int)] = [:]
        for component in page.components {
            if let kept = components[component.id], kept.kind == component.kind, page.reset?.resets(component.id) != true {
                shown[component.id] = kept
            } else {
                counter += 1
                shown[component.id] = (component.kind, counter)
            }
        }
        components = shown
    }

    func stamp(page: String, component: String) -> Stamp? {
        guard pageID == page, let shown = components[component] else { return nil }
        return Stamp(page: pageInstance, component: component, instance: shown.instance)
    }

    func isCurrent(_ stamp: Stamp) -> Bool {
        stamp.page == pageInstance && components[stamp.component]?.instance == stamp.instance
    }
}
