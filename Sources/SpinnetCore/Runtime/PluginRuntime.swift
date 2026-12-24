import Foundation
import Darwin

/// The public wire format between the Host and a scripted Plugin helper.
/// Messages are newline-delimited JSON with an explicit top-level variant.
/// The message limit applies to the JSON body, excluding its newline frame.
public enum PluginRuntimeProtocol {
    public enum MessageType: String, Codable, Equatable, Hashable {
        case invocation
        case hostServiceRequest = "host_service_request"
        case hostServiceResponse = "host_service_response"
        case terminal
        case shutdown
    }

    public static let version = "1.0"
    /// Declared by `ScriptedActionBudgets`; exposed here because the codec is
    /// where callers and tests already look for the wire limit.
    public static let maximumMessageBytes = ScriptedActionBudgets.maximumMessageBytes

    public static func encodeInvocation(_ invocation: PluginRuntimeInvocation) throws -> Data {
        try validate(invocation)
        return try encode(invocation, description: "Invocation")
    }

    public static func decodeInvocation(_ data: Data) throws -> PluginRuntimeInvocation {
        try validateMessageSize(data, description: "Invocation")
        do {
            let invocation = try JSONDecoder().decode(PluginRuntimeInvocation.self, from: data)
            try validate(invocation)
            return invocation
        } catch let error as PluginRuntimeError {
            throw error
        } catch {
            throw PluginRuntimeError.protocolViolation("Invocation is malformed")
        }
    }

    public static func encodeResponse(_ response: PluginRuntimeResponse) throws -> Data {
        try validate(response)
        return try encode(response, description: "Terminal response")
    }

    public static func decodeResponse(_ data: Data) throws -> PluginRuntimeResponse {
        try validateMessageSize(data, description: "Response")
        do {
            let response = try JSONDecoder().decode(PluginRuntimeResponse.self, from: data)
            try validate(response)
            return response
        } catch let error as PluginRuntimeError {
            throw error
        } catch {
            throw PluginRuntimeError.protocolViolation("Terminal response is malformed")
        }
    }

    public static func encodeHostServiceRequest(
        _ request: PluginRuntimeHostServiceRequest
    ) throws -> Data {
        try validate(request)
        return try encode(request, description: "Host Service request")
    }

    public static func decodeHostServiceRequest(
        _ data: Data
    ) throws -> PluginRuntimeHostServiceRequest {
        try validateMessageSize(data, description: "Host Service request")
        do {
            let request = try JSONDecoder().decode(
                PluginRuntimeHostServiceRequest.self,
                from: data
            )
            try validate(request)
            return request
        } catch let error as PluginRuntimeError {
            throw error
        } catch {
            throw PluginRuntimeError.protocolViolation("Host Service request is malformed")
        }
    }

    public static func encodeHostServiceCall(_ call: PluginRuntimeHostServiceCall) throws -> Data {
        try validate(call)
        return try encode(call, description: "Host Service request")
    }

    public static func decodeHostServiceCall(_ data: Data) throws -> PluginRuntimeHostServiceCall {
        try validateMessageSize(data, description: "Host Service request")
        do {
            let call = try JSONDecoder().decode(PluginRuntimeHostServiceCall.self, from: data)
            try validate(call)
            return call
        } catch let error as PluginRuntimeError {
            throw error
        } catch {
            throw PluginRuntimeError.protocolViolation("Host Service request is malformed")
        }
    }

    public static func encodeHostServiceResponse(
        _ response: PluginRuntimeHostServiceResponse
    ) throws -> Data {
        try validate(response)
        return try encode(response, description: "Host Service response")
    }

    public static func decodeHostServiceResponse(
        _ data: Data
    ) throws -> PluginRuntimeHostServiceResponse {
        try validateMessageSize(data, description: "Host Service response")
        do {
            let response = try JSONDecoder().decode(
                PluginRuntimeHostServiceResponse.self,
                from: data
            )
            try validate(response)
            return response
        } catch let error as PluginRuntimeError {
            throw error
        } catch {
            throw PluginRuntimeError.protocolViolation("Host Service response is malformed")
        }
    }

    public static func decodeMessageType(_ data: Data) throws -> MessageType {
        try validateMessageSize(data, description: "Message")
        struct Envelope: Decodable {
            let type: MessageType
        }
        do {
            return try JSONDecoder().decode(Envelope.self, from: data).type
        } catch {
            throw PluginRuntimeError.protocolViolation("Message type is invalid")
        }
    }

    /// Reads one newline-delimited message body without buffering more than
    /// the protocol limit. A nil result means the stream reached EOF before
    /// any bytes were received.
    public static func readFrame(
        from handle: FileHandle,
        label: String,
        maximumBytes: Int = maximumMessageBytes
    ) throws -> Data? {
        var line = Data()
        while true {
            let chunk = try readAvailableChunk(from: handle, label: label)
            guard !chunk.isEmpty else {
                if line.isEmpty { return nil }
                throw PluginRuntimeError.protocolViolation(
                    label + " is missing its line delimiter"
                )
            }

            if let newline = chunk.firstIndex(of: 0x0A) {
                line.append(contentsOf: chunk[..<newline])
                guard line.count <= maximumBytes else { throw PluginRuntimeError.protocolViolation(label + " exceeds the message limit") }
                let trailingStart = chunk.index(after: newline)
                guard trailingStart == chunk.endIndex else {
                    throw PluginRuntimeError.protocolViolation(
                        "Expected exactly one " + label.lowercased()
                    )
                }
                return line
            }

            line.append(contentsOf: chunk)
            guard line.count <= maximumBytes else { throw PluginRuntimeError.protocolViolation(label + " exceeds the message limit") }
        }
    }

    private static func readAvailableChunk(
        from handle: FileHandle,
        label: String
    ) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: 8_192)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(handle.fileDescriptor, bytes.baseAddress, bytes.count)
            }
            if count > 0 {
                return Data(buffer.prefix(count))
            }
            if count == 0 {
                return Data()
            }
            if errno == EINTR {
                continue
            }
            throw PluginRuntimeError.protocolViolation(label + " could not be read")
        }
    }

    public static func validate(_ invocation: PluginRuntimeInvocation) throws {
        guard invocation.protocolVersion == version else {
            throw PluginRuntimeError.protocolViolation(
                "Unsupported protocol version " + invocation.protocolVersion
            )
        }
        try validateIdentifier(invocation.invocationID, named: "Invocation ID")
        try validateIdentifier(invocation.pluginID.rawValue, named: "Plugin ID")
        try validateIdentifier(invocation.actionID.rawValue, named: "Action ID")
        try validateIdentifier(invocation.commandID.rawValue, named: "Command ID")
        let path = invocation.scriptPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\\") else {
            throw PluginRuntimeError.protocolViolation("Invocation has an invalid script path")
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.contains("."), !components.contains("..") else {
            throw PluginRuntimeError.protocolViolation("Invocation has an invalid script path")
        }
    }

    public static func validate(_ response: PluginRuntimeResponse) throws {
        guard response.protocolVersion == version else {
            throw PluginRuntimeError.protocolViolation(
                "Unsupported protocol version " + response.protocolVersion
            )
        }
        try validateIdentifier(response.invocationID, named: "Invocation ID")
        try validateIdentifier(response.actionID.rawValue, named: "Action ID")
        if case .failed(let failure) = response.terminal {
            guard !failure.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw PluginRuntimeError.protocolViolation("Terminal failure has no message")
            }
        }
    }

    public static func validate(_ request: PluginRuntimeHostServiceRequest) throws {
        guard request.protocolVersion == version else {
            throw PluginRuntimeError.protocolViolation(
                "Unsupported protocol version " + request.protocolVersion
            )
        }
        try validateIdentifier(request.invocationID, named: "Invocation ID")
        try validateIdentifier(request.actionID.rawValue, named: "Action ID")
        try validateIdentifier(request.requestID, named: "Host Service request ID")
    }

    public static func validate(_ call: PluginRuntimeHostServiceCall) throws {
        guard call.protocolVersion == version else {
            throw PluginRuntimeError.protocolViolation("Unsupported protocol version " + call.protocolVersion)
        }
        try validateIdentifier(call.invocationID, named: "Invocation ID")
        try validateIdentifier(call.actionID.rawValue, named: "Action ID")
        try validateIdentifier(call.requestID, named: "Host Service request ID")
        try validateIdentifier(call.name, named: "Host Service name")
    }

    public static func validate(_ response: PluginRuntimeHostServiceResponse) throws {
        guard response.protocolVersion == version else {
            throw PluginRuntimeError.protocolViolation(
                "Unsupported protocol version " + response.protocolVersion
            )
        }
        try validateIdentifier(response.invocationID, named: "Invocation ID")
        try validateIdentifier(response.actionID.rawValue, named: "Action ID")
        try validateIdentifier(response.requestID, named: "Host Service request ID")
        if response.optionalCapabilityDenied {
            guard case .failed(let failure) = response.outcome, failure.category == .capabilityDenied else {
                throw PluginRuntimeError.protocolViolation("Optional Capability recovery requires a Capability denial")
            }
        }
        if case .failed(let failure) = response.outcome {
            guard !failure.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw PluginRuntimeError.protocolViolation("Host Service failure has no message")
            }
        }
    }

    private static func encode<T: Encodable>(_ value: T, description: String) throws -> Data {
        do {
            let encoder = JSONEncoder()
            // Slashes stay unescaped, so a value measured as Plugin Storage
            // measures it takes no more room in a message.
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(value)
            try validateMessageSize(data, description: description)
            return data
        } catch let error as PluginRuntimeError {
            throw error
        } catch {
            throw PluginRuntimeError.protocolViolation(description + " could not be encoded")
        }
    }

    private static func validateMessageSize(_ data: Data, description: String) throws {
        guard data.count <= maximumMessageBytes else {
            throw PluginRuntimeError.protocolViolation(
                description + " exceeds the message limit"
            )
        }
    }

    private static func validateIdentifier(_ value: String, named name: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PluginRuntimeError.protocolViolation(name + " is empty")
        }
        guard value.count <= 256 else {
            throw PluginRuntimeError.protocolViolation(name + " is too long")
        }
    }
}

/// What the Host tells every script about itself, which the helper hands on
/// as `spinnet.environment`. The Host decides it, not the helper, so a script
/// sees the Host it runs under.
public struct PluginRuntimeEnvironment: Codable, Equatable, Hashable {
    /// The Host's version, from its bundle.
    public let hostVersion: String
    /// The BCP 47 code of the user's first preferred language, such as
    /// `en-US` or `zh-Hans-CN`.
    public let preferredLanguage: String
    /// The language selected for this Plugin's text.
    public let language: String

    public init(hostVersion: String, preferredLanguage: String, language: String = "en") {
        self.hostVersion = hostVersion
        self.preferredLanguage = preferredLanguage
        self.language = language
    }

    /// The running Host's environment, read afresh so a change to the user's
    /// languages reaches the next script.
    public static var current: PluginRuntimeEnvironment {
        current(bundle: .main, preferredLanguages: Locale.preferredLanguages)
    }

    /// An unbundled build reports the current release baseline; a user
    /// without preferred languages gets `en`.
    public static func current(bundle: Bundle, preferredLanguages: [String]) -> PluginRuntimeEnvironment {
        PluginRuntimeEnvironment(
            hostVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? HostVersion.currentString,
            preferredLanguage: preferredLanguages.first ?? "en"
        )
    }

    private enum CodingKeys: String, CodingKey {
        case hostVersion = "host_version"
        case preferredLanguage = "preferred_language"
        case language
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: JSONValue].self)
        guard Set(raw.keys).isSubset(of: ["host_version", "preferred_language", "language"]) else {
            throw PluginRuntimeError.protocolViolation("Environment accepts only host_version, preferred_language and language")
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hostVersion = try container.decode(String.self, forKey: .hostVersion)
        preferredLanguage = try container.decode(String.self, forKey: .preferredLanguage)
        language = try container.decode(String.self, forKey: .language)
    }
}

public struct PluginRuntimeInvocation: Codable, Equatable, Hashable {
    public let protocolVersion: String
    public let invocationID: String
    public let pluginID: PluginID
    public let actionID: ActionID
    public let commandID: CommandID
    public let scriptPath: String
    public let scriptSource: String
    public let input: JSONValue
    public let environment: PluginRuntimeEnvironment
    public let strings: [String: String]
    /// The View Event this invocation answers, as JSON, or null when the
    /// Action starts (ADR 0010).
    public let event: JSONValue
    /// The state the script returned with its last view, or null.
    public let state: JSONValue

    public init(
        protocolVersion: String = PluginRuntimeProtocol.version,
        invocationID: String = UUID().uuidString,
        pluginID: PluginID,
        actionID: ActionID,
        commandID: CommandID,
        scriptPath: String,
        scriptSource: String,
        input: JSONValue,
        environment: PluginRuntimeEnvironment = .current,
        strings: [String: String] = [:],
        event: JSONValue = .null,
        state: JSONValue = .null
    ) {
        self.protocolVersion = protocolVersion
        self.invocationID = invocationID
        self.pluginID = pluginID
        self.actionID = actionID
        self.commandID = commandID
        self.scriptPath = scriptPath
        self.scriptSource = scriptSource
        self.input = input
        self.environment = environment
        self.strings = strings
        self.event = event
        self.state = state
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case type
        case protocolVersion = "protocol_version"
        case invocationID = "invocation_id"
        case pluginID = "plugin_id"
        case actionID = "action_id"
        case commandID = "command_id"
        case scriptPath = "script_path"
        case scriptSource = "script_source"
        case input
        case environment
        case strings
        case event
        case state
    }

    public func encode(to encoder: Encoder) throws {
        try PluginRuntimeProtocol.validate(self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(PluginRuntimeProtocol.MessageType.invocation, forKey: .type)
        try container.encode(protocolVersion, forKey: .protocolVersion)
        try container.encode(invocationID, forKey: .invocationID)
        try container.encode(pluginID, forKey: .pluginID)
        try container.encode(actionID, forKey: .actionID)
        try container.encode(commandID, forKey: .commandID)
        try container.encode(scriptPath, forKey: .scriptPath)
        try container.encode(scriptSource, forKey: .scriptSource)
        try container.encode(input, forKey: .input)
        try container.encode(environment, forKey: .environment)
        if !strings.isEmpty { try container.encode(strings, forKey: .strings) }
        try container.encode(event, forKey: .event)
        try container.encode(state, forKey: .state)
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: JSONValue].self)
        guard Set(raw.keys).isSubset(of: Set(CodingKeys.allCases.map(\.rawValue))) else {
            throw PluginRuntimeError.protocolViolation("Invocation contains unsupported interface declarations or members")
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(PluginRuntimeProtocol.MessageType.self, forKey: .type)
                == .invocation else {
            throw PluginRuntimeError.protocolViolation("Unsupported invocation message type")
        }
        let invocation = PluginRuntimeInvocation(
            protocolVersion: try container.decode(String.self, forKey: .protocolVersion),
            invocationID: try container.decode(String.self, forKey: .invocationID),
            pluginID: try container.decode(PluginID.self, forKey: .pluginID),
            actionID: try container.decode(ActionID.self, forKey: .actionID),
            commandID: try container.decode(CommandID.self, forKey: .commandID),
            scriptPath: try container.decode(String.self, forKey: .scriptPath),
            scriptSource: try container.decode(String.self, forKey: .scriptSource),
            input: try container.decode(JSONValue.self, forKey: .input),
            environment: try container.decode(PluginRuntimeEnvironment.self, forKey: .environment),
            strings: container.contains(.strings) ? try container.decode([String: String].self, forKey: .strings) : [:],
            event: try container.decode(JSONValue.self, forKey: .event),
            state: try container.decode(JSONValue.self, forKey: .state)
        )
        try PluginRuntimeProtocol.validate(invocation)
        self = invocation
    }
}

/// A request emitted by the helper while one Action is executing. The
/// connection supplies Plugin identity; this message deliberately carries no
/// helper-owned identity or Capability claims.
public struct PluginRuntimeHostServiceRequest: Codable, Equatable, Hashable {
    public let protocolVersion: String
    public let invocationID: String
    public let actionID: ActionID
    public let requestID: String
    /// The Host Service that performs the request.
    public let service: PluginHostService
    /// Its input, as `service` takes it.
    public let input: JSONValue
    /// The public catalogue ID resolved to the internal service adapter.
    /// The Host sets this provenance; it never reads it from a message.
    public let operation: String?
    /// For insertion answering a View Session gesture, the target the Host
    /// showed when the user acted. Execution checks it against current focus.
    /// Host provenance only; never decoded from a helper message.
    public var insertionTarget: InsertionTargetCapture?
    public init(
        protocolVersion: String = PluginRuntimeProtocol.version,
        invocationID: String,
        actionID: ActionID,
        requestID: String = UUID().uuidString,
        service: PluginHostService,
        input: JSONValue = .null,
        operation: String? = nil
    ) {
        self.protocolVersion = protocolVersion
        self.invocationID = invocationID
        self.actionID = actionID
        self.requestID = requestID
        self.service = service
        self.input = input
        self.operation = operation
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case protocolVersion = "protocol_version"
        case invocationID = "invocation_id"
        case actionID = "action_id"
        case requestID = "request_id"
        case service
        case input
    }

    public func encode(to encoder: Encoder) throws {
        try PluginRuntimeProtocol.validate(self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(
            PluginRuntimeProtocol.MessageType.hostServiceRequest,
            forKey: .type
        )
        try container.encode(protocolVersion, forKey: .protocolVersion)
        try container.encode(invocationID, forKey: .invocationID)
        try container.encode(actionID, forKey: .actionID)
        try container.encode(requestID, forKey: .requestID)
        try container.encode(service, forKey: .service)
        try container.encode(input, forKey: .input)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(PluginRuntimeProtocol.MessageType.self, forKey: .type)
                == .hostServiceRequest else {
            throw PluginRuntimeError.protocolViolation(
                "Unsupported Host Service request message type"
            )
        }
        let request = PluginRuntimeHostServiceRequest(
            protocolVersion: try container.decode(String.self, forKey: .protocolVersion),
            invocationID: try container.decode(String.self, forKey: .invocationID),
            actionID: try container.decode(ActionID.self, forKey: .actionID),
            requestID: try container.decode(String.self, forKey: .requestID),
            service: try container.decode(PluginHostService.self, forKey: .service),
            input: try container.decode(JSONValue.self, forKey: .input)
        )
        try PluginRuntimeProtocol.validate(request)
        self = request
    }
}

/// A Host Service request as the helper sends it, before the Host resolves
/// the catalogue ID the script gave. It is the same message as
/// `PluginRuntimeHostServiceRequest`, with `service` read as any name, so the
/// Host can refuse a name with a reason rather than as a broken message.
public struct PluginRuntimeHostServiceCall: Codable, Equatable, Hashable {
    public let protocolVersion: String
    public let invocationID: String
    public let actionID: ActionID
    public let requestID: String
    public let name: String
    public let input: JSONValue

    public init(protocolVersion: String = PluginRuntimeProtocol.version, invocationID: String, actionID: ActionID,
                requestID: String = UUID().uuidString, name: String, input: JSONValue = .null) {
        self.protocolVersion = protocolVersion
        self.invocationID = invocationID
        self.actionID = actionID
        self.requestID = requestID
        self.name = name
        self.input = input
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case protocolVersion = "protocol_version"
        case invocationID = "invocation_id"
        case actionID = "action_id"
        case requestID = "request_id"
        case name = "service"
        case input
    }

    public func encode(to encoder: Encoder) throws {
        try PluginRuntimeProtocol.validate(self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(PluginRuntimeProtocol.MessageType.hostServiceRequest, forKey: .type)
        try container.encode(protocolVersion, forKey: .protocolVersion)
        try container.encode(invocationID, forKey: .invocationID)
        try container.encode(actionID, forKey: .actionID)
        try container.encode(requestID, forKey: .requestID)
        try container.encode(name, forKey: .name)
        try container.encode(input, forKey: .input)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(PluginRuntimeProtocol.MessageType.self, forKey: .type) == .hostServiceRequest else {
            throw PluginRuntimeError.protocolViolation("Unsupported Host Service request message type")
        }
        let call = PluginRuntimeHostServiceCall(
            protocolVersion: try container.decode(String.self, forKey: .protocolVersion),
            invocationID: try container.decode(String.self, forKey: .invocationID),
            actionID: try container.decode(ActionID.self, forKey: .actionID),
            requestID: try container.decode(String.self, forKey: .requestID),
            name: try container.decode(String.self, forKey: .name),
            input: try container.decode(JSONValue.self, forKey: .input)
        )
        try PluginRuntimeProtocol.validate(call)
        self = call
    }
}

public enum PluginRuntimeFailureCategory: String, Codable, Equatable, Hashable {
    case timedOut = "timed_out"
    case invalidInvocation = "invalid_invocation"
    case scriptError = "script_error"
    case helperError = "helper_error"
    case capabilityDenied = "capability_denied"
    case systemPermissionDenied = "system_permission_denied"
    case automationPermissionDenied = "automation_permission_denied"
    case toolBusy = "tool_busy", packageNotFound = "package_not_found", sourceNotAllowed = "source_not_allowed", alreadyInstalled = "already_installed", notOutdated = "not_outdated", taskNotFound = "task_not_found", taskFinished = "task_finished", planChanged = "plan_changed"
    case toolMissing = "tool_missing"
    case toolTimedOut = "tool_timed_out"
    case toolFailed = "tool_failed"
    case outputTooLarge = "output_too_large"
    case appScriptFailed = "app_script_failed"
    case externalAppNotRunning = "external_app_not_running"
    case automationPermissionNeeded = "automation_permission_needed"
    case externalAppMissing = "external_app_missing"
    case externalAppOperationUnsupported = "external_app_operation_unsupported"
    case hostServiceFailed = "host_service_failed"
    /// A Plugin Storage write over a limit, which stored nothing.
    case storageLimitExceeded = "storage_limit_exceeded"
    /// A synchronous `selection.replace` in a View Session of a Plugin
    /// using insertion targeting found another App in front than the one
    /// the Host showed (ADR 0018).
    case insertionTargetChanged = "insertion_target_changed"

    /// Whether the helper hands this Host Service failure to the script as
    /// an error it may catch. Every other failure ends the invocation, so a
    /// refusal can never fall through to a later protected operation; a
    /// write that did not fit harms nothing and the script may recover.
    public var isCatchableByScript: Bool {
        [.appScriptFailed, .externalAppNotRunning, .automationPermissionNeeded, .storageLimitExceeded, .toolBusy, .packageNotFound, .sourceNotAllowed, .alreadyInstalled, .notOutdated, .taskNotFound, .taskFinished, .planChanged, .toolMissing, .toolTimedOut, .toolFailed, .outputTooLarge].contains(self)
    }
}

public struct PluginRuntimeFailure: Codable, Equatable, Hashable {
    public let category: PluginRuntimeFailureCategory
    public let message: String

    public let number: Int?

    public init(category: PluginRuntimeFailureCategory, message: String, number: Int? = nil) {
        self.number = number
        self.category = category
        self.message = message
    }
}

public enum PluginRuntimeHostServiceOutcome: Codable, Equatable, Hashable {
    case succeeded(JSONValue)
    case failed(PluginRuntimeFailure)

    private enum CodingKeys: String, CodingKey {
        case kind
        case result
        case failure
    }

    private enum Kind: String, Codable {
        case succeeded
        case failed
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .succeeded(let result):
            try container.encode(Kind.succeeded, forKey: .kind)
            try container.encode(result, forKey: .result)
        case .failed(let failure):
            try container.encode(Kind.failed, forKey: .kind)
            try container.encode(failure, forKey: .failure)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .succeeded:
            guard container.contains(.result), !container.contains(.failure) else {
                throw PluginRuntimeError.protocolViolation(
                    "Succeeded Host Service response has an invalid payload"
                )
            }
            self = .succeeded(try container.decode(JSONValue.self, forKey: .result))
        case .failed:
            guard container.contains(.failure), !container.contains(.result) else {
                throw PluginRuntimeError.protocolViolation(
                    "Failed Host Service response has an invalid payload"
                )
            }
            self = .failed(try container.decode(PluginRuntimeFailure.self, forKey: .failure))
        }
    }
}

public struct PluginRuntimeHostServiceResponse: Codable, Equatable, Hashable {
    public let protocolVersion: String
    public let invocationID: String
    public let actionID: ActionID
    public let requestID: String
    public let outcome: PluginRuntimeHostServiceOutcome
    /// Set only by the Host for a denied optional Capability declared by the
    /// current Command. Helpers cannot use this to grant a later request.
    public let optionalCapabilityDenied: Bool

    public init(
        protocolVersion: String = PluginRuntimeProtocol.version,
        invocationID: String,
        actionID: ActionID,
        requestID: String,
        outcome: PluginRuntimeHostServiceOutcome,
        optionalCapabilityDenied: Bool = false
    ) {
        self.protocolVersion = protocolVersion
        self.invocationID = invocationID
        self.actionID = actionID
        self.requestID = requestID
        self.outcome = outcome
        self.optionalCapabilityDenied = optionalCapabilityDenied
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case protocolVersion = "protocol_version"
        case invocationID = "invocation_id"
        case actionID = "action_id"
        case requestID = "request_id"
        case outcome
        case optionalCapabilityDenied = "optional_capability_denied"
    }

    public func encode(to encoder: Encoder) throws {
        try PluginRuntimeProtocol.validate(self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(
            PluginRuntimeProtocol.MessageType.hostServiceResponse,
            forKey: .type
        )
        try container.encode(protocolVersion, forKey: .protocolVersion)
        try container.encode(invocationID, forKey: .invocationID)
        try container.encode(actionID, forKey: .actionID)
        try container.encode(requestID, forKey: .requestID)
        try container.encode(outcome, forKey: .outcome)
        if optionalCapabilityDenied { try container.encode(true, forKey: .optionalCapabilityDenied) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(PluginRuntimeProtocol.MessageType.self, forKey: .type)
                == .hostServiceResponse else {
            throw PluginRuntimeError.protocolViolation(
                "Unsupported Host Service response message type"
            )
        }
        let response = PluginRuntimeHostServiceResponse(
            protocolVersion: try container.decode(String.self, forKey: .protocolVersion),
            invocationID: try container.decode(String.self, forKey: .invocationID),
            actionID: try container.decode(ActionID.self, forKey: .actionID),
            requestID: try container.decode(String.self, forKey: .requestID),
            outcome: try container.decode(
                PluginRuntimeHostServiceOutcome.self,
                forKey: .outcome
            ),
            optionalCapabilityDenied: try container.decodeIfPresent(Bool.self, forKey: .optionalCapabilityDenied) ?? false
        )
        try PluginRuntimeProtocol.validate(response)
        self = response
    }
}

public enum PluginRuntimeTerminal: Codable, Equatable, Hashable {
    case succeeded(JSONValue)
    case failed(PluginRuntimeFailure)

    private enum CodingKeys: String, CodingKey {
        case kind
        case result
        case failure
    }

    private enum Kind: String, Codable {
        case succeeded
        case failed
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .succeeded(let result):
            try container.encode(Kind.succeeded, forKey: .kind)
            try container.encode(result, forKey: .result)
        case .failed(let failure):
            try container.encode(Kind.failed, forKey: .kind)
            try container.encode(failure, forKey: .failure)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .succeeded:
            guard container.contains(.result), !container.contains(.failure) else {
                throw PluginRuntimeError.protocolViolation(
                    "Succeeded terminal result has an invalid payload"
                )
            }
            self = .succeeded(try container.decode(JSONValue.self, forKey: .result))
        case .failed:
            guard container.contains(.failure), !container.contains(.result) else {
                throw PluginRuntimeError.protocolViolation(
                    "Failed terminal result has an invalid payload"
                )
            }
            self = .failed(try container.decode(PluginRuntimeFailure.self, forKey: .failure))
        }
    }
}

public struct PluginRuntimeResponse: Codable, Equatable, Hashable {
    public let protocolVersion: String
    public let invocationID: String
    public let actionID: ActionID
    public let terminal: PluginRuntimeTerminal

    public init(
        protocolVersion: String = PluginRuntimeProtocol.version,
        invocationID: String,
        actionID: ActionID = ActionID(""),
        terminal: PluginRuntimeTerminal
    ) {
        self.protocolVersion = protocolVersion
        self.invocationID = invocationID
        self.actionID = actionID
        self.terminal = terminal
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case protocolVersion = "protocol_version"
        case invocationID = "invocation_id"
        case actionID = "action_id"
        case terminal
    }

    public func encode(to encoder: Encoder) throws {
        try PluginRuntimeProtocol.validate(self)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(PluginRuntimeProtocol.MessageType.terminal, forKey: .type)
        try container.encode(protocolVersion, forKey: .protocolVersion)
        try container.encode(invocationID, forKey: .invocationID)
        try container.encode(actionID, forKey: .actionID)
        try container.encode(terminal, forKey: .terminal)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(PluginRuntimeProtocol.MessageType.self, forKey: .type)
                == .terminal else {
            throw PluginRuntimeError.protocolViolation("Unsupported terminal message type")
        }
        let response = PluginRuntimeResponse(
            protocolVersion: try container.decode(String.self, forKey: .protocolVersion),
            invocationID: try container.decode(String.self, forKey: .invocationID),
            actionID: try container.decode(ActionID.self, forKey: .actionID),
            terminal: try container.decode(PluginRuntimeTerminal.self, forKey: .terminal)
        )
        try PluginRuntimeProtocol.validate(response)
        self = response
    }
}

public enum PluginRuntimeError: Error, Equatable, CustomStringConvertible, LocalizedError {
    case cancelled
    case timedOut
    case helperTerminated
    case helperResourceExceeded
    case invalidAction(String)
    case helperUnavailable(String)
    case helperLaunchFailed(String)
    case helperCrashed(signal: Int32?)
    case protocolViolation(String)
    case scriptFailed(String)
    case capabilityDenied(String)
    case systemPermissionDenied(String)
    case automationPermissionDenied(String)
    case externalAppMissing(String)
    case externalAppOperationUnsupported(String)
    case hostServiceFailed(String)
    /// `host_operations`' synchronous insertion found its target changed.
    case insertionTargetChanged(String)

    public var description: String {
        switch self {
        case .cancelled: return "Action cancelled"
        case .timedOut: return "Action deadline exceeded"
        case .helperTerminated: return "Plugin helper terminated"
        case .helperResourceExceeded: return "Plugin helper exceeded its memory limit"
        case .invalidAction(let message):
            return "Invalid scripted Action: \(message)"
        case .helperUnavailable(let message):
            return "Plugin helper unavailable: \(message)"
        case .helperLaunchFailed(let message):
            return "Plugin helper could not launch: \(message)"
        case .helperCrashed(let signal):
            if let signal { return "Plugin helper terminated by signal \(signal)" }
            return "Plugin helper terminated unexpectedly"
        case .protocolViolation(let message):
            return "Plugin helper protocol violation: \(message)"
        case .scriptFailed(let message):
            return "Plugin script failed: \(message)"
        case .capabilityDenied(let message):
            return "Plugin Capability denied: \(message)"
        case .systemPermissionDenied(let message):
            return "Required System Permission denied: \(message)"
        case .automationPermissionDenied(let message):
            return message
        case .externalAppMissing(let message):
            return message
        case .externalAppOperationUnsupported(let message):
            return message
        case .hostServiceFailed(let message):
            return "Plugin Host Service failed: \(message)"
        case .insertionTargetChanged(let message):
            return message
        }
    }

    public var errorDescription: String? { description }

    public var failureCategory: ActionFailureCategory {
        switch self {
        case .cancelled: return .cancelled
        case .timedOut: return .timedOut
        case .helperTerminated: return .helperTerminated
        case .helperResourceExceeded: return .helperTerminated
        case .invalidAction:
            return .invalidConfiguration
        case .helperUnavailable, .helperLaunchFailed:
            return .helperUnavailable
        case .helperCrashed:
            return .helperCrashed
        case .protocolViolation:
            return .runtimeProtocolFailed
        case .scriptFailed:
            return .scriptedActionFailed
        case .capabilityDenied:
            return .capabilityDenied
        case .systemPermissionDenied:
            return .systemPermissionDenied
        case .automationPermissionDenied:
            return .automationPermissionDenied
        case .externalAppMissing:
            return .externalAppMissing
        case .externalAppOperationUnsupported:
            return .externalAppOperationUnsupported
        case .hostServiceFailed:
            return .hostServiceFailed
        case .insertionTargetChanged:
            return .insertionTargetChanged
        }
    }
}

/// Validates the ordered messages on one Host-selected Plugin connection.
/// Identity is supplied by the Host when this object is created; no value
/// received from a helper can change it or grant a Capability.
public final class PluginRuntimeConnection {
    public enum State: Equatable {
        case ready
        case awaitingResponse(invocationID: String, actionID: ActionID)
        case awaitingHostServiceResponse(
            invocationID: String,
            actionID: ActionID,
            requestID: String
        )
        case closed
    }

    public let pluginID: PluginID
    public private(set) var state: State = .ready

    private var invocationIDs: Set<String> = []
    private var actionIDs: Set<ActionID> = []
    private var hostServiceRequestIDs: Set<String> = []

    public init(pluginID: PluginID) {
        self.pluginID = pluginID
    }

    /// Encodes a Host-owned request and moves the connection into its waiting
    /// state. A connection cannot have a second request in flight.
    public func prepareInvocation(_ invocation: PluginRuntimeInvocation) throws -> Data {
        guard state == .ready else {
            return try fail("Invocation is out of order")
        }

        do {
            try PluginRuntimeProtocol.validate(invocation)
            guard invocation.pluginID == pluginID else {
                throw PluginRuntimeError.protocolViolation(
                    "Invocation Plugin identity does not match the connection"
                )
            }
            guard invocationIDs.insert(invocation.invocationID).inserted else {
                throw PluginRuntimeError.protocolViolation("Invocation ID is duplicated")
            }
            guard actionIDs.insert(invocation.actionID).inserted else {
                throw PluginRuntimeError.protocolViolation("Action ID is duplicated")
            }
            let data = try PluginRuntimeProtocol.encodeInvocation(invocation)
            state = .awaitingResponse(
                invocationID: invocation.invocationID,
                actionID: invocation.actionID
            )
            return data
        } catch {
            state = .closed
            throw error
        }
    }

    /// Accepts one terminal response for the currently active invocation.
    /// Any malformed, duplicated, or out-of-order response closes the
    /// connection so a hostile helper cannot continue using it.
    @discardableResult
    public func acceptResponse(_ response: PluginRuntimeResponse) throws -> PluginRuntimeTerminal {
        guard case .awaitingResponse(let invocationID, let actionID) = state else {
            return try fail("Terminal response is out of order")
        }

        do {
            try PluginRuntimeProtocol.validate(response)
            guard response.invocationID == invocationID else {
                throw PluginRuntimeError.protocolViolation(
                    "Terminal response has the wrong invocation ID"
                )
            }
            guard response.actionID == actionID else {
                throw PluginRuntimeError.protocolViolation(
                    "Terminal response has the wrong Action ID"
                )
            }
            state = .ready
            return response.terminal
        } catch {
            state = .closed
            throw error
        }
    }

    /// Accepts one helper Host Service request for the current Action. Only
    /// one request may be waiting for a Host response at a time.
    @discardableResult
    public func acceptHostServiceRequest(
        _ request: PluginRuntimeHostServiceRequest
    ) throws -> PluginRuntimeHostServiceRequest {
        try accept(invocationID: request.invocationID, actionID: request.actionID, requestID: request.requestID) {
            try PluginRuntimeProtocol.validate(request)
        }
        return request
    }

    /// Accepts one helper Host Service request for the current Action, before
    /// the Host resolves the name it gives.
    @discardableResult
    public func acceptHostServiceCall(_ call: PluginRuntimeHostServiceCall) throws -> PluginRuntimeHostServiceCall {
        try accept(invocationID: call.invocationID, actionID: call.actionID, requestID: call.requestID) {
            try PluginRuntimeProtocol.validate(call)
        }
        return call
    }

    private func accept(invocationID requestInvocationID: String, actionID requestActionID: ActionID,
                        requestID: String, validate: () throws -> Void) throws {
        guard case .awaitingResponse(let invocationID, let actionID) = state else {
            return try fail("Host Service request is out of order")
        }

        do {
            try validate()
            guard requestInvocationID == invocationID else {
                throw PluginRuntimeError.protocolViolation(
                    "Host Service request has the wrong invocation ID"
                )
            }
            guard requestActionID == actionID else {
                throw PluginRuntimeError.protocolViolation(
                    "Host Service request has the wrong Action ID"
                )
            }
            guard hostServiceRequestIDs.insert(requestID).inserted else {
                throw PluginRuntimeError.protocolViolation(
                    "Host Service request ID is duplicated"
                )
            }
            state = .awaitingHostServiceResponse(
                invocationID: invocationID,
                actionID: actionID,
                requestID: requestID
            )
        } catch {
            state = .closed
            throw error
        }
    }

    /// Encodes the Host's response and returns the connection to the terminal
    /// response state. The connection-bound Plugin identity is never taken
    /// from the helper request or response.
    public func prepareHostServiceResponse(
        _ response: PluginRuntimeHostServiceResponse
    ) throws -> Data {
        guard case .awaitingHostServiceResponse(
            let invocationID,
            let actionID,
            let requestID
        ) = state else {
            return try fail("Host Service response is out of order")
        }

        do {
            try PluginRuntimeProtocol.validate(response)
            guard response.invocationID == invocationID else {
                throw PluginRuntimeError.protocolViolation(
                    "Host Service response has the wrong invocation ID"
                )
            }
            guard response.actionID == actionID else {
                throw PluginRuntimeError.protocolViolation(
                    "Host Service response has the wrong Action ID"
                )
            }
            guard response.requestID == requestID else {
                throw PluginRuntimeError.protocolViolation(
                    "Host Service response has the wrong request ID"
                )
            }
            let data = try PluginRuntimeProtocol.encodeHostServiceResponse(response)
            state = .awaitingResponse(invocationID: invocationID, actionID: actionID)
            return data
        } catch {
            state = .closed
            throw error
        }
    }

    public func close() {
        state = .closed
    }

    private func fail<T>(_ message: String) throws -> T {
        state = .closed
        throw PluginRuntimeError.protocolViolation(message)
    }
}

/// The Host-level seam for an Action whose Command is implemented by a
/// Plugin-owned script. Production uses `PluginRuntimeSupervisor`; tests can
/// inject a deterministic executor without reaching through the supervisor.
public protocol ScriptedActionExecutor {
    /// Runs the script once to answer `delivery`: the Action's own start, or
    /// one View Event of its View Session. Every invocation goes through the
    /// same helper, broker and deadline, whichever it answers.
    func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?,
        control: ActionExecutionControl,
        delivering delivery: ViewEventDelivery
    ) throws -> JSONValue

    func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?,
        control: ActionExecutionControl
    ) throws -> JSONValue

    func execute(_ action: ActionConfiguration, in package: PluginPackage) throws -> JSONValue

    func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?
    ) throws -> JSONValue
}

public extension ScriptedActionExecutor {
    /// An executor that knows nothing of View Sessions runs only an Action's
    /// start, and refuses a View Event rather than answer it without one.
    func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?,
        control: ActionExecutionControl,
        delivering delivery: ViewEventDelivery
    ) throws -> JSONValue {
        guard delivery == .actionStart else {
            throw PluginRuntimeError.invalidAction("This executor cannot deliver View Events")
        }
        return try execute(action, in: package, using: hostServiceBroker, control: control)
    }

    func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?,
        control: ActionExecutionControl
    ) throws -> JSONValue {
        try control.check()
        let result = try execute(action, in: package, using: hostServiceBroker)
        try control.check()
        return result
    }

    func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?
    ) throws -> JSONValue {
        try execute(action, in: package)
    }
}

/// Lazily owns one serialized, reusable helper per Plugin.
public final class PluginRuntimeSupervisor: ScriptedActionExecutor {
    public let helperURL: URL

    private let fileManager: FileManager
    private let helperArguments: [String]
    private let processFactory: () -> Process
    private let pipeFactory: () -> Pipe
    private let resourceSampler: PluginHelperResourceSamplerClosure
    private let resourceSchedule: PluginHelperResourceScheduler
    private let resourceLimitBytes: UInt64
    private let environment: () -> PluginRuntimeEnvironment
    /// What the Host offers: every run is checked against it, and each Host
    /// Service request against the members the Plugin declared. With a
    /// registry, it is the registry's, which admitted the package.
    private let contracts: PluginInterfaceContracts

    private let registry: PluginRegistry?
    private let grantStore: PluginCapabilityGrantStore?
    private var registryObserver: UUID?
    private var grantObserver: UUID?
    private let helpers: PluginHelperPool
    private let launchLock = NSLock()
    private var launches = 0
    public var launchCount: Int {
        launchLock.lock()
        defer { launchLock.unlock() }
        return launches
    }

    /// Internal observation point for serialized work admission.
    func queuedActionCount(for pluginID: PluginID) -> Int {
        helpers.waitingActionCount(for: pluginID)
    }

    public init(
        helperURL: URL,
        registry: PluginRegistry? = nil,
        grantStore: PluginCapabilityGrantStore? = nil,
        fileManager: FileManager = .default,
        helperArguments: [String] = [],
        processFactory: @escaping () -> Process = Process.init,
        pipeFactory: @escaping () -> Pipe = Pipe.init,
        schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void = { delay, operation in
            DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: operation)
        },
        resourceSampler: @escaping PluginHelperResourceSamplerClosure = { processID in
            PluginHelperResourceSampler.physFootprint(processID: processID)
        },
        resourceSchedule: @escaping PluginHelperResourceScheduler = { delay, operation in
            DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: operation)
        },
        resourceLimitBytes: UInt64 = ScriptedActionBudgets.helperPhysFootprintBytes,
        environment: @escaping () -> PluginRuntimeEnvironment = { .current },
        contracts: PluginInterfaceContracts = .host
    ) {
        precondition(registry.map { $0.contracts == contracts } ?? true,
                     "A supervisor runs Plugins against the contracts its registry admitted them under")
        self.contracts = contracts
        self.registry = registry
        self.grantStore = grantStore
        self.helpers = PluginHelperPool(schedule: schedule)
        self.helperURL = helperURL
        self.fileManager = fileManager
        self.helperArguments = helperArguments
        self.processFactory = processFactory
        self.pipeFactory = pipeFactory
        self.resourceSampler = resourceSampler
        self.resourceSchedule = resourceSchedule
        self.resourceLimitBytes = resourceLimitBytes
        self.environment = environment
        registryObserver = registry?.observeInvalidation { [weak self] in self?.terminate(pluginID: $0) }
        grantObserver = grantStore?.observeRevocation { [weak self] in self?.terminate(pluginID: $0) }
    }

    public func terminate(pluginID: PluginID) { helpers.terminate(pluginID: pluginID) }

    public func shutdown() { helpers.shutdown() }

    deinit {
        if let registryObserver { registry?.removeInvalidationObserver(registryObserver) }
        if let grantObserver { grantStore?.removeRevocationObserver(grantObserver) }
        shutdown()
    }

    public func execute(_ action: ActionConfiguration, in package: PluginPackage) throws -> JSONValue {
        try execute(action, in: package, using: nil)
    }

    public func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?
    ) throws -> JSONValue {
        try execute(action, in: package, using: hostServiceBroker, control: ActionExecutionControl())
    }

    public func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?,
        control: ActionExecutionControl
    ) throws -> JSONValue {
        try execute(action, in: package, using: hostServiceBroker, control: control, delivering: .actionStart)
    }

    public func execute(
        _ action: ActionConfiguration,
        in package: PluginPackage,
        using hostServiceBroker: PluginHostServiceBroker?,
        control: ActionExecutionControl,
        delivering delivery: ViewEventDelivery
    ) throws -> JSONValue {
        var preparation: AppScriptPreparation?
        defer { preparation?.end() }
        if delivery == .actionStart, !package.manifest.scripts(for: action.commandID).isEmpty {
            if let broker = hostServiceBroker as? CapabilityCheckedHostServiceBroker {
                control.beginPreparation()
                preparation = try broker.prepareAppScripts(for: package, action: action, control: control)
            }
            control.restartDeadline()
        }
        var lease = try helpers.acquire(pluginID: action.pluginID, control: control)
        defer { helpers.release(lease) }
        try control.check()
        let timeout = DispatchWorkItem { control.stop(.timedOut) }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(
            deadline: .now() + max(0, control.deadline - ProcessInfo.processInfo.systemUptime),
            execute: timeout
        )
        defer { timeout.cancel(); control.clearTermination() }
        guard action.execution == .javascript else {
            throw PluginRuntimeError.invalidAction("Action is not a JavaScript Command")
        }
        guard package.manifest.id == action.pluginID else {
            throw PluginRuntimeError.invalidAction("Action and Plugin package do not match")
        }
        guard package.manifest.commands.contains(where: {
            $0.matchesExecutableDefinition(action.declaredCommand)
        }) else {
            throw PluginRuntimeError.invalidAction("Action Command is not declared by the Plugin")
        }
        do {
            try contracts.check(package.manifest)
        } catch {
            throw PluginRuntimeError.invalidAction(error.localizedDescription)
        }
        guard let scriptPath = action.scriptPath else {
            throw PluginRuntimeError.invalidAction("Action does not declare a script")
        }
        guard let scriptURL = safeScriptURL(path: scriptPath, packageRoot: package.rootURL),
              fileManager.isReadableFile(atPath: scriptURL.path) else {
            throw PluginRuntimeError.invalidAction("Script \(scriptPath) is not available")
        }
        let scriptSource: String
        do {
            scriptSource = try String(contentsOf: scriptURL, encoding: .utf8)
        } catch {
            throw PluginRuntimeError.invalidAction("Script \(scriptPath) could not be read")
        }

        let hostEnvironment = environment()
        let invocation = PluginRuntimeInvocation(
            pluginID: action.pluginID,
            actionID: action.id,
            commandID: action.commandID,
            scriptPath: scriptPath,
            scriptSource: scriptSource,
            input: action.input,
            environment: PluginRuntimeEnvironment(hostVersion: hostEnvironment.hostVersion,
                preferredLanguage: hostEnvironment.preferredLanguage, language: package.language),
            strings: package.strings,
            event: delivery.event?.json ?? .null,
            state: delivery.state
        )
        let connection = PluginRuntimeConnection(pluginID: package.manifest.id)
        let requestData: Data
        do {
            requestData = try connection.prepareInvocation(invocation)
        } catch let error as PluginRuntimeError {
            throw error
        } catch {
            throw PluginRuntimeError.protocolViolation("Invocation could not be encoded")
        }

        let create = { [self] (helperLease: PluginHelperPool.Lease) throws -> PluginHelperProcess in
            let process = processFactory()
            let inputPipe = pipeFactory().throwingOnBrokenPipe()
            let outputPipe = pipeFactory()
            process.executableURL = helperURL
            process.arguments = helperArguments
            process.standardInput = inputPipe
            process.standardOutput = outputPipe
            process.standardError = FileHandle.standardError
            try control.check()
            do { try process.run() }
            catch { throw PluginRuntimeError.helperLaunchFailed(error.localizedDescription) }
            launchLock.lock()
            launches += 1
            launchLock.unlock()
            return PluginHelperProcess(
                process: process,
                input: inputPipe,
                output: outputPipe,
                pluginID: action.pluginID,
                resourceSampler: resourceSampler,
                resourceSchedule: resourceSchedule,
                resourceLimitBytes: resourceLimitBytes,
                onFailure: { [weak self, weak helperLease] helper, reason, preservingCompletedTerminal in
                    guard let self, let helperLease else { return }
                    self.helpers.terminate(
                        helperLease,
                        helper: helper,
                        reason: reason,
                        preservingCompletedTerminal: preservingCompletedTerminal
                    )
                }
            )
        }
        let helper: PluginHelperProcess
        var storageGeneration: UInt64?
        do {
            if let registry {
                while true {
                    do {
                        let started = try registry.withCurrentPackage(package) {
                            let generation = (hostServiceBroker as? CapabilityCheckedHostServiceBroker)?
                                .storageGeneration(for: action.pluginID)
                            let started = try helpers.start(
                                lease,
                                control: control,
                                create: create,
                                allowLeaseReplacement: false
                            )
                            storageGeneration = generation
                            return started
                        }
                        lease = started.lease
                        helper = started.helper
                        break
                    } catch is PluginHelperPool.StartError {
                        lease = try helpers.acquire(pluginID: action.pluginID, control: control)
                    }
                }
            } else {
                storageGeneration = (hostServiceBroker as? CapabilityCheckedHostServiceBroker)?
                    .storageGeneration(for: action.pluginID)
                let started = try helpers.start(lease, control: control, create: create)
                lease = started.lease
                helper = started.helper
            }
        } catch let error as PluginRuntimeError {
            try fail(action: action, error: error)
        } catch {
            try fail(
                action: action,
                error: .protocolViolation("Plugin helper could not start")
            )
        }
        control.registerTermination(helpers.cancellation(for: lease))
        try preparation?.check()
        let terminal: PluginRuntimeTerminal
        do {
            try control.check()
            try helper.beginInvocation()
            try helper.input.write(contentsOf: requestData + Data([0x0A]))
            terminal = try exchange(
                connection: connection,
                control: control,
                package: package,
                action: action,
                hostServiceBroker: hostServiceBroker,
                helper: helper,
                delivery: delivery,
                storageGeneration: storageGeneration
            )
        } catch {
            let helperError = helper.invalidationError()
            helpers.terminate(lease)
            let runtimeError: PluginRuntimeError
            do {
                try control.check()
                runtimeError = helperError
                    ?? (error as? PluginRuntimeError)
                    ?? PluginRuntimeError.protocolViolation("Plugin exchange failed")
            } catch let controlError as PluginRuntimeError {
                runtimeError = controlError
            } catch {
                runtimeError = .protocolViolation("Plugin exchange failed")
            }
            try fail(action: action, error: runtimeError)
        }

        do {
            try control.check()
            try helper.checkForInvalidation()
        } catch let error as PluginRuntimeError {
            helpers.terminate(lease)
            try fail(action: action, error: error)
        } catch {
            helpers.terminate(lease)
            let runtimeError = PluginRuntimeError.protocolViolation(
                "Plugin Action completion could not be validated"
            )
            try fail(action: action, error: runtimeError)
        }
        switch terminal {
        case .succeeded(let result):
            return result
        case .failed(let failure):
            let runtimeError: PluginRuntimeError
            switch failure.category {
            case .timedOut:
                runtimeError = .timedOut
            case .scriptError:
                runtimeError = .scriptFailed(failure.message)
            case .invalidInvocation, .helperError:
                helpers.terminate(lease)
                runtimeError = .protocolViolation(failure.message)
            case .capabilityDenied:
                runtimeError = .capabilityDenied(failure.message)
            case .systemPermissionDenied:
                runtimeError = .systemPermissionDenied(failure.message)
            case .automationPermissionDenied:
                runtimeError = .automationPermissionDenied(failure.message)
            case .externalAppMissing:
                runtimeError = .externalAppMissing(failure.message)
            case .externalAppOperationUnsupported:
                runtimeError = .externalAppOperationUnsupported(failure.message)
            case .appScriptFailed, .externalAppNotRunning, .automationPermissionNeeded, .toolBusy, .packageNotFound, .sourceNotAllowed, .alreadyInstalled, .notOutdated, .taskNotFound, .taskFinished, .planChanged, .toolMissing, .toolTimedOut, .toolFailed, .outputTooLarge, .hostServiceFailed, .storageLimitExceeded:
                runtimeError = .hostServiceFailed(failure.message)
            case .insertionTargetChanged:
                runtimeError = .insertionTargetChanged(failure.message)
            }
            try fail(action: action, error: runtimeError)
        }
    }

    private func fail(action: ActionConfiguration, error: PluginRuntimeError) throws -> Never {
        PluginRuntimeDiagnostics.helperFailure(
            pluginID: action.pluginID,
            actionID: action.id,
            error: error
        )
        throw error
    }

    private func exchange(
        connection: PluginRuntimeConnection,
        control: ActionExecutionControl,
        package: PluginPackage,
        action: ActionConfiguration,
        hostServiceBroker: PluginHostServiceBroker?,
        helper: PluginHelperProcess,
        delivery: ViewEventDelivery,
        storageGeneration: UInt64?
    ) throws -> PluginRuntimeTerminal {
        while true {
            try control.check()
            let remaining = control.deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw PluginRuntimeError.timedOut }
            let frame = try helper.readFrame(timeout: remaining)

            switch try PluginRuntimeProtocol.decodeMessageType(frame) {
            case .hostServiceRequest:
                try control.check()
                let request = try PluginRuntimeProtocol.decodeHostServiceCall(frame)
                _ = try connection.acceptHostServiceCall(request)
                // Unknown, internal or unavailable IDs are refused with the
                // Host Service failure naming the operation.
                let resolved = try contracts.resolve(request, declaredBy: package.manifest)
                let response: PluginRuntimeHostServiceResponse
                do {
                    let resolvedRequest = try contracts.targetingInsertion(resolved.get(), declaredBy: package.manifest,
                                                                           answering: delivery)
                    guard let hostServiceBroker else {
                        throw PluginHostServiceError.unavailable(
                            "No Host Service broker is configured"
                        )
                    }
                    let result = try resolvedRequest.namingItsOperation {
                        if let broker = hostServiceBroker as? CapabilityCheckedHostServiceBroker {
                            return try broker.execute(request: resolvedRequest, for: package, action: action,
                                                      storageGeneration: storageGeneration, control: control)
                        }
                        return try hostServiceBroker.execute(request: resolvedRequest, for: package, action: action)
                    }
                    response = PluginRuntimeHostServiceResponse(
                        invocationID: request.invocationID,
                        actionID: request.actionID,
                        requestID: request.requestID,
                        outcome: .succeeded(result)
                    )
                } catch let error as PluginHostServiceError {
                    let optionalDenial: Bool
                    if case .capabilityDenied(let capability) = error,
                       package.manifest.optionalCapabilities.contains(capability),
                       package.manifest.declares(capability, for: action.commandID),
                       (try? resolved.get().service.requiredCapability) == capability {
                        optionalDenial = true
                    } else { optionalDenial = false }
                    response = PluginRuntimeHostServiceResponse(
                        invocationID: request.invocationID,
                        actionID: request.actionID,
                        requestID: request.requestID,
                        outcome: .failed(PluginRuntimeFailure(
                            category: error.runtimeFailureCategory,
                            message: error.localizedDescription, number: error.appScriptErrorNumber
                        )),
                        optionalCapabilityDenied: optionalDenial
                    )
                } catch {
                    response = PluginRuntimeHostServiceResponse(
                        invocationID: request.invocationID,
                        actionID: request.actionID,
                        requestID: request.requestID,
                        outcome: .failed(PluginRuntimeFailure(
                            category: .hostServiceFailed,
                            message: "Host Service provider failed"
                        ))
                    )
                }
                try control.check()
                let responseData = try connection.prepareHostServiceResponse(response)
                try helper.input.write(contentsOf: responseData + Data([0x0A]))
            case .terminal:
                let response = try PluginRuntimeProtocol.decodeResponse(frame)
                let terminal = try connection.acceptResponse(response)
                return terminal
            case .invocation, .hostServiceResponse, .shutdown:
                throw PluginRuntimeError.protocolViolation(
                    "Unexpected message from Plugin helper"
                )
            }
        }
    }

    private func safeScriptURL(path: String, packageRoot: URL) -> URL? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.contains("\\") else {
            return nil
        }
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.contains("."), !components.contains("..") else { return nil }
        let root = packageRoot.resolvingSymlinksInPath().standardizedFileURL
        let candidate = root
            .appendingPathComponent(trimmed)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        guard candidate.path == root.path || candidate.path.hasPrefix(root.path + "/") else {
            return nil
        }
        return candidate
    }


}

public typealias PluginRuntimeRequest = PluginRuntimeInvocation
public typealias PluginRuntimeResult = PluginRuntimeResponse
