import Foundation

public enum HostOperationsContract {
    public static let answerOperation = PluginInterfaceMember.behaviour("answer_operation")
    public static let operationFinished = PluginInterfaceMember.viewEvent("operation_finished")
    public static let showsInsertionTarget = PluginInterfaceMember.behaviour("shows_insertion_target")
    public static let executionTimeInsertionTarget = PluginInterfaceMember.behaviour("execution_time_insertion_target")
    public static let insertionTargetChangedFailure = PluginInterfaceMember.behaviour("insertion_target_changed_failure")

    public static var requestIDs: [String] {
        HostServiceCatalogue.operations.filter { $0.isOffered(at: .request) }.map(\.id)
    }

    public static let outcomeAfterClose = PluginInterfaceMember.behaviour("outcome_after_close")

    public static let members: [PluginInterfaceMember] =
        [answerOperation] + requestIDs.map(PluginInterfaceMember.request)
        + [operationFinished, showsInsertionTarget, executionTimeInsertionTarget,
           insertionTargetChangedFailure, outcomeAfterClose]

    public static let afterCloseStartDeadline = ScriptedActionBudgets.viewEventDeadline

    public static let maximumIDLength = 64
    public static let maximumInsertedBytes = HTTPSRequestBudgets.maximumResponseBodyBytes
}

public struct RequestedHostOperation: Equatable, Hashable {
    public let perform: String
    public let input: JSONValue
    public let id: String?
    public let closesView: Bool
    public let notify: Bool
    public let item: PluginPageItemSnapshot?
    public let items: [PluginPageItemSnapshot]?

    public init(perform: String, input: JSONValue = .null, id: String? = nil, closesView: Bool = false,
                notify: Bool = false, item: PluginPageItemSnapshot? = nil, items: [PluginPageItemSnapshot]? = nil) {
        self.perform = perform
        self.input = input
        self.id = id
        self.closesView = closesView
        self.notify = notify
        self.item = item
        self.items = items
    }

    public init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool) throws {
        guard case .object(let members) = value else { throw Self.violation("is not an object") }
        let unknown = Set(members.keys).subtracting(["perform", "input", "id", "closes_view", "notify"])
        guard unknown.isEmpty else { throw Self.violation("has unknown member \(unknown.sorted().joined(separator: ", "))") }
        guard case .string(let perform)? = members["perform"] else {
            throw Self.violation("does not name the Host Service it performs in perform")
        }
        let definition = try Self.requestable(perform, permits: permits)
        var id: String?
        switch members["id"] {
        case nil: break
        case .string(let text) where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.count <= HostOperationsContract.maximumIDLength:
            id = text
        default:
            throw Self.violation("has an id that is not a non-blank string of at most \(HostOperationsContract.maximumIDLength) characters")
        }
        func flag(_ name: String) throws -> Bool {
            switch members[name] {
            case nil: return false
            case .bool(let value): return value
            default: throw Self.violation("has a \(name) that is not true or false")
            }
        }
        let closesView = try flag("closes_view")
        if perform == "host.showPluginSettings", members["closes_view"] != nil {
            throw Self.violation("closes the view while host.showPluginSettings opens a sheet beside it")
        }
        let input = members["input"] ?? .null
        try HomebrewAutoremove.check(input, service: perform, permits: permits)
        if perform == ReviewedToolTasksAddition.id { try HomebrewCatalogRefresh.check(input, permits: permits) }
        try Self.checkInput(input, of: definition)
        self.init(perform: perform, input: input, id: id, closesView: closesView, notify: try flag("notify"))
    }

    public var json: JSONValue {
        var members: [String: JSONValue] = ["perform": .string(perform)]
        if input != .null { members["input"] = input }
        if let id { members["id"] = .string(id) }
        if closesView { members["closes_view"] = .bool(true) }
        if notify { members["notify"] = .bool(true) }
        return .object(members)
    }

    public var definition: HostServiceDefinition? { HostServiceCatalogue.operation(perform) }

    public var insertedText: String? {
        guard perform == "selection.replace" else { return nil }
        return Self.primaryText(input, member: "text")
    }

    public func implementation() throws -> (service: PluginHostService, input: JSONValue)? {
        guard perform != "host.showPluginSettings", perform != ReviewedToolTasksAddition.id, !CurrentAppAddition.exitIDs.contains(perform), let definition else {
            return nil
        }
        if perform == "clipboardHistory.show" { return (.presentClipboardHistory, .null) }
        return try definition.callImplementation(of: input)
    }

    private static func requestable(_ name: String, permits: (PluginInterfaceMember) -> Bool) throws -> HostServiceDefinition {
        if let ids = internalNameReplacements(of: name) {
            throw violation("names \(name), an internal adapter name; a request names \(ids.joined(separator: " or "))")
        }
        guard let definition = HostServiceCatalogue.operation(name) else {
            throw violation("names \(name), which is not a Host Service of the Plugin API catalogue")
        }
        switch definition.offering(at: .request) {
        case .offered where permits(.request(name)):
            return definition
        case .offered:
            throw violation("names \(name), which nothing the Plugin declares lets an answer request")
        case .reserved:
            throw violation("names \(name), which is reserved and cannot be requested")
        case .notOffered:
            throw violation("names \(name), which cannot be requested in an answer")
        }
    }

    private static func internalNameReplacements(of name: String) -> [String]? {
        if let service = PluginHostService(rawValue: name), service.usesInternalName {
            return HostServiceCatalogue.ids(replacing: service)
        }
        if let command = HostCommand(rawValue: name) { return HostServiceCatalogue.ids(replacing: command) }
        let standardActions = ["copy_text": "clipboard.write", "open_url": "open.url", "insert_text": "selection.replace",
                               "open_plugin_settings": "host.showPluginSettings"]
        return standardActions[name].map { [$0] }
    }

    private static func checkInput(_ input: JSONValue, of definition: HostServiceDefinition) throws {
        let id = definition.id
        if id == ReviewedServicesAddition.id {
            do { try ReviewedServicesAddition.validate(input) } catch { throw violation("gives tools.showServices invalid input") }
            return
        }
        if id == ReviewedToolTasksAddition.id {
            do { _ = try HomebrewTaskInput(input) } catch { throw violation("gives tools.startTask invalid reviewed input") }
            return
        }
        do {
            if try namesApplicationToOpenIn(id, input) { return }
        } catch { throw violation("gives \(id) invalid input") }
        if let primary = definition.primaryMember {
            guard let text = primaryText(input, member: primary) else {
                throw violation("gives \(id) no \(primary): its input is \(primary) as a string, or an object of \(primary) alone")
            }
            try precheck(text, of: id)
            return
        }
        if definition.inputMembers.isEmpty {
            guard input == .null else { throw violation("gives \(id) input, which it takes none of") }
            return
        }
        if id == KeepAwakeAddition.id || id == KeepAwakeAddition.stopID {
            do {
                if id == KeepAwakeAddition.id { _ = try KeepAwakeRequest(input: input) }
                else { _ = try KeepAwakeRequest.stopID(input: input) }
            } catch PluginHostServiceError.invalidInput(let message) {
                throw violation("gives \(id) input it refuses: \(message)")
            }
            return
        }
        if CurrentAppAddition.exitIDs.contains(id) {
            do {
                _ = try AppExitRequest(perform: id, input: input)
            } catch PluginHostServiceError.invalidInput(let message) {
                throw violation("gives \(id) input it refuses: \(message)")
            }
            return
        }
        guard case .object(let members) = input else { throw violation("gives \(id) input that is not an object") }
        if let unknown = members.keys.sorted().first(where: { !definition.inputMembers.contains($0) }) {
            throw violation("gives \(id) the input member \(unknown), which it does not take")
        }
        let required = ["template"]
        for member in required {
            guard case .string(let text)? = members[member], !text.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw violation("gives \(id) no \(member)")
            }
        }
    }

    private static func precheck(_ text: String, of id: String) throws {
        do {
            switch id {
            case "selection.replace":
                guard text.utf8.count <= HostOperationsContract.maximumInsertedBytes else {
                    throw violation("inserts more than 128 KiB")
                }
                // Typed as keyboard events: tabs and line breaks are keys,
                // and any other control character would act on the App.
                if text.unicodeScalars.contains(where: { ($0.value < 0x20 && !["\t", "\n", "\r"].contains($0)) || $0.value == 0x7F }) {
                    throw violation("inserts a control character other than a tab or a line break")
                }
            case "open.url":
                _ = try OpenableURL.validate(text)
            case "open.path":
                _ = try OpenableLocalPath.validate(text)
            case "open.application":
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      text.utf8.count <= OpenableLocalPath.maximumBytes else {
                    throw violation("gives open.application no application path or bundle identifier")
                }
            default:
                break
            }
        } catch PluginHostServiceError.invalidInput(let message) {
            throw violation("gives \(id) input it refuses: \(message)")
        }
    }

    static func primaryText(_ input: JSONValue, member: String) -> String? {
        switch input {
        case .string(let text): return text
        case .object(let members) where members.count == 1:
            if case .string(let text)? = members[member] { return text }
            return nil
        default: return nil
        }
    }

    private static func violation(_ problem: String) -> PluginRuntimeError {
        .protocolViolation("The script's operation " + problem)
    }
}

public enum HostOperationReason: String, CaseIterable, Hashable {
    case toolMissing = "tool_missing", toolFailed = "tool_failed", toolTimedOut = "tool_timed_out", outputTooLarge = "output_too_large"
    case toolBusy = "tool_busy", packageNotFound = "package_not_found", sourceNotAllowed = "source_not_allowed", alreadyInstalled = "already_installed", notOutdated = "not_outdated", taskNotFound = "task_not_found", taskFinished = "task_finished", planChanged = "plan_changed"
    case capabilityDenied = "capability_denied"
    case systemPermissionDenied = "system_permission_denied"
    case automationPermissionDenied = "automation_permission_denied"
    case externalAppMissing = "external_app_missing"
    case externalAppOperationUnsupported = "external_app_operation_unsupported"
    case hostServiceFailed = "host_service_failed"
    case commandUnavailable = "command_unavailable"
    case targetChanged = "target_changed"
    case targetNotShown = "target_not_shown"
    case noTarget = "no_target"
    case secureInput = "secure_input"
    case targetUnresponsive = "target_unresponsive"
    case targetProtected = "target_protected"

    public init(_ error: PluginHostServiceError) {
        switch error {
        case .capabilityDenied, .capabilityScopeDenied: self = .capabilityDenied
        case .systemPermissionDenied: self = .systemPermissionDenied
        case .automationPermissionDenied: self = .automationPermissionDenied
        case .appScriptAvailability: self = .hostServiceFailed
        case .appScriptFailed: self = .hostServiceFailed
        case .externalAppMissing: self = .externalAppMissing
        case .externalAppOperationUnsupported: self = .externalAppOperationUnsupported
        case .insertion(let failure): self = failure.reason
        case .tool(let failure): self = HostOperationReason(rawValue: failure.rawValue) ?? .hostServiceFailed
        case .toolReadFailed: self = .toolFailed
        case .invalidInput, .unavailable, .failed, .storageLimitExceeded, .pathNotFound: self = .hostServiceFailed
        }
    }
}

public enum HostOperationOutcome: Hashable {
    case succeeded
    case refused(HostOperationReason)
    case declined
    case expired
    case cancelled
    case failed(HostOperationReason)

    public var name: String {
        switch self {
        case .succeeded: return "succeeded"
        case .refused: return "refused"
        case .declined: return "declined"
        case .expired: return "expired"
        case .cancelled: return "cancelled"
        case .failed: return "failed"
        }
    }

    public var reason: HostOperationReason? {
        switch self {
        case .refused(let reason), .failed(let reason): return reason
        default: return nil
        }
    }
}

public struct InsertionFailure: Error, Hashable {
    public let reason: HostOperationReason
    public let isRefusal: Bool
    public let message: String

    public init(_ reason: HostOperationReason, refused: Bool = true, message: String) {
        self.reason = reason
        self.isRefusal = refused
        self.message = message
    }

    public var outcome: HostOperationOutcome { isRefusal ? .refused(reason) : .failed(reason) }

    public static let notShown = InsertionFailure(
        .targetNotShown, message: "Nothing showed where the text would go, so nothing was inserted")
    /// The message a synchronous call fails with when its target changed;
    /// it reaches the Plugin's helper, so it names no App.
    public static let changedWithoutNames = InsertionFailure(
        .targetChanged, message: "The App in front is not the one Spinnet showed, so nothing was inserted")
}

/// Process ID, bundle identifier and launch date together, so a reused process
/// ID cannot match. The name is never given to a Plugin.
public struct InsertionTargetApp: Hashable {
    public let processIdentifier: Int32
    public let bundleIdentifier: String?
    public let launchDate: Date?
    public let name: String

    public init(processIdentifier: Int32, bundleIdentifier: String?, launchDate: Date?, name: String) {
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.launchDate = launchDate
        self.name = name
    }

    public func isSameApp(as other: InsertionTargetApp) -> Bool {
        processIdentifier == other.processIdentifier && bundleIdentifier == other.bundleIdentifier
            && launchDate == other.launchDate
    }
}

public enum InsertionTargetCapture: Hashable {
    case notShown
    case shown(app: InsertionTargetApp?, focus: AnyHashable?)

    public var isShown: Bool {
        if case .shown = self { return true }
        return false
    }
}

public extension PluginInterfaceContracts {
    func targetingInsertion(_ request: PluginRuntimeHostServiceRequest, declaredBy manifest: PluginManifest,
                            answering delivery: ViewEventDelivery) throws -> PluginRuntimeHostServiceRequest {
        guard request.service == .insertText,
              permits(HostOperationsContract.executionTimeInsertionTarget, declaredBy: manifest) else { return request }
        guard delivery.answersGesture, delivery.insertionTarget.isShown else {
            throw PluginHostServiceError.insertion(.notShown)
        }
        var targeted = request
        targeted.insertionTarget = delivery.insertionTarget
        return targeted
    }

    func checkUserAction(_ request: PluginRuntimeHostServiceRequest, answering delivery: ViewEventDelivery) throws {
        guard !delivery.answersUser, let event = delivery.event,
              let operation = request.operation.flatMap(HostServiceCatalogue.operation), operation.needsUserAction else { return }
        throw PluginHostServiceError.unavailable(
            "\(operation.id) works only while the script answers the user, not \(event.typeName)")
    }
}

public extension ActionConfiguration {
    func isSameConfiguration(as other: ActionConfiguration) -> Bool {
        pluginID == other.pluginID && declaredCommand == other.declaredCommand && input == other.input
    }
}
