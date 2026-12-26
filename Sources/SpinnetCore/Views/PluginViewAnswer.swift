import Foundation

public enum PluginViewEvent: Equatable, Hashable {
    case fieldChanged(field: String, values: JSONValue)
    case submitted(values: JSONValue)
    case actionChosen(String)
    case settingChanged(key: String, value: JSONValue)
    case settingsSwapped(first: String, second: String)
    case sectionDelivered(section: String, response: JSONValue)
    case operationFinished(id: String?, perform: String, outcome: HostOperationOutcome, viewClosed: Bool = false,
                           item: PluginPageItemSnapshot? = nil, items: [PluginPageItemSnapshot]? = nil)
    case pageFieldChanged(page: String, field: String, values: JSONValue)
    case pageSubmitted(page: String, field: String, values: JSONValue, selection: JSONValue)
    case pageActionChosen(page: String, action: String, values: JSONValue, selection: JSONValue)
    case itemAction(page: String, collection: String, action: String, item: PluginPageItemSnapshot, values: JSONValue,
                    items: [PluginPageItemSnapshot]? = nil)
    case selectionChanged(page: String, collection: String, items: [PluginPageItemSnapshot], values: JSONValue)
    case loadRange(page: String, collection: String, start: Int, count: Int)
    case called
    case sourceDelivered(page: String, source: String, sequence: Int, result: JSONValue?, failure: PluginRuntimeFailure?)

    public var isReviewedTaskGesture: Bool {
        switch self { case .itemAction, .pageActionChosen, .pageSubmitted: return true; default: return false }
    }

    public var coalesces: Bool {
        switch self {
        case .fieldChanged, .pageFieldChanged: return true
        default: return false
        }
    }

    func replaces(_ waiting: PluginViewEvent) -> Bool {
        if case .selectionChanged(let page, let collection, _, _) = self,
           case .selectionChanged(let waitingPage, let waitingCollection, _, _) = waiting {
            return page == waitingPage && collection == waitingCollection
        }
        if case .sourceDelivered(let page, let source, _, _, _) = self,
           case .sourceDelivered(let waitingPage, let waitingSource, _, _, _) = waiting {
            return page == waitingPage && source == waitingSource
        }
        guard case .loadRange(let page, let collection, _, _) = self,
              case .loadRange(let waitingPage, let waitingCollection, _, _) = waiting else { return false }
        return page == waitingPage && collection == waitingCollection
    }

    public var pageOrigin: (page: String, component: String)? {
        switch self {
        case .pageFieldChanged(let page, let field, _), .pageSubmitted(let page, let field, _, _): return (page, field)
        case .pageActionChosen(let page, let action, _, _): return (page, action)
        case .itemAction(let page, let collection, _, _, _, _), .loadRange(let page, let collection, _, _),
             .selectionChanged(let page, let collection, _, _):
            return (page, collection)
        default: return nil
        }
    }

    public var typeName: String {
        if case .object(let members) = json, case .string(let type)? = members["type"] { return type }
        return "an event"
    }

    public var isGesture: Bool {
        switch self {
        case .submitted, .actionChosen, .pageSubmitted, .pageActionChosen, .itemAction, .called: return true
        case .fieldChanged, .settingChanged, .settingsSwapped, .sectionDelivered, .operationFinished, .pageFieldChanged,
             .loadRange, .sourceDelivered, .selectionChanged:
            return false
        }
    }

    public var isCausedByUser: Bool {
        switch self {
        case .submitted, .actionChosen, .pageSubmitted, .pageActionChosen, .itemAction, .called,
             .fieldChanged, .pageFieldChanged, .settingChanged, .settingsSwapped, .selectionChanged:
            return true
        case .sectionDelivered, .operationFinished, .loadRange, .sourceDelivered:
            return false
        }
    }

    public var json: JSONValue {
        switch self {
        case .fieldChanged(let field, let values):
            return .object(["type": .string("field_changed"), "field": .string(field), "values": values])
        case .submitted(let values):
            return .object(["type": .string("submitted"), "values": values])
        case .actionChosen(let action):
            return .object(["type": .string("action_chosen"), "action": .string(action)])
        case .settingChanged(let key, let value):
            return .object(["type": .string("setting_changed"), "key": .string(key), "value": value])
        case .settingsSwapped(let first, let second):
            return .object(["type": .string("settings_swapped"), "keys": .array([.string(first), .string(second)])])
        case .sectionDelivered(let section, let response):
            return .object(["type": .string("section_delivered"), "section": .string(section),
                            "response": response])
        case .operationFinished(let id, let perform, let outcome, let viewClosed, let item, let items):
            var members: [String: JSONValue] = ["type": .string("operation_finished"), "perform": .string(perform),
                                                "outcome": .string(outcome.name)]
            if let id { members["operation"] = .string(id) }
            if let reason = outcome.reason { members["reason"] = .string(reason.rawValue) }
            if viewClosed { members["view_closed"] = .bool(true) }
            if let item { members["item"] = item.json }
            if let items { members["items"] = .array(items.map(\.json)) }
            return .object(members)
        case .pageFieldChanged(let page, let field, let values):
            return .object(["type": .string("field_changed"), "page": .string(page), "field": .string(field), "values": values])
        case .pageSubmitted(let page, let field, let values, let selection):
            return .object(["type": .string("submitted"), "page": .string(page), "field": .string(field), "values": values,
                            "selection": selection])
        case .pageActionChosen(let page, let action, let values, let selection):
            return .object(["type": .string("action_chosen"), "page": .string(page), "action": .string(action),
                            "values": values, "selection": selection])
        case .itemAction(let page, let collection, let action, let item, let values, let items):
            var members: [String: JSONValue] = ["type": .string("item_action"), "page": .string(page),
                                                "collection": .string(collection), "action": .string(action),
                                                "item": item.json, "values": values]
            if let items { members["items"] = .array(items.map(\.json)) }
            return .object(members)
        case .selectionChanged(let page, let collection, let items, let values):
            return .object(["type": .string("selection_changed"), "page": .string(page), "collection": .string(collection),
                            "items": .array(items.map(\.json)), "values": values])
        case .loadRange(let page, let collection, let start, let count):
            return .object(["type": .string("load_range"), "page": .string(page), "collection": .string(collection),
                            "start": .number(Double(start)), "count": .number(Double(count))])
        case .sourceDelivered(let page, let source, let sequence, let result, let failure):
            var fields: [String: JSONValue] = ["type": .string("source_delivered"), "page": .string(page), "source": .string(source), "sequence": .number(Double(sequence))]
            if let result { fields["result"] = result }
            if let failure { fields["failure"] = .object(["category": .string(failure.category.rawValue), "message": .string(failure.message)]) }
            return .object(fields)
        case .called:
            return .object(["type": .string("called")])
        }
    }
}

public struct ViewEventDelivery: Equatable, Hashable {
    public let event: PluginViewEvent?
    public let state: JSONValue
    /// Stays in the Host: the script never sees it.
    public let insertionTarget: InsertionTargetCapture

    public init(event: PluginViewEvent?, state: JSONValue, insertionTarget: InsertionTargetCapture = .notShown) {
        self.event = event
        self.state = state
        self.insertionTarget = insertionTarget
    }

    public var answersGesture: Bool { event?.isGesture ?? true }

    public var answersUser: Bool { event?.isCausedByUser ?? true }

    public static let actionStart = ViewEventDelivery(event: nil, state: .null)
}

public struct PluginScriptAnswer: Equatable {
    public let view: JSONValue?
    public let page: PluginPage?
    public let pageJSON: JSONValue?
    public let state: JSONValue
    public let close: Bool
    public let toast: String?
    public let operation: RequestedHostOperation?

    public init(view: JSONValue? = nil, state: JSONValue = .null, close: Bool = false, toast: String? = nil,
                operation: RequestedHostOperation? = nil, page: PluginPage? = nil, pageJSON: JSONValue? = nil) {
        self.view = view
        self.page = page
        self.pageJSON = pageJSON
        self.state = state
        self.close = close
        self.toast = toast
        self.operation = operation
    }

    public init(parsing value: JSONValue) throws {
        try self.init(parsing: value, permits: { PluginInterfaceContracts.host.members.contains($0) })
    }

    public init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool) throws {
        guard case .object(let members) = value else {
            guard value == .null else { throw Self.violation("must be an object or null") }
            self.init()
            return
        }
        let allowsOperation = permits(HostOperationsContract.answerOperation)
        let allowsPage = permits(CollectionsContract.answerPage)
        let unknown = Set(members.keys).subtracting(["view", "state", "close", "toast"] + (allowsOperation ? ["operation"] : [])
                                                    + (allowsPage ? ["page"] : []))
        guard unknown.isEmpty else {
            throw Self.violation("has unknown member \(unknown.sorted().joined(separator: ", "))")
        }
        let operation = try members["operation"].map { try RequestedHostOperation(parsing: $0, permits: permits) }
        var toast: String?
        switch members["toast"] {
        case nil:
            break
        case .string(let text) where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            toast = text
        default:
            throw Self.violation("has a toast that is not a non-empty string")
        }
        switch members["close"] {
        case nil:
            break
        case .bool(true):
            guard members["view"] == nil, members["page"] == nil, members["state"] == nil else {
                throw Self.violation("closes the view and describes one")
            }
            guard operation == nil else {
                throw Self.violation("closes the view and requests an operation; an operation closes it with closes_view")
            }
            self.init(close: true, toast: toast)
            return
        default:
            throw Self.violation("has a close that is not true")
        }
        if let pageJSON = members["page"] {
            guard members["view"] == nil else { throw Self.violation("describes both a view and a page") }
            let state = members["state"] ?? .null
            try Self.checkBudgets(description: pageJSON, named: "page", state: state)
            let page = try PluginPage(parsing: pageJSON, permits: permits)
            self.init(state: state, toast: toast, operation: operation, page: page, pageJSON: pageJSON)
            return
        }
        guard let view = members["view"] else {
            guard members["state"] == nil else { throw Self.violation("has a state but no view") }
            self.init(toast: toast, operation: operation)
            return
        }
        guard case .object = view else { throw Self.violation("has a view that is not an object") }
        let state = members["state"] ?? .null
        try Self.checkBudgets(description: view, named: "view", state: state)
        self.init(view: view, state: state, toast: toast, operation: operation)
    }

    private static func checkBudgets(description: JSONValue, named noun: String, state: JSONValue) throws {
        guard encodedSize(of: description) <= ScriptedActionBudgets.viewDescriptionBytes else {
            throw violation("describes a \(noun) larger than 256 KiB")
        }
        guard encodedSize(of: state) <= ScriptedActionBudgets.viewStateBytes else {
            throw violation("returns a state larger than 64 KiB")
        }
    }

    public var description: JSONValue? { pageJSON ?? view }

    /// Only an answer to a gesture may request an operation, so a script cannot
    /// loop by answering its result with a request.
    public init(parsing value: JSONValue, answering event: PluginViewEvent?,
                permits: (PluginInterfaceMember) -> Bool) throws {
        try self.init(parsing: value, permits: permits)
        let catalogRefresh = HomebrewCatalogRefresh.isRefresh(operation) && permits(HomebrewCatalogRefresh.member)
        if catalogRefresh && !HomebrewCatalogRefresh.permitsStart(event) { throw Self.violation("starts a catalog refresh from a background event") }
        if operation?.perform == ReviewedToolTasksAddition.id, !catalogRefresh, event?.isReviewedTaskGesture != true {
            throw Self.violation("starts a reviewed Task without a choice in a Plugin Page")
        }
        if operation != nil, !catalogRefresh, let event, !event.isGesture {
            throw Self.violation("to \(event.typeName) requests an operation; only an answer to a gesture may")
        }
    }

    /// The UTF-8 size of the value's JSON as a helper message carries it,
    /// slashes unescaped, which is how the budgets count.
    public static func encodedSize(of value: JSONValue) -> Int {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value).count) ?? Int.max
    }

    private static func violation(_ problem: String) -> PluginRuntimeError {
        .protocolViolation("The script's answer " + problem)
    }
}

