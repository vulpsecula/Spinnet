import Foundation

/// One user interaction in a Plugin View, delivered to the Command script
/// that presented the view as its `event` global (ADR 0010). Its JSON form is
/// what the script reads; `type` names the kind.
public enum PluginViewEvent: Equatable, Hashable {
    /// The user edited `field`. `values` holds every field of the form as it
    /// now stands, so coalescing pending changes to the latest loses nothing.
    case fieldChanged(field: String, values: JSONValue)
    /// The user submitted the form with `values`.
    case submitted(values: JSONValue)
    /// The user chose the view's action with this ID.
    case actionChosen(String)
    /// The user changed one of the Plugin's own settings in the view. The
    /// Host has already stored it as Plugin Settings.
    case settingChanged(key: String, value: JSONValue)
    /// The user swapped two of the Plugin's own `choice` settings with the
    /// swap button between their controls. The Host has already stored both.
    case settingsSwapped(first: String, second: String)
    /// A Host-Fetched Section in `deliver` mode received its answer.
    case sectionDelivered(section: String, response: JSONValue)
    /// A Requested Host Operation that asked to `notify` reached its
    /// outcome. `id` is the Plugin's
    /// own label for it, `perform` its catalogue ID. `viewClosed` marks one
    /// delivered after its view closed, to a viewless invocation
    /// (`host_operations` r2); `item` is the item a Host-performed item
    /// action acted on, as shown then (`collections` r3).
    /// `items` is every item a multiple collection's selection held (ADR 0025).
    case operationFinished(id: String?, perform: String, outcome: HostOperationOutcome, viewClosed: Bool = false,
                           item: PluginPageItemSnapshot? = nil, items: [PluginPageItemSnapshot]? = nil)
    /// the user changed `field` of `page`.
    /// `values` holds every input of the page as committed text, never text
    /// an input method is still composing.
    case pageFieldChanged(page: String, field: String, values: JSONValue)
    /// Return in a page's `text_field` that searches no collection.
    /// `selection` maps the page's collection, if any, to its selected item.
    case pageSubmitted(page: String, field: String, values: JSONValue, selection: JSONValue)
    /// The user chose a page button that delivers an event.
    case pageActionChosen(page: String, action: String, values: JSONValue, selection: JSONValue)
    /// The user performed an item action that delivers an event: the default
    /// one by Return or double-click, any one from the item's context menu.
    /// In a multiple collection (ADR 0025) `items` holds every selected
    /// item as shown, in Collection order, and `item` the one the gesture
    /// started on; a single collection's carries no `items`.
    case itemAction(page: String, collection: String, action: String, item: PluginPageItemSnapshot, values: JSONValue,
                    items: [PluginPageItemSnapshot]? = nil)
    /// The user's selection in a Collection that declares
    /// `selection_events` settled somewhere new (ADR 0025): `items` is every
    /// selected item as shown, in Collection order. The Host sends it only
    /// for the user's own changes, once the selection has been stable for
    /// `ScriptedActionBudgets.selectionChangeSettle`. It is not a gesture.
    case selectionChanged(page: String, collection: String, items: [PluginPageItemSnapshot], values: JSONValue)
    /// The Host needs the items at
    /// positions `start..<start + count` of a windowed collection, because
    /// they are on screen or about to be. A newer request for the same
    /// collection replaces one still waiting.
    case loadRange(page: String, collection: String, start: Int, count: Int)
    /// the user called one of the
    /// Plugin's Actions while its View Session was open. It carries nothing:
    /// the invocation's input is the called Action's and its state the
    /// session's last good state. It names no page, so no page change drops
    /// it.
    case called
    /// A bounded Host-run source result, never a user gesture.
    case sourceDelivered(page: String, source: String, sequence: Int, result: JSONValue?, failure: PluginRuntimeFailure?)

    public var isReviewedTaskGesture: Bool {
        switch self { case .itemAction, .pageActionChosen, .pageSubmitted: return true; default: return false }
    }

    /// A field change waits out the debounce and gives way to a later one;
    /// every other event is delivered, in order.
    public var coalesces: Bool {
        switch self {
        case .fieldChanged, .pageFieldChanged: return true
        default: return false
        }
    }

    /// A `load_range` still waiting gives way to a newer one for the same
    /// collection, without a debounce: the Host asks only for what the user
    /// is looking at now.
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

    /// The page an event of a page was made in and the component it came
    /// from, which must both still be on screen, unchanged in kind and not
    /// reset, when it is dispatched. `action_chosen` names its button, which
    /// the session resolves to the `actions` component holding it.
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

    /// The `type` the script reads.
    public var typeName: String {
        if case .object(let members) = json, case .string(let type)? = members["type"] { return type }
        return "an event"
    }

    /// A user gesture that may lead to an operation (ADR 0018): submitting
    /// a form or choosing an action. The Action's start, which has no event,
    /// is one too, and so is an explicit call into the session. Typing, setting changes, deliveries and results are not,
    /// so they never cause an effect by themselves.
    public var isGesture: Bool {
        switch self {
        case .submitted, .actionChosen, .pageSubmitted, .pageActionChosen, .itemAction, .called: return true
        case .fieldChanged, .settingChanged, .settingsSwapped, .sectionDelivered, .operationFinished, .pageFieldChanged,
             .loadRange, .sourceDelivered, .selectionChanged:
            return false
        }
    }

    /// Whether the user did something for this event to be sent: a gesture,
    /// typing, selecting, or changing a setting. What the Host delivers by
    /// itself is not, so the view the user left open cannot use it to read or
    /// act on what they do elsewhere.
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

/// What an invocation hands a script besides its input: the View Event it
/// answers and the state the script returned with its last view. When the
/// Action starts, both are null.
public struct ViewEventDelivery: Equatable, Hashable {
    public let event: PluginViewEvent?
    public let state: JSONValue
    /// What the Host showed as where text would go when the user made the
    /// gesture this invocation answers. It stays in the Host: a
    /// synchronous `selection.replace` of a Plugin declaring
    /// `host_operations` is compared with it, and the script never sees it.
    public let insertionTarget: InsertionTargetCapture

    public init(event: PluginViewEvent?, state: JSONValue, insertionTarget: InsertionTargetCapture = .notShown) {
        self.event = event
        self.state = state
        self.insertionTarget = insertionTarget
    }

    /// Whether the invocation answers a gesture: the Action's start or a
    /// gesture event.
    public var answersGesture: Bool { event?.isGesture ?? true }

    /// Whether the invocation answers something the user did: the Action's
    /// start or an event they caused.
    public var answersUser: Bool { event?.isCausedByUser ?? true }

    /// The Action's own invocation, before any view exists.
    public static let actionStart = ViewEventDelivery(event: nil, state: .null)
}

/// A script's answer, read from the value it evaluated to: `{view, state}` to
/// show or update its Plugin View, `{close: true}` to close it, or `null` when
/// it has nothing to show. Any of them may add `toast`.
///
/// Anything else breaks the Documented Plugin Interface, and reading it
/// throws `PluginRuntimeError.protocolViolation`, which ends a View Session.
/// The view is opaque here beyond being an object; the renderer reads it.
public struct PluginScriptAnswer: Equatable {
    public let view: JSONValue?
    /// The page the answer describes instead of a view, under Candidate
    /// Contract `collections`, already read as the Host draws it.
    public let page: PluginPage?
    /// The page as the script wrote it.
    public let pageJSON: JSONValue?
    /// The state the Host keeps for the next View Event. Only an answer with
    /// a view sets it; `null` otherwise.
    public let state: JSONValue
    public let close: Bool
    public let toast: String?
    /// The Requested Host Operation the answer carries, under Candidate
    /// Contract `host_operations`; it commits with the rest of the answer.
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

    /// Reads a form/detail answer.
    public init(parsing value: JSONValue) throws {
        try self.init(parsing: value, permits: { PluginInterfaceContracts.host.members.contains($0) })
    }

    /// Reads an answer against offered Host members. An operation may accompany
    /// a view or toast, but never close. A page and form/detail view are mutually
    /// exclusive. The View Session checks whether this answers a gesture.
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

    /// A view or page counts against the 256 KiB description budget and its
    /// state against 64 KiB.
    private static func checkBudgets(description: JSONValue, named noun: String, state: JSONValue) throws {
        guard encodedSize(of: description) <= ScriptedActionBudgets.viewDescriptionBytes else {
            throw violation("describes a \(noun) larger than 256 KiB")
        }
        guard encodedSize(of: state) <= ScriptedActionBudgets.viewStateBytes else {
            throw violation("returns a state larger than 64 KiB")
        }
    }

    /// The description to show: the page's JSON or the view.
    public var description: JSONValue? { pageJSON ?? view }

    /// Reads an answer to `event`, or to the Action's start when it is nil,
    /// as a View Session reads it: only an answer to a gesture may request an
    /// operation, so typing, deliveries and results never cause an effect,
    /// and a script cannot loop by answering its result with a request.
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

