import Foundation
import SpinnetCore
import SpinnetReviewedTools

final class HostOperationsPerformer: HostOperationPerformer {
    private let registry: PluginRegistry
    private let broker: () -> CapabilityCheckedHostServiceBroker?
    private let inserter: TargetedTextInserter
    private let openPluginSettings: (PluginID) -> Void
    private let exits: AppExitPerformer?
    private let tasks: ReviewedTaskOperationPerformer?
    private let queue = DispatchQueue(label: "com.vulpsecula.Spinnet.host-operations", qos: .userInitiated)

    init(registry: PluginRegistry, broker: @escaping () -> CapabilityCheckedHostServiceBroker?,
         inserter: TargetedTextInserter, exits: AppExitPerformer? = nil, tasks: ReviewedTaskOperationPerformer? = nil,
         openPluginSettings: @escaping (PluginID) -> Void) {
        self.registry = registry
        self.broker = broker
        self.inserter = inserter
        self.exits = exits
        self.tasks = tasks
        self.openPluginSettings = openPluginSettings
    }

    func authorize(_ operation: RequestedHostOperation, for action: ActionConfiguration) throws {
        guard let package = registry.package(for: action.pluginID) else {
            throw PluginHostServiceError.unavailable("The Plugin is no longer installed")
        }
        if (CurrentAppAddition.exitIDs.contains(operation.perform) || operation.perform == ReviewedToolTasksAddition.id), let definition = operation.definition {
            guard let broker = broker() else { throw PluginHostServiceError.unavailable("Host Services") }
            if operation.perform == ReviewedToolTasksAddition.id {
                try HomebrewAutoremove.check(operation.input, service: operation.perform, manifest: package.manifest)
                try HomebrewCatalogRefresh.check(operation.input, manifest: package.manifest)
            }
            try broker.authorize(definition, for: package, action: action)
            if operation.perform == ReviewedToolTasksAddition.id { try HomebrewTaskInput(operation.input).authorize(in: package.manifest.scope(for: .runReviewedToolTasks)) }
            return
        }
        guard let (service, _) = try operation.implementation() else {
            guard package.manifest.commands.contains(where: { $0.matchesExecutableDefinition(action.declaredCommand) }) else {
                throw PluginHostServiceError.failed("The Action is not one of this Plugin's Commands")
            }
            return
        }
        guard let broker = broker() else { throw PluginHostServiceError.unavailable("Host Services") }
        try broker.authorize(service, for: package, action: action)
    }

    private static func commandIsGone(_ availability: ActionAvailability) -> Bool {
        switch availability.reason {
        case .pluginMissing?, .pluginDisabled?, .pluginRefused?, .commandMissing?, .commandChanged?: return true
        default: return false
        }
    }

    /// The Action's authority over `operation` as it stands now: the Plugin
    /// and its Command still available, then what `authorize` checks. A
    /// Capability lost, a permission removed or a Plugin changed since
    /// the commit refuses it.
    private func checkAuthorityAsItStands(_ operation: RequestedHostOperation, for action: ActionConfiguration) throws {
        guard registry.package(for: action.pluginID) != nil, !Self.commandIsGone(registry.availability(for: action)) else {
            throw PluginHostServiceError.unavailable("The Plugin or its Command is no longer available")
        }
        try authorize(operation, for: action)
    }

    /// `apps.quit` and `apps.close` bind the App in front when the Host
    /// accepts them, not when they start: without a target they act on that
    /// App, and close or gracefully quit it without a Host Confirmation.
    func accept(_ operation: RequestedHostOperation, for action: ActionConfiguration) -> AcceptedHostOperationTarget {
        if operation.perform == ReviewedToolTasksAddition.id { return tasks?.accept(owner: action.pluginID) ?? .none }
        if operation.perform == KeepAwakeAddition.id {
            let admission = registry.package(for: action.pluginID).flatMap { broker()?.keepAwakeAdmission(for: $0) }
            return .keepAwakeOwner(admission)
        }
        guard CurrentAppAddition.exitIDs.contains(operation.perform), let exits,
              let request = try? AppExitRequest(perform: operation.perform, input: operation.input) else { return .none }
        return exits.accept(request)
    }

    func perform(_ operation: RequestedHostOperation, for action: ActionConfiguration, target: InsertionTargetCapture,
                 accepted: AcceptedHostOperationTarget, completion: @escaping (HostOperationResult) -> Void) {
        perform(operation, for: action, target: target, accepted: accepted, progress: { _ in }, completion: completion)
    }

    func perform(_ operation: RequestedHostOperation, for action: ActionConfiguration, target: InsertionTargetCapture,
                 accepted: AcceptedHostOperationTarget, progress: @escaping (String) -> Void,
                 completion: @escaping (HostOperationResult) -> Void) {
        do {
            try checkAuthorityAsItStands(operation, for: action)
        } catch {
            return completion(.refusal(error))
        }
        if let text = operation.insertedText {
            inserter.insert(text, shown: target, naming: true) { failure in
                completion(failure.map { HostOperationResult($0.outcome, message: $0.message) } ?? HostOperationResult(.succeeded))
            }
            return
        }
        if operation.perform == ReviewedToolTasksAddition.id {
            guard let tasks, let input = try? HomebrewTaskInput(operation.input) else { return completion(.init(.refused(.hostServiceFailed), message: "Reviewed tool Tasks are unavailable")) } // Not localized: a Requested Host Operation result returned to the Plugin
            tasks.perform(input, for: action, accepted: accepted, authorize: { [weak self] in
                guard let self else { throw PluginHostServiceError.unavailable("Host Services") }
                try self.checkAuthorityAsItStands(operation, for: action)
            }, progress: progress, completion: completion)
            return
        }
        if CurrentAppAddition.exitIDs.contains(operation.perform) {
            guard let exits else {
                return completion(HostOperationResult(.refused(.hostServiceFailed), message: "This Host cannot close or quit Apps")) // Not localized: a Requested Host Operation result returned to the Plugin
            }
            let request: AppExitRequest
            do {
                request = try AppExitRequest(perform: operation.perform, input: operation.input)
            } catch {
                let reason = (error as? PluginHostServiceError)?.description ?? error.localizedDescription
                return completion(HostOperationResult(.refused(.hostServiceFailed),
                                                      message: "Spinnet could not read what to close or quit: \(reason)")) // Not localized: a Requested Host Operation result returned to the Plugin
            }
            let name = registry.package(for: action.pluginID)?.manifest.name ?? action.pluginID.rawValue
            exits.perform(request, accepted: accepted, for: action, pluginName: name, authorize: { [weak self] in
                guard let self else { throw PluginHostServiceError.unavailable("Host Services") }
                try self.checkAuthorityAsItStands(operation, for: action)
            }, completion: completion)
            return
        }
        guard let implementation = try? operation.implementation() else {
            openPluginSettings(action.pluginID)
            return completion(HostOperationResult(.succeeded))
        }
        guard let package = registry.package(for: action.pluginID), let broker = broker() else {
            return completion(HostOperationResult(.refused(.commandUnavailable), message: "Host Services are unavailable")) // Not localized: a Requested Host Operation result returned to the Plugin
        }
        let request = PluginRuntimeHostServiceRequest(invocationID: UUID().uuidString, actionID: action.id,
                                                      service: implementation.service, input: implementation.input,
                                                      operation: operation.perform)
        queue.async {
            let result: HostOperationResult
            do {
                _ = try request.namingItsOperation {
                    if operation.perform == KeepAwakeAddition.id {
                        guard case .keepAwakeOwner(let admission?) = accepted else {
                            throw PluginHostServiceError.unavailable("The effect had no current owner when accepted")
                        }
                        return try broker.execute(request: request, for: package, action: action, admittedOwner: admission)
                    }
                    return try broker.execute(request: request, for: package, action: action)
                }
                result = HostOperationResult(.succeeded)
            } catch let error as PluginHostServiceError {
                result = HostOperationResult(.failed(HostOperationReason(error)), message: error.description)
            } catch {
                result = HostOperationResult(.failed(.hostServiceFailed), message: error.localizedDescription)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func abandon(_ pluginID: PluginID, because reason: PluginViewSessionEnd) {
        exits?.abandon(pluginID, because: reason)
        tasks?.abandon(pluginID, because: reason)
    }
}
