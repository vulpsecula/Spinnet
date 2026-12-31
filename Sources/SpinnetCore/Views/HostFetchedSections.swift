import Foundation

public enum HostFetchedSectionBudgets {
    public static let maximumSections = 8

    public static let maximumPointerLength = 512

    public static let maximumMessageLength = 512
}

public enum HostFetchedSectionState: Equatable {
    case loading
    /// The answer the Host extracted in `show` mode. It comes from a remote
    /// service, so it is shown as plain text.
    case text(String)
    case delivered(String)
    case failed(String)

    public static func failure(_ error: Error) -> HostFetchedSectionState {
        .failed(FetchedAnswer.message(for: error))
    }

    public static let overLimit = HostFetchedSectionState.failed(
        "A view fetches at most \(HostFetchedSectionBudgets.maximumSections) sections")
}

/// Every call arrives on the main thread, and `onChange` must be called there
/// too.
public protocol HostFetchedSectionProvider: AnyObject {
    var onChange: ((_ session: PluginViewSession, _ sectionID: String) -> Void)? { get set }

    func sectionsPresented(_ sections: [PluginViewSection], in session: PluginViewSession)

    func state(ofSection id: String, in session: PluginViewSession) -> HostFetchedSectionState

    func sessionEnded(_ session: PluginViewSession)
}

public struct HostFetchedSection: Equatable {
    public let id: String
    public let fetch: JSONValue
    public let text: String?

    public init(id: String, fetch: JSONValue, text: String? = nil) {
        self.id = id
        self.fetch = fetch
        self.text = text
    }

    public init?(detailSection value: JSONValue) {
        guard case .object(let members) = value, case .string(let id)? = members["id"],
              let fetch = members["fetch"] else { return nil }
        var text: String?
        if case .string(let given)? = members["text"] { text = given }
        self.init(id: id, fetch: fetch, text: text)
    }
}

public struct HostFetchedRequest: Equatable {
    public enum Mode: String, Equatable {
        case show
        case deliver
    }

    public let request: JSONValue
    public let mode: Mode
    let answer: FetchedAnswer?
    public let isCacheable: Bool

    public init(parsing value: JSONValue) throws {
        guard case .object(let fields) = value,
              Set(fields.keys).isSubset(of: ["request", "mode", "pointer", "error_pointer", "status_messages", "cache"]) else {
            throw Self.violation("fetch expects request, mode, and for show a pointer, error_pointer, status_messages, and cache")
        }
        guard let request = fields["request"] else { throw Self.violation("fetch has no request") }
        try Self.checkShape(of: request)
        self.request = request
        guard case .string(let modeName)? = fields["mode"], let mode = Mode(rawValue: modeName) else {
            throw Self.violation("fetch mode must be show or deliver")
        }
        self.mode = mode
        switch fields["cache"] {
        case nil: isCacheable = false
        case .bool(let cacheable)?: isCacheable = cacheable
        default: throw Self.violation("fetch cache is true or false")
        }
        switch mode {
        case .deliver:
            guard fields["pointer"] == nil, fields["error_pointer"] == nil, fields["status_messages"] == nil else {
                throw Self.violation("A deliver section's fetch has no pointer, error_pointer, or status_messages: the Plugin reads the response itself")
            }
            answer = nil
        case .show:
            guard let pointer = fields["pointer"] else {
                throw Self.violation("A show section's fetch needs a pointer to its answer")
            }
            answer = FetchedAnswer(
                pointer: try Self.pointer(pointer, name: "pointer"),
                errorPointer: try fields["error_pointer"].map { try Self.pointer($0, name: "error_pointer") },
                statusMessages: try Self.statusMessages(fields["status_messages"])
            )
        }
    }

    func shownState(for response: JSONValue) -> HostFetchedSectionState {
        answer?.state(for: response) ?? .failed(FetchedAnswer.unexpected)
    }

    public func state(afterSending result: Result<JSONValue, Error>) -> HostFetchedSectionState {
        switch (result, mode) {
        case (.failure(let error), _): return .failure(error)
        case (.success(let response), .show): return shownState(for: response)
        case (.success, .deliver): return .loading
        }
    }

    private static func checkShape(of request: JSONValue) throws {
        let problem = "fetch request expects method GET or POST, a url, and optional headers, body, and credential_uses"
        guard case .object(let fields) = request,
              Set(fields.keys).isSubset(of: ["method", "url", "headers", "body", "credential_uses"]),
              case .string(let method)? = fields["method"], HTTPSRequestBudgets.methods.contains(method),
              case .string? = fields["url"] else { throw violation(problem) }
        if let headers = fields["headers"] {
            guard case .object(let values) = headers, values.values.allSatisfy({
                if case .string = $0 { return true }
                return false
            }) else { throw violation(problem) }
        }
        if let body = fields["body"], case .string = body {} else if fields["body"] != nil { throw violation(problem) }
        if let uses = fields["credential_uses"] {
            guard case .array(let declared) = uses, declared.count <= HTTPSRequestBudgets.maximumCredentialUses,
                  declared.allSatisfy({
                      if case .object(let use) = $0, case .string? = use["reference"] { return true }
                      return false
                  }) else { throw violation(problem) }
        }
    }

    private static func pointer(_ value: JSONValue, name: String) throws -> String {
        guard case .string(let text) = value, text.hasPrefix("/"),
              text.count <= HostFetchedSectionBudgets.maximumPointerLength else {
            throw violation("fetch \(name) must be a JSON pointer such as /data/0/text")
        }
        return text
    }

    private static func statusMessages(_ value: JSONValue?) throws -> [Int: String] {
        guard let value else { return [:] }
        let problem = violation("fetch status_messages maps a status to a message")
        guard case .object(let messages) = value else { throw problem }
        var statusMessages: [Int: String] = [:]
        for (status, message) in messages {
            guard let code = Int(status), (100...599).contains(code), String(code) == status,
                  case .string(let text) = message, !text.isEmpty,
                  text.count <= HostFetchedSectionBudgets.maximumMessageLength else { throw problem }
            statusMessages[code] = text
        }
        return statusMessages
    }

    private static func violation(_ problem: String) -> PluginRuntimeError { .protocolViolation(problem) }
}

struct FetchedAnswer: Equatable {
    let pointer: String
    let errorPointer: String?
    let statusMessages: [Int: String]

    static let unexpected = "The service sent an unexpected response"

    func state(for response: JSONValue) -> HostFetchedSectionState {
        guard case .object(let fields) = response, case .number(let code)? = fields["status"],
              case .string(let body)? = fields["body"] else { return .failed(Self.unexpected) }
        let status = Int(code)
        let document = try? JSONDecoder().decode(JSONValue.self, from: Data(body.utf8))
        guard (200..<300).contains(status) else {
            if let message = statusMessages[status] { return .failed(message) }
            if let errorPointer, case .string(let message)? = document?.value(atPointer: errorPointer) {
                let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return .failed(String(trimmed.prefix(HostFetchedSectionBudgets.maximumMessageLength))) }
            }
            return .failed("The service answered \(status)")
        }
        guard case .string(let answer)? = document?.value(atPointer: pointer) else { return .failed(Self.unexpected) }
        return .text(answer.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func message(for error: Error) -> String {
        switch error {
        case PluginHostServiceError.capabilityDenied(.contactHTTPS), PluginHostServiceError.capabilityScopeDenied(.contactHTTPS):
            return "Network access is not granted to this Plugin"
        case PluginHostServiceError.systemPermissionDenied(let permission):
            return "\(permission.title) is not granted"
        case let error as PluginHostServiceError:
            switch error {
            case .externalAppMissing(let message), .externalAppOperationUnsupported(let message),
                 .invalidInput(let message), .unavailable(let message), .failed(let message),
                 .storageLimitExceeded(let message), .pathNotFound(let message), .toolReadFailed(let message):
                return message
            case .capabilityDenied, .capabilityScopeDenied, .systemPermissionDenied, .automationPermissionDenied, .insertion, .tool, .appScriptAvailability, .appScriptFailed:
                return error.description
            }
        case PluginRuntimeError.protocolViolation(let message):
            return message
        default:
            return "The request failed"
        }
    }
}

public final class HostFetchedSections {
    public final class Cancellation {
        private let lock = NSLock()
        private var cancelled = false
        private var handlers: [Int: () -> Void] = [:]
        private var nextHandler = 0

        public init() {}

        public var isCancelled: Bool { lock.withLock { cancelled } }

        public func cancel() {
            let waiting = lock.withLock { () -> [() -> Void] in
                guard !cancelled else { return [] }
                cancelled = true
                defer { handlers.removeAll() }
                return Array(handlers.values)
            }
            for handler in waiting { handler() }
        }

        /// Calls `handler` once, on the cancelling thread, when this is
        /// cancelled, or at once if it already is. The returned closure
        /// forgets `handler` when the work it would stop has finished.
        public func onCancel(_ handler: @escaping () -> Void) -> () -> Void {
            let registered = lock.withLock { () -> Int? in
                guard !cancelled else { return nil }
                nextHandler += 1
                handlers[nextHandler] = handler
                return nextHandler
            }
            guard let registered else {
                handler()
                return {}
            }
            return { [weak self] in
                guard let self else { return }
                _ = self.lock.withLock { self.handlers.removeValue(forKey: registered) }
            }
        }
    }

    public typealias Send = (ActionConfiguration, HostFetchedRequest, Cancellation) throws -> JSONValue

    enum Delivery {
        case answered
        case failed(String)
        case abandoned
    }

    private enum Phase {
        case sending
        case finished(HostFetchedSectionState)
        case undelivered(JSONValue)
        case delivering(JSONValue)
        case delivered
    }

    private final class Record {
        let token: Int
        let fetch: JSONValue
        let request: HostFetchedRequest?
        let cancellation = Cancellation()
        var phase: Phase
        var text: String?
        var isOverLimit = false

        init(token: Int, fetch: JSONValue, request: HostFetchedRequest?, phase: Phase, text: String?) {
            self.token = token
            self.fetch = fetch
            self.request = request
            self.phase = phase
            self.text = text
        }

        var state: HostFetchedSectionState {
            switch phase {
            case .sending, .undelivered, .delivering: return .loading
            case .finished(let state): return state
            case .delivered: return text.map(HostFetchedSectionState.delivered) ?? .failed(HostFetchedSections.noText)
            }
        }
    }

    static let noText = "The Plugin gave this section no text"

    private let send: Send
    private let schedule: PluginViewSession.Schedule
    private let background: (@escaping () -> Void) -> Void
    private let executor: (@escaping () -> Void) -> Void
    weak var sessions: PluginViewSessions?
    private var records: [PluginID: [String: Record]] = [:]
    private var shown: [PluginID: [String: HostFetchedSectionState]] = [:]
    private var nextToken = 0
    private var observers: [UUID: (PluginID) -> Void] = [:]
    public var onChange: ((_ session: PluginViewSession, _ sectionID: String) -> Void)?

    public init(send: @escaping Send, schedule: @escaping PluginViewSession.Schedule,
                background: @escaping (@escaping () -> Void) -> Void = {
                    DispatchQueue.global(qos: .userInitiated).async(execute: $0)
                },
                executor: @escaping (@escaping () -> Void) -> Void) {
        self.send = send
        self.schedule = schedule
        self.background = background
        self.executor = executor
    }

    public func observeChanges(_ observer: @escaping (PluginID) -> Void) -> UUID {
        let token = UUID()
        observers[token] = observer
        return token
    }

    public func removeChangeObserver(_ token: UUID) {
        observers.removeValue(forKey: token)
    }

    public func states(for pluginID: PluginID) -> [String: HostFetchedSectionState] {
        (records[pluginID] ?? [:]).mapValues(\.state)
    }

    public func state(ofSection id: String, for pluginID: PluginID) -> HostFetchedSectionState? {
        records[pluginID]?[id]?.state
    }

    public func present(_ sections: [HostFetchedSection], for pluginID: PluginID) {
        guard let session = sessions?.session(for: pluginID), !session.isEnded else { return }
        var previous = records[pluginID] ?? [:]
        var current: [String: Record] = [:]
        var fresh: [(String, Record)] = []
        for section in sections where current[section.id] == nil {
            // A section refused for the limit is tried again in a view
            // that has room for it.
            if let kept = previous.removeValue(forKey: section.id), kept.fetch == section.fetch, !kept.isOverLimit {
                kept.text = section.text
                current[section.id] = kept
                continue
            }
            let record: Record
            if current.count >= HostFetchedSectionBudgets.maximumSections {
                record = makeRecord(section, request: nil, phase: .finished(.overLimit))
                record.isOverLimit = true
            } else {
                do {
                    record = makeRecord(section, request: try HostFetchedRequest(parsing: section.fetch), phase: .sending)
                    fresh.append((section.id, record))
                } catch {
                    record = makeRecord(section, request: nil, phase: .finished(.failed(FetchedAnswer.message(for: error))))
                }
            }
            current[section.id] = record
        }
        for dropped in previous.values { dropped.cancellation.cancel() }
        records[pluginID] = current
        // Everything is recorded before anything is sent or delivered, so a
        // result or a delivery that comes back at once finds its section.
        for (id, record) in fresh { start(record, id: id, of: pluginID, as: session.action) }
        for (id, record) in current {
            if case .undelivered(let response) = record.phase { deliver(response, to: id, of: pluginID, record: record) }
        }
        notifyIfChanged(pluginID)
    }

    public func end(pluginID: PluginID) {
        guard let ended = records.removeValue(forKey: pluginID) else { return }
        for record in ended.values { record.cancellation.cancel() }
        notifyIfChanged(pluginID)
    }

    func delivery(of id: String, response: JSONValue, for pluginID: PluginID, _ outcome: Delivery) {
        guard let record = records[pluginID]?[id], case .delivering(let delivered) = record.phase,
              delivered == response else { return }
        switch outcome {
        case .answered: record.phase = .delivered
        case .failed(let message): record.phase = .finished(.failed(message))
        case .abandoned: record.phase = .undelivered(response)
        }
        notifyIfChanged(pluginID)
    }

    private func makeRecord(_ section: HostFetchedSection, request: HostFetchedRequest?, phase: Phase) -> Record {
        nextToken += 1
        return Record(token: nextToken, fetch: section.fetch, request: request, phase: phase, text: section.text)
    }

    private func start(_ record: Record, id: String, of pluginID: PluginID, as action: ActionConfiguration) {
        guard let request = record.request else { return }
        let token = record.token
        schedule(ScriptedActionBudgets.hostFetchedSectionDeadline) { [weak self] in
            self?.expire(id, of: pluginID, token: token)
        }
        let cancellation = record.cancellation
        background { [weak self, send, executor] in
            guard self != nil, !cancellation.isCancelled else { return }
            let result = Result { try send(action, request, cancellation) }
            executor { [weak self] in self?.receive(result, for: id, of: pluginID, token: token) }
        }
    }

    private func sending(_ id: String, of pluginID: PluginID, token: Int) -> Record? {
        guard let record = records[pluginID]?[id], record.token == token, case .sending = record.phase else { return nil }
        return record
    }

    private func expire(_ id: String, of pluginID: PluginID, token: Int) {
        guard let record = sending(id, of: pluginID, token: token) else { return }
        record.cancellation.cancel()
        record.phase = .finished(.failed("The request timed out"))
        notifyIfChanged(pluginID)
    }

    private func receive(_ result: Result<JSONValue, Error>, for id: String, of pluginID: PluginID, token: Int) {
        guard let record = sending(id, of: pluginID, token: token), let request = record.request else { return }
        switch (result, request.mode) {
        case (.success(let response), .deliver):
            deliver(response, to: id, of: pluginID, record: record)
        default:
            record.phase = .finished(request.state(afterSending: result))
        }
        notifyIfChanged(pluginID)
    }

    private func deliver(_ response: JSONValue, to id: String, of pluginID: PluginID, record: Record) {
        record.phase = .delivering(response)
        sessions?.session(for: pluginID)?.send(.sectionDelivered(section: id, response: response))
    }

    private func notifyIfChanged(_ pluginID: PluginID) {
        let states = states(for: pluginID)
        let previous = shown[pluginID] ?? [:]
        guard previous != states else { return }
        shown[pluginID] = states.isEmpty ? nil : states
        if let onChange, let session = sessions?.session(for: pluginID), !session.isEnded {
            for id in Set(previous.keys).union(states.keys).sorted() where previous[id] != states[id] {
                onChange(session, id)
            }
        }
        for observer in Array(observers.values) { observer(pluginID) }
    }
}

extension HostFetchedSections: HostFetchedSectionProvider {
    public func sectionsPresented(_ sections: [PluginViewSection], in session: PluginViewSession) {
        present(sections.compactMap { section in
            section.fetch.map { HostFetchedSection(id: section.id, fetch: $0, text: section.text) }
        }, for: session.pluginID)
    }

    public func state(ofSection id: String, in session: PluginViewSession) -> HostFetchedSectionState {
        state(ofSection: id, for: session.pluginID) ?? .loading
    }

    public func sessionEnded(_ session: PluginViewSession) {
        end(pluginID: session.pluginID)
    }
}

public extension JSONValue {
    func value(atPointer pointer: String) -> JSONValue? {
        guard !pointer.isEmpty else { return self }
        guard pointer.hasPrefix("/") else { return nil }
        var current = self
        for token in pointer.dropFirst().split(separator: "/", omittingEmptySubsequences: false) {
            let key = token.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
            switch current {
            case .object(let members):
                guard let next = members[key] else { return nil }
                current = next
            case .array(let items):
                guard let index = Int(key), String(index) == key, items.indices.contains(index) else { return nil }
                current = items[index]
            default:
                return nil
            }
        }
        return current
    }
}
