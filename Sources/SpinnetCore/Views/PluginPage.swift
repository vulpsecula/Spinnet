import Foundation

/// Identified pages and collections whose immediate state the Host retains
/// across answers. Their public actions use catalogue IDs.
public enum CollectionsContract {
    /// An answer may carry `page` in place of a form/detail `view`.
    public static let answerPage = PluginInterfaceMember.behaviour("answer_page")

    /// An explicit call of one of the Plugin's Actions while its View
    /// Session is open is queued into the session as `called`.
    public static let repeatedCallsIntoSession = PluginInterfaceMember.behaviour("repeated_calls_into_session")

    /// A collection may give its `total` and a slice of its items; the Host
    /// keeps only a window of them around what the user sees and asks for
    /// the rest with `load_range`.
    public static let collectionWindow = PluginInterfaceMember.behaviour("collection_window")
    /// An item action may toggle a mark items carry, which its context menu
    /// entry shows checked.
    public static let toggleItemActions = PluginInterfaceMember.behaviour("toggle_item_actions")
    /// A page or item action the Host performs may ask to `notify`, and its
    /// outcome reaches the Plugin as `operation_finished`.
    public static let performedActionOutcomes = PluginInterfaceMember.behaviour("performed_action_outcomes")
    /// The range request.
    public static let loadRange = PluginInterfaceMember.viewEvent("load_range")

    /// The rules a compatible Plugin's pages get.
    public static let behaviours = [
        "answer_page", "page_identity", "page_memory", "component_identity", "immediate_state_kept",
        "explicit_reset", "composition_priority", "page_event_provenance", "gesture_snapshots",
        "collection_keyboard_roles", "collection_selection", "item_standard_actions",
        "repeated_calls_into_session", "collection_window", "toggle_item_actions", "performed_action_outcomes"
    ]

    /// Core page component kinds; presentation types have their own metadata.
    public static let componentKinds = ["row", "text_field", "choice_field", "text", "actions", "list", "grid",
                                         "multiline_text_field", "toggle_field"]
    /// The View Events pages add.
    public static let events = ["item_action", "load_range", "called", "selection_changed"]

    /// Catalogue IDs offered to page actions, in catalogue order.
    public static var viewActionIDs: [String] {
        HostServiceCatalogue.operations.filter { $0.isOffered(at: .viewAction) }.map(\.id)
    }

    /// The catalogue IDs an item action may perform on the item's text.
    public static let itemActionIDs = ["selection.replace", "clipboard.write"]

    public static let members: [PluginInterfaceMember] =
        behaviours.map(PluginInterfaceMember.behaviour)
        + viewActionIDs.map(PluginInterfaceMember.standardAction)
        + componentKinds.map(PluginInterfaceMember.viewComponent)
        + events.map(PluginInterfaceMember.viewEvent)

    // MARK: Limits

    public static let maximumComponents = 40
    public static let maximumRowChildren = 4
    public static let maximumItems = 2_000
    public static let maximumSections = 32
    public static let maximumItemActions = 6
    public static let maximumButtons = 8
    public static let columns = 2...12
    public static let defaultColumns = 8
    public static let visibleRows = 1...12
    public static let defaultGridRows = 6
    public static let defaultListRows = 8
    /// Pages remembered besides the one on screen.
    public static let pageMemory = 4
    public static let maximumTitleLength = 256
    public static let maximumSymbolLength = 32
    public static let maximumAccessoryLength = 64
    public static let maximumItemTextLength = 4_096
    public static let maximumChoices = 100
    /// The longest text a `multiline_text_field` holds, in UTF-8 bytes: its
    /// `value`, and what the user may type. Well within the state and
    /// message budgets, so `values` carrying it always fits an event.
    public static let maximumMultilineTextBytes = 16_384
    /// Revision 3: the most items the Host holds of one collection's window.
    public static let maximumWindowItems = 600
    /// Revision 3: the Host keeps the items within this many screens of
    /// what is on screen, and asks for missing ones within one screen.
    public static let windowScreens = 2
    public static let prefetchScreens = 1
    /// Revision 3: the longest mark a toggle item action names.
    public static let maximumMarkLength = 32

    /// The title a page action without one shows: the catalogue's
    /// `default_title` for its ID.
    public static func defaultTitle(of id: String) -> String {
        switch id {
        case "host.showPluginSettings": return "Plugin Settings"
        case "selection.replace": return "Insert"
        case "clipboard.write": return "Copy"
        case "clipboardHistory.show": return "Clipboard History"
        case "open.url": return "Open in Browser"
        case CurrentAppAddition.quitID: return "Quit"
        case CurrentAppAddition.closeID: return "Close Window"
        case ReviewedServicesAddition.id: return "Homebrew Services"
        case KeepAwakeAddition.id: return "Keep Awake"
        case KeepAwakeAddition.stopID: return "Stop Activity"
        default: return "Open"
        }
    }
}

// MARK: - The page

/// A View Page as a declaring Plugin describes it in an answer's `page`:
/// its ID, title and components, and the one-shot `reset` and initial
/// `focus` the Host applies. Reading it throws the protocol violation that
/// ends the View Session for anything the Host would not draw: an unknown
/// member or kind, a `shortcut` anywhere, duplicate IDs, two collections, a
/// reference naming nothing, or a bound exceeded.
public struct PluginPage: Equatable {
    public enum Reset: Equatable {
        /// Every component and the page's memory start again.
        case page
        /// These components start again from their description.
        case components([String])

        public func resets(_ id: String) -> Bool {
            switch self {
            case .page: return true
            case .components(let ids): return ids.contains(id)
            }
        }
    }

    public let id: String
    public let title: String
    public let subtitle: String?
    /// The page asks for the Host's insertion target line.
    public let showsInsertionTarget: Bool
    public let focus: String?
    public let reset: Reset?
    /// The page lets the user resize its panel (#80); nil keeps the Host's
    /// default layout.
    public let resizing: PluginPageResizing?
    public let sources: [PluginPageSource]
    public let content: [PluginPageComponent]
    /// Every component, row children included, in order.
    public let components: [PluginPageComponent]

    public init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool,
                sourceOperation: (String) -> Bool = { HostServiceCatalogue.operation($0)?.isOffered(at: .source) == true }) throws {
        var allowed: Set<String> = ["id", "title", "subtitle", "shows_insertion_target", "focus", "reset", "content"]
        if permits(HostRunSourceAddition.pageSources) { allowed.insert("sources") }
        if permits(PageSizing.resizablePages) { allowed.insert("resizable") }
        let members = try Self.object(value, "The page", allowed: allowed)
        let id = try Self.identifier(members["id"], "The page's id")
        self.id = id
        resizing = try PluginPageResizing.parse(members["resizable"], page: id)
        title = try Self.text(members["title"], "The page \(id)'s title")
        subtitle = try members["subtitle"].map { try Self.text($0, "The page \(id)'s subtitle", allowsBlank: true) }
        switch members["shows_insertion_target"] {
        case nil: showsInsertionTarget = false
        case .bool(let shows)?: showsInsertionTarget = shows
        default: throw Self.violation("The page \(id)'s shows_insertion_target is not true or false")
        }
        sources = try members["sources"].map { try Self.array($0, "The page's sources", minimum: 1, maximum: HostRunSourceAddition.maximumSources).map { try PluginPageSource(parsing: $0, permits: permits, offered: sourceOperation) } } ?? []
        guard Set(sources.map(\.id)).count == sources.count else { throw Self.violation("The page repeats a source ID") }
        content = try Self.array(members["content"] ?? .null, "The page \(id)'s content", minimum: 1,
                                 maximum: CollectionsContract.maximumComponents)
            .map { try PluginPageComponent(parsing: $0, in: nil, depth: 0, permits: permits) }
        if content.contains(where: { if case .adaptive(let layout) = $0 { return layout.fit != nil }; return false }), content.count != 1 {
            throw Self.violation("A viewport-fitting adaptive layout is the page's sole top-level component")
        }
        components = content.flatMap(\.flattened)
        guard components.count <= CollectionsContract.maximumComponents else {
            throw Self.violation("The page \(id) has more than \(CollectionsContract.maximumComponents) components")
        }
        var ids: Set<String> = []
        for component in components where !ids.insert(component.id).inserted {
            throw Self.violation("The page \(id) has two components with the ID \(component.id)")
        }
        for case .text(let text) in components {
            if let binding = text.binding, !sources.contains(where: { $0.id == binding.source }) {
                throw Self.violation("The text \(text.id)'s binding names no source on the page")
            }
        }
        guard components.filter({ if case .activityList = $0 { return true }; return false }).count <= 1 else {
            throw Self.violation("A page has at most one activity list")
        }
        let collections = components.compactMap(\.collection)
        guard collections.count <= 1 else { throw Self.violation("The page \(id) has more than one collection") }
        for case .textField(let field) in components {
            if let searched = field.collection, searched != collections.first?.id {
                throw Self.violation("The text_field \(field.id) searches \(searched), which is not the page's collection")
            }
        }
        var eventActions: Set<String> = []
        for component in components {
            for action in component.eventActionIDs where !eventActions.insert(action).inserted {
                throw Self.violation("The page \(id) has two buttons with the ID \(action)")
            }
        }
        let images = components.filter { $0.kind == .image }.count
        guard images <= PageImageBudgets.maximumImagesPerPage else {
            throw Self.violation("The page \(id) has more than \(PageImageBudgets.maximumImagesPerPage) images")
        }
        focus = try members["focus"].map { try Self.identifier($0, "The page \(id)'s focus") }
        if let focus, !ids.contains(focus) {
            throw Self.violation("The page \(id)'s focus names \(focus), which is not on the page")
        }
        switch members["reset"] {
        case nil:
            reset = nil
        case .string("page")?:
            reset = .page
        case .array(let items)?:
            let names = try items.map { try Self.identifier($0, "A component the page \(id) resets") }
            guard (1...CollectionsContract.maximumComponents).contains(names.count), Set(names).count == names.count else {
                throw Self.violation("The page \(id)'s reset must name 1 to \(CollectionsContract.maximumComponents) components once each")
            }
            if let unknown = names.first(where: { !ids.contains($0) }) {
                throw Self.violation("The page \(id)'s reset names \(unknown), which is not on the page")
            }
            reset = .components(names)
        default:
            throw Self.violation("The page \(id)'s reset is neither \"page\" nor a list of component IDs")
        }
    }

    /// The page's one List or Grid, if it has one.
    public var collection: PluginPageCollection? { components.lazy.compactMap(\.collection).first }

    public func component(_ id: String) -> PluginPageComponent? { components.first { $0.id == id } }

    /// The fields whose values events carry, in order.
    public var inputs: [PluginPageComponent] {
        components.filter { $0.kind.isInput }
    }

    /// The Host draws its insertion target line: the page asks for it, or
    /// its collection offers an item action that inserts.
    public var drawsInsertionTarget: Bool {
        showsInsertionTarget || collection?.actions.contains { $0.perform == "selection.replace" } == true
    }

    /// The component holding the event View Action `action`: an `actions`
    /// component's button, or a `progress` component's cancel.
    public func actionsComponent(holding action: String) -> String? {
        components.first { $0.eventActionIDs.contains(action) }?.id
    }

    /// What the Host loads for the page's `image` components, in page order.
    public var imageRequests: [PageImageRequest] {
        components.compactMap { component in
            if case .image(let image) = component { return image.request }
            return nil
        }
    }

    // MARK: Reading members

    static func violation(_ problem: String) -> PluginRuntimeError { .protocolViolation(problem) }

    static func object(_ value: JSONValue, _ name: String, allowed: Set<String>) throws -> [String: JSONValue] {
        try PluginViewDescription.object(value, name, allowed: allowed)
    }

    static func array(_ value: JSONValue, _ name: String, minimum: Int = 0, maximum: Int) throws -> [JSONValue] {
        try PluginViewDescription.array(value, name, minimum: minimum, maximum: maximum)
    }

    static func text(_ value: JSONValue?, _ name: String, allowsBlank: Bool = false, maximum: Int? = nil) throws -> String {
        let text = try PluginViewDescription.text(value, name, allowsBlank: allowsBlank)
        if let maximum, text.count > maximum { throw violation("\(name) is longer than \(maximum) characters") }
        return text
    }

    static func identifier(_ value: JSONValue?, _ name: String) throws -> String {
        try PluginViewDescription.identifier(value, name)
    }

    static func flag(_ value: JSONValue?, _ name: String) throws -> Bool {
        switch value {
        case nil: return false
        case .bool(let flag)?: return flag
        default: throw violation("\(name) is not true or false")
        }
    }

    static func number(_ value: JSONValue?, _ name: String, in range: ClosedRange<Double>) throws -> Double? {
        guard let value else { return nil }
        guard case .number(let number) = value, range.contains(number) else {
            throw violation("\(name) is not a number from \(Int(range.lowerBound)) to \(Int(range.upperBound))")
        }
        return number
    }

    static func integer(_ value: JSONValue?, _ name: String, in range: ClosedRange<Int>, default fallback: Int) throws -> Int {
        guard let value else { return fallback }
        guard case .number(let number) = value, number.rounded() == number, range.contains(Int(number)) else {
            throw violation("\(name) is not a whole number from \(range.lowerBound) to \(range.upperBound)")
        }
        return Int(number)
    }
}

// MARK: - Components

/// One View Component of a page.
public enum PluginPageComponent: Equatable {
    public enum Kind: String, CaseIterable, Equatable {
        case row
        case textField = "text_field"
        case choiceField = "choice_field"
        case text
        case actions
        case list
        case grid
        // Appended to the current interface by `PagePresentation` (#81).
        case column
        case icon
        case image
        case progress
        case activityList = "activity_list"
        // Adaptive card container.
        case adaptive
        // The inputs form views already have (#127).
        case multilineTextField = "multiline_text_field"
        case toggleField = "toggle_field"

        /// A field whose value `values` carries.
        public var isInput: Bool { [.textField, .multilineTextField, .choiceField, .toggleField].contains(self) }
        /// A field whose text, caret and composition the Host keeps.
        public var holdsText: Bool { self == .textField || self == .multilineTextField }
    }

    case row(PluginPageStack)
    case column(PluginPageStack)
    case adaptive(PluginPageAdaptive)
    case textField(PluginPageTextField)
    case choiceField(PluginPageChoiceField)
    case multilineTextField(PluginPageMultilineTextField)
    case toggleField(PluginPageToggleField)
    case text(PluginPageText)
    case actions(id: String, actions: [PluginPageAction])
    case collection(PluginPageCollection)
    case icon(PluginPageIcon)
    case image(PluginPageImage)
    case progress(PluginPageProgress)
    case activityList(PluginPageActivityList)

    public var id: String {
        switch self {
        case .row(let stack), .column(let stack): return stack.id
        case .adaptive(let layout): return layout.id
        case .actions(let id, _): return id
        case .text(let text): return text.id
        case .textField(let field): return field.id
        case .choiceField(let field): return field.id
        case .multilineTextField(let field): return field.id
        case .toggleField(let field): return field.id
        case .collection(let collection): return collection.id
        case .icon(let icon): return icon.id
        case .image(let image): return image.id
        case .progress(let progress): return progress.id
        case .activityList(let list): return list.id
        }
    }

    public var kind: Kind {
        switch self {
        case .row: return .row
        case .column: return .column
        case .adaptive: return .adaptive
        case .textField: return .textField
        case .choiceField: return .choiceField
        case .multilineTextField: return .multilineTextField
        case .toggleField: return .toggleField
        case .text: return .text
        case .actions: return .actions
        case .collection(let collection): return collection.style == .grid ? .grid : .list
        case .icon: return .icon
        case .image: return .image
        case .progress: return .progress
        case .activityList: return .activityList
        }
    }

    public var collection: PluginPageCollection? {
        if case .collection(let collection) = self { return collection }
        return nil
    }

    /// The identified components a layout container holds.
    public var children: [PluginPageComponent] {
        switch self {
        case .row(let stack), .column(let stack): return stack.content
        case .adaptive(let layout): return layout.content
        default: return []
        }
    }

    /// This component, then everything inside it, in order.
    var flattened: [PluginPageComponent] { [self] + children.flatMap(\.flattened) }

    /// The IDs of the event View Actions it offers: an `actions` component's
    /// buttons, a `progress` component's cancel.
    public var eventActionIDs: [String] {
        switch self {
        case .actions(_, let actions):
            return actions.compactMap { if case .event(let id, _) = $0.kind { return id } else { return nil } }
        case .progress(let progress):
            return progress.cancel.map { [$0.id] } ?? []
        default:
            return []
        }
    }

    /// Reads one component; `container` is the row or column holding it, at
    /// `depth` containers deep.
    init(parsing value: JSONValue, in container: Kind?, depth: Int, permits: (PluginInterfaceMember) -> Bool) throws {
        guard case .object(let members) = value else { throw PluginPage.violation("A page component is not an object") }
        guard case .string(let kindName)? = members["kind"], let kind = Kind(rawValue: kindName) else {
            throw PluginPage.violation("A page component's kind must be one of "
                + Kind.allCases.map(\.rawValue).joined(separator: ", "))
        }
        guard permits(.viewComponent(kind.rawValue)) else {
            throw PluginPage.violation("The \(kind.rawValue) component is not offered to this Plugin")
        }
        if let container {
            let holdsContainers = permits(.viewComponent(Kind.column.rawValue))
            let refused = kind == container || kind == .adaptive || kind == .list || kind == .grid || kind == .activityList
                || (!holdsContainers && (kind == .row || kind == .column))
            if refused {
                throw PluginPage.violation(holdsContainers
                    ? "A \(container.rawValue) holds no \(kind.rawValue): no collection, and no \(container.rawValue) directly"
                    : "A row holds no \(kind.rawValue): only text_field, choice_field, text and actions")
            }
        }
        if kind == .row || kind == .column || kind == .adaptive, depth >= PagePresentation.maximumContainerDepth {
            throw PluginPage.violation("Rows and columns nest at most \(PagePresentation.maximumContainerDepth) deep")
        }
        switch kind {
        case .row, .column:
            let fields = try PluginPage.object(value, "A \(kind.rawValue)", allowed: ["kind", "id", "content", "style"])
            let id = try PluginPage.identifier(fields["id"], "A \(kind.rawValue)'s id")
            let maximum = kind == .row ? CollectionsContract.maximumRowChildren : PagePresentation.maximumColumnChildren
            let content = try PluginPage.array(fields["content"] ?? .null, "The \(kind.rawValue) \(id)'s content", minimum: 1,
                                               maximum: maximum)
                .map { try PluginPageComponent(parsing: $0, in: kind, depth: depth + 1, permits: permits) }
            let stack = PluginPageStack(id: id, axis: kind == .row ? .horizontal : .vertical, content: content,
                                        style: try PluginPageStyle.parse(fields, kind: kind.rawValue, id: id, permits: permits))
            self = kind == .row ? .row(stack) : .column(stack)
        case .adaptive:
            let fields = try PluginPage.object(value, "An adaptive layout", allowed: Set(["kind", "id", "content", "min_card_width", "spacing", "max_columns"] + (permits(AdaptiveViewportLayout.viewportFit) ? ["fit"] : [])))
            let id = try PluginPage.identifier(fields["id"], "An adaptive layout's id")
            let content = try PluginPage.array(fields["content"] ?? .null, "The adaptive \(id)'s content", minimum: 1, maximum: AdaptivePageLayout.maximumChildren)
                .map { try PluginPageComponent(parsing: $0, in: kind, depth: depth + 1, permits: permits) }
            self = .adaptive(PluginPageAdaptive(id: id, content: content,
                minimumCardWidth: try PluginPage.number(fields["min_card_width"], "The adaptive \(id)'s min_card_width", in: AdaptivePageLayout.minimumCardWidths) ?? AdaptivePageLayout.defaultMinimumCardWidth,
                spacing: try PluginPage.number(fields["spacing"], "The adaptive \(id)'s spacing", in: AdaptivePageLayout.spacings) ?? AdaptivePageLayout.defaultSpacing,
                maximumColumns: try PluginPage.integer(fields["max_columns"], "The adaptive \(id)'s max_columns", in: AdaptivePageLayout.columns, default: AdaptivePageLayout.defaultMaximumColumns),
                fit: try fields["fit"].map { try PluginPageViewportFit(parsing: $0, content: content, permits: permits) }))
        case .textField:
            self = .textField(try PluginPageTextField(parsing: value))
        case .choiceField:
            self = .choiceField(try PluginPageChoiceField(parsing: value))
        case .multilineTextField:
            self = .multilineTextField(try PluginPageMultilineTextField(parsing: value))
        case .toggleField:
            let fields = try PluginPage.object(value, "A toggle_field", allowed: ["kind", "id", "title", "value"])
            let id = try PluginPage.identifier(fields["id"], "A toggle_field's id")
            self = .toggleField(PluginPageToggleField(id: id, title: try PluginPage.text(fields["title"], "The toggle_field \(id)'s title"),
                                                      value: try PluginPage.flag(fields["value"], "The toggle_field \(id)'s value")))
        case .text:
            var allowed: Set<String> = ["kind", "id", "title", "text", "style"]
            if permits(HostRunSourceAddition.bindings) { allowed.insert("bind") }
            if permits(HomebrewCommandOutput.member) { allowed.insert("format") }
            let fields = try PluginPage.object(value, "A text component", allowed: allowed)
            if let format = fields["format"], format != .string("output") { throw PluginPage.violation("A text format must be output") }
            let id = try PluginPage.identifier(fields["id"], "A text component's id")
            self = .text(PluginPageText(
                id: id, title: try fields["title"].map { try PluginPage.text($0, "The text \(id)'s title") },
                text: try PluginPage.text(fields["text"], "The text \(id)'s text", allowsBlank: true),
                style: try PluginPageStyle.parse(fields, kind: "text", id: id, permits: permits),
                binding: try fields["bind"].map { try PluginSourceBinding(parsing: $0) },
                isOutput: fields["format"] == .string("output")))
        case .actions:
            let fields = try PluginPage.object(value, "An actions component", allowed: ["kind", "id", "actions"])
            let id = try PluginPage.identifier(fields["id"], "An actions component's id")
            self = .actions(id: id, actions: try PluginPage.array(fields["actions"] ?? .null, "The actions \(id)'s actions",
                                                                  minimum: 1, maximum: CollectionsContract.maximumButtons)
                .map { try PluginPageAction(parsing: $0, permits: permits) })
        case .list, .grid:
            self = .collection(try PluginPageCollection(parsing: value, style: kind == .grid ? .grid : .list, permits: permits))
        case .icon:
            self = .icon(try PluginPageIcon(parsing: value, permits: permits))
        case .image:
            guard permits(PagePresentation.hostLoadedImages) else {
                throw PluginPage.violation("The image component is not offered to this Plugin")
            }
            self = .image(try PluginPageImage(parsing: value, permits: permits))
        case .progress:
            self = .progress(try PluginPageProgress(parsing: value, permits: permits))
        case .activityList:
            let fields = try PluginPage.object(value, "An activity list", allowed: ["kind", "id", "empty_text"])
            self = .activityList(PluginPageActivityList(
                id: try PluginPage.identifier(fields["id"], "An activity list's id"),
                emptyText: try fields["empty_text"].map { try PluginPage.text($0, "An activity list's empty text", maximum: 256) }
                    ?? "No active activities"))
        }
    }
}

/// A one-line text field. Its `value` is the text it starts with when new or
/// reset; afterwards what the user typed is the Host's.
public struct PluginPageTextField: Equatable {
    public let id: String
    public let title: String
    public let placeholder: String?
    public let value: String
    public let status: String?
    public let accent: PluginViewAccent?
    /// The page's collection this field searches.
    public let collection: String?

    init(parsing value: JSONValue) throws {
        let members = try PluginPage.object(value, "A text_field", allowed: [
            "kind", "id", "title", "placeholder", "value", "status", "accent", "collection"
        ])
        let id = try PluginPage.identifier(members["id"], "A text_field's id")
        self.id = id
        title = try PluginPage.text(members["title"], "The text_field \(id)'s title")
        placeholder = try members["placeholder"].map { try PluginPage.text($0, "The text_field \(id)'s placeholder", allowsBlank: true) }
        self.value = try members["value"].map { try PluginPage.text($0, "The text_field \(id)'s value", allowsBlank: true) } ?? ""
        status = try members["status"].map { try PluginPage.text($0, "The text_field \(id)'s status") }
        if let declared = members["accent"] {
            guard case .string(let name) = declared, let accent = PluginViewAccent(rawValue: name) else {
                throw PluginPage.violation("The text_field \(id)'s accent must be one of "
                    + PluginViewAccent.allCases.map(\.rawValue).joined(separator: ", "))
            }
            self.accent = accent
        } else {
            accent = nil
        }
        collection = try members["collection"].map { try PluginPage.identifier($0, "The text_field \(id)'s collection") }
    }
}

/// A text field of several lines (#127): Return starts a new line, and Tab
/// and Shift-Tab move focus. Its `value` is the text it starts with when new
/// or reset; afterwards what the user typed is the Host's, as for a
/// `text_field`.
public struct PluginPageMultilineTextField: Equatable {
    public let id: String
    public let title: String
    public let placeholder: String?
    public let value: String
    public let status: String?
    public let accent: PluginViewAccent?

    init(parsing value: JSONValue) throws {
        let members = try PluginPage.object(value, "A multiline_text_field", allowed: [
            "kind", "id", "title", "placeholder", "value", "status", "accent"
        ])
        let id = try PluginPage.identifier(members["id"], "A multiline_text_field's id")
        let name = "The multiline_text_field \(id)"
        self.id = id
        title = try PluginPage.text(members["title"], "\(name)'s title")
        placeholder = try members["placeholder"].map { try PluginPage.text($0, "\(name)'s placeholder", allowsBlank: true) }
        let text = try members["value"].map { try PluginPage.text($0, "\(name)'s value", allowsBlank: true) } ?? ""
        guard text.utf8.count <= CollectionsContract.maximumMultilineTextBytes else {
            throw PluginPage.violation("\(name)'s value is longer than \(CollectionsContract.maximumMultilineTextBytes) bytes")
        }
        self.value = text
        status = try members["status"].map { try PluginPage.text($0, "\(name)'s status") }
        if let declared = members["accent"] {
            guard case .string(let accentName) = declared, let accent = PluginViewAccent(rawValue: accentName) else {
                throw PluginPage.violation("\(name)'s accent must be one of "
                    + PluginViewAccent.allCases.map(\.rawValue).joined(separator: ", "))
            }
            self.accent = accent
        } else {
            accent = nil
        }
    }
}

/// An on/off switch (#127). Its `value` is where it starts when new or
/// reset; a click or Space delivers `field_changed` at once.
public struct PluginPageToggleField: Equatable {
    public let id: String
    public let title: String
    public let value: Bool
}

/// A pop-up of choices. Its `value` is the choice it starts with.
public struct PluginPageChoiceField: Equatable {
    public let id: String
    public let title: String
    public let choices: [PluginViewChoice]
    public let value: String

    init(parsing value: JSONValue) throws {
        let members = try PluginPage.object(value, "A choice_field", allowed: ["kind", "id", "title", "choices", "choice_titles", "value"])
        let id = try PluginPage.identifier(members["id"], "A choice_field's id")
        self.id = id
        title = try PluginPage.text(members["title"], "The choice_field \(id)'s title")
        let values = try PluginPage.array(members["choices"] ?? .null, "The choice_field \(id)'s choices", minimum: 1,
                                          maximum: CollectionsContract.maximumChoices).map {
            try PluginPage.text($0, "A choice of \(id)", allowsBlank: true)
        }
        guard Set(values).count == values.count else { throw PluginPage.violation("The choice_field \(id) repeats a choice") }
        var titles = values
        if let declared = members["choice_titles"] {
            titles = try PluginPage.array(declared, "The choice_field \(id)'s choice_titles", minimum: values.count,
                                          maximum: values.count).map { try PluginPage.text($0, "A choice title of \(id)") }
        }
        choices = zip(values, titles).map { PluginViewChoice(value: $0, title: $1) }
        let chosen = try members["value"].map { try PluginPage.text($0, "The choice_field \(id)'s value", allowsBlank: true) }
        if let chosen, !values.contains(chosen) {
            throw PluginPage.violation("The choice_field \(id)'s value \(chosen) is not one of its choices")
        }
        self.value = chosen ?? values[0]
    }
}

/// A button of an `actions` component: an event action delivering
/// `action_chosen`, or a page action the Host performs itself by catalogue
/// ID without a View Event. Neither has a shortcut.
public struct PluginPageAction: Equatable {
    public enum Kind: Equatable {
        case event(String, title: String)
        case perform(RequestedHostOperation)
    }

    public let title: String
    public let kind: Kind

    init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool) throws {
        guard case .object(var members) = value else { throw PluginPage.violation("A button is not an object") }
        if members["perform"] == nil {
            members = try PluginPage.object(value, "A button", allowed: ["id", "title"])
            let title = try PluginPage.text(members["title"], "A button's title")
            let id = try PluginPage.identifier(members["id"], "The button \(title)'s id")
            self.title = title
            kind = .event(id, title: title)
            return
        }
        let declaredTitle = members.removeValue(forKey: "title")
        // Revision 3 lets a performed action ask for its outcome.
        guard members["notify"] == nil || permits(CollectionsContract.performedActionOutcomes) else {
            throw PluginPage.violation("A page action has unknown member notify")
        }
        // A page action takes what a request takes, by the IDs this
        // catalogue offers as page actions.
        let operation: RequestedHostOperation
        do {
            operation = try RequestedHostOperation(parsing: .object(members), permits: { member in
                member.kind == .request ? permits(.standardAction(member.name)) : permits(member)
            })
        } catch PluginRuntimeError.protocolViolation(let message) {
            throw PluginPage.violation(message.replacingOccurrences(of: "The script's operation", with: "A page action")
                .replacingOccurrences(of: "lets an answer request", with: "offers as a page action")
                .replacingOccurrences(of: "cannot be requested in an answer", with: "is not a page action"))
        }
        title = try declaredTitle.map { try PluginPage.text($0, "The page action \(operation.perform)'s title") }
            ?? ((try? AppExitRequest(perform: operation.perform, input: operation.input))?.exit == .forceQuit
                ? "Force Quit" : CollectionsContract.defaultTitle(of: operation.perform))
        kind = .perform(operation)
    }
}

// MARK: - Collections

/// A List or Grid: items the Host draws, selects, scrolls and asks for more
/// of, whose data, search, order and batches are the Plugin's.
///
/// A collection is whole, every item given at once, or windowed, when it
/// gives `total`: the answer gives `total` positions and the items of one slice of them from
/// `start`, and sections only as headers with their `count`. Positions are
/// always counted from the collection's first item.
public struct PluginPageCollection: Equatable {
    public enum Style: Equatable { case list, grid }
    /// How many items the user may select (ADR 0025): one, or several, when
    /// an Item Action runs once for the whole selection.
    public enum Selection: String, Equatable { case single, multiple }

    public let id: String
    public let style: Style
    /// The collection's sections in order; a collection with plain `items`
    /// has one untitled section whose `id` is nil. Each section's `items`
    /// are those of the answer's slice that fall within it.
    public let sections: [PluginPageSection]
    public let selected: String?
    public let selection: Selection
    /// A multiple collection's initial selection, as declared; empty for a
    /// single one, whose `selected` names its item.
    public let selectedIDs: [String]
    /// The Collection opted into `selection_changed` (ADR 0025): the Host
    /// tells the Plugin where the user's selection settled.
    public let selectionEvents: Bool
    public let emptyText: String
    public let actions: [PluginPageItemAction]
    /// Cells across; 1 for a list. For an adaptive Grid, the columns its
    /// items' width in the panel's default width holds, until the Host has
    /// measured the width it has.
    public let columns: Int
    /// An adaptive Grid's smallest cell side (`columns: "auto"`); nil when
    /// the Plugin fixed the columns.
    public let minimumCellSize: Double?
    /// Rows visible initially.
    public let rows: Int
    /// How many items the collection has, given or not.
    public let total: Int
    /// The position of the first given item.
    public let start: Int
    /// The answer gave `total` and one slice of the items.
    public let isWindowed: Bool
    /// The given items, in order, sections included: positions `start`
    /// onwards.
    public let items: [PluginPageItem]
    /// Each given item's position.
    public let positions: [String: Int]

    init(parsing value: JSONValue, style: Style, permits: (PluginInterfaceMember) -> Bool) throws {
        let kind = style == .grid ? "grid" : "list"
        var allowed: Set<String> = ["kind", "id", "items", "sections", "selected", "selection", "selection_events",
                                    "empty_text", "actions", "rows"]
        if style == .grid { allowed.insert("columns") }
        if style == .grid, permits(PageSizing.adaptiveGridColumns) { allowed.insert("min_cell_size") }
        if permits(CollectionsContract.collectionWindow) { allowed.formUnion(["total", "start"]) }
        let members = try PluginPage.object(value, "A \(kind)", allowed: allowed)
        let id = try PluginPage.identifier(members["id"], "A \(kind)'s id")
        self.id = id
        self.style = style
        actions = try members["actions"].map {
            try PluginPage.array($0, "The \(kind) \(id)'s actions", minimum: 1, maximum: CollectionsContract.maximumItemActions)
                .map { try PluginPageItemAction(parsing: $0, permits: permits) }
        } ?? []
        var actionIDs: Set<String> = []
        for action in actions where !actionIDs.insert(action.id).inserted {
            throw PluginPage.violation("The \(kind) \(id) has two item actions with the ID \(action.id)")
        }
        guard actions.filter(\.isDefault).count <= 1 else {
            throw PluginPage.violation("The \(kind) \(id) has more than one default item action")
        }
        var marks: Set<String> = []
        for case let mark? in actions.map(\.toggle) where !marks.insert(mark).inserted {
            throw PluginPage.violation("The \(kind) \(id) has two item actions toggling the mark \(mark)")
        }
        let offering = PluginPageItem.Offering(actions: actionIDs, marks: marks, allowsMarks: permits(CollectionsContract.toggleItemActions),
                                               allowsIcons: permits(PagePresentation.itemIcons))
        isWindowed = members["total"] != nil
        if isWindowed {
            let total = try PluginPage.integer(members["total"], "The \(kind) \(id)'s total",
                                               in: 0...CollectionsContract.maximumItems, default: 0)
            let start = try PluginPage.integer(members["start"], "The \(kind) \(id)'s start", in: 0...total, default: 0)
            let items = try PluginPage.array(members["items"] ?? .array([]), "The \(kind) \(id)'s items",
                                             maximum: CollectionsContract.maximumItems)
                .map { try PluginPageItem(parsing: $0, offering: offering) }
            guard start + items.count <= total else {
                throw PluginPage.violation("The \(kind) \(id) gives items past its total of \(total)")
            }
            var sections: [PluginPageSection] = []
            if let declared = members["sections"] {
                var next = 0
                for value in try PluginPage.array(declared, "The \(kind) \(id)'s sections", minimum: 1,
                                                  maximum: CollectionsContract.maximumSections) {
                    let header = try PluginPageSection(parsingHeader: value, at: next)
                    next += header.count
                    let slice = items.indices.filter { (header.start..<next).contains(start + $0) }.map { items[$0] }
                    sections.append(PluginPageSection(id: header.id, title: header.title, items: slice,
                                                      start: header.start, count: header.count))
                }
                guard next == total else {
                    throw PluginPage.violation("The \(kind) \(id)'s sections count \(next) items, not its total of \(total)")
                }
            } else {
                sections = [PluginPageSection(id: nil, title: nil, items: items, start: 0, count: total)]
            }
            self.sections = sections
            self.items = items
            self.total = total
            self.start = start
        } else {
            guard members["start"] == nil else {
                throw PluginPage.violation("The \(kind) \(id) gives a start without a total")
            }
            switch (members["items"], members["sections"]) {
            case (let items?, nil):
                let parsed = try PluginPage.array(items, "The \(kind) \(id)'s items", maximum: CollectionsContract.maximumItems)
                    .map { try PluginPageItem(parsing: $0, offering: offering) }
                sections = [PluginPageSection(id: nil, title: nil, items: parsed, start: 0, count: parsed.count)]
            case (nil, let declared?):
                var next = 0
                sections = try PluginPage.array(declared, "The \(kind) \(id)'s sections", minimum: 1,
                                                maximum: CollectionsContract.maximumSections)
                    .map { value in
                        let section = try PluginPageSection(parsing: value, offering: offering, at: next)
                        next += section.count
                        return section
                    }
            default:
                throw PluginPage.violation("The \(kind) \(id) needs either items or sections, not both")
            }
            items = sections.flatMap(\.items)
            guard items.count <= CollectionsContract.maximumItems else {
                throw PluginPage.violation("The \(kind) \(id) has more than \(CollectionsContract.maximumItems) items")
            }
            total = items.count
            start = 0
        }
        var sectionIDs: Set<String> = []
        for section in sections where section.id != nil && !sectionIDs.insert(section.id ?? "").inserted {
            throw PluginPage.violation("The \(kind) \(id) has two sections with the ID \(section.id ?? "")")
        }
        var positions: [String: Int] = [:]
        positions.reserveCapacity(items.count)
        for (index, item) in items.enumerated() where positions.updateValue(start + index, forKey: item.id) != nil {
            throw PluginPage.violation("The \(kind) \(id) has two items with the ID \(item.id)")
        }
        self.positions = positions
        switch members["selection"] {
        case nil, .string("single")?: selection = .single
        case .string("multiple")?: selection = .multiple
        default: throw PluginPage.violation("The \(kind) \(id)'s selection is neither \"single\" nor \"multiple\"")
        }
        if selection == .multiple, isWindowed {
            throw PluginPage.violation("The \(kind) \(id) gives a total, so its selection is single: "
                + "a Collection Window offers no multiple selection")
        }
        if selection == .single, let action = actions.first(where: \.declaresSingle) {
            throw PluginPage.violation(
                "The \(kind) \(id)'s item action \(action.id) is single, but the \(kind)'s selection is already single")
        }
        let named: [String]
        switch members["selected"] {
        case nil:
            named = []
        case .array(let list)?:
            guard selection == .multiple else {
                throw PluginPage.violation("The \(kind) \(id)'s selected is a list, but its selection is single")
            }
            named = try list.map { try PluginPage.identifier($0, "The \(kind) \(id)'s selected") }
        case let value?:
            named = [try PluginPage.identifier(value, "The \(kind) \(id)'s selected")]
        }
        var seen: Set<String> = []
        for name in named {
            guard positions[name] != nil else {
                throw PluginPage.violation("The \(kind) \(id)'s selected names \(name), which is not one of its items")
            }
            guard seen.insert(name).inserted else {
                throw PluginPage.violation("The \(kind) \(id)'s selected names \(name) twice")
            }
        }
        selected = selection == .single ? named.first : nil
        selectedIDs = selection == .multiple ? named : []
        selectionEvents = try PluginPage.flag(members["selection_events"], "The \(kind) \(id)'s selection_events")
        emptyText = try members["empty_text"].map { try PluginPage.text($0, "The \(kind) \(id)'s empty_text") } ?? "No items"
        if style == .grid, members["columns"] == .string("auto"), permits(PageSizing.adaptiveGridColumns) {
            let cell = try PluginPage.number(members["min_cell_size"], "The grid \(id)'s min_cell_size",
                                                     in: PageSizing.minimumCellSizes) ?? PageSizing.defaultMinimumCellSize
            minimumCellSize = cell
            columns = PageSizing.columns(fitting: PageSizing.defaultItemsWidth, minimumCellSize: cell)
        } else {
            guard members["min_cell_size"] == nil else {
                throw PluginPage.violation("The grid \(id) gives min_cell_size without columns \"auto\"")
            }
            minimumCellSize = nil
            columns = style == .grid
                ? try PluginPage.integer(members["columns"], "The grid \(id)'s columns", in: CollectionsContract.columns,
                                         default: CollectionsContract.defaultColumns)
                : 1
        }
        rows = try PluginPage.integer(members["rows"], "The \(kind) \(id)'s rows", in: CollectionsContract.visibleRows,
                                      default: style == .grid ? CollectionsContract.defaultGridRows : CollectionsContract.defaultListRows)
    }

    /// The given item at position `position`.
    public func item(at position: Int) -> PluginPageItem? {
        items.indices.contains(position - start) ? items[position - start] : nil
    }

    public func item(_ id: String) -> PluginPageItem? { positions[id].flatMap(item(at:)) }

    /// The positions the answer gave items for.
    public var slice: Range<Int> { start..<(start + items.count) }

    /// The index in `sections` of the section holding `position`.
    public func sectionIndex(at position: Int) -> Int? {
        sections.firstIndex { ($0.start..<($0.start + $0.count)).contains(position) }
    }

    /// The section of the item with `id`: its ID, or nil for a collection of
    /// plain items.
    public func section(of id: String) -> String? {
        positions[id].flatMap(sectionIndex(at:)).flatMap { sections[$0].id }
    }

    public var defaultAction: PluginPageItemAction? { actions.first(where: \.isDefault) }

    /// The item actions `item` offers: the default first, then the others in
    /// the order declared, as its context menu lists them.
    public func actions(of item: PluginPageItem) -> [PluginPageItemAction] {
        let offered = actions.filter { item.actions?.contains($0.id) ?? true }
        return offered.filter(\.isDefault) + offered.filter { !$0.isDefault }
    }

    /// The item actions every one of `items` offers, as the first one's
    /// context menu lists them; nothing for no items.
    public func actions(of items: [PluginPageItem]) -> [PluginPageItemAction] {
        guard let first = items.first else { return [] }
        return actions(of: first).filter { action in items.allSatisfy { $0.actions?.contains(action.id) ?? true } }
    }

    /// The `clipboard.write` item action ⌘C performs: only when the
    /// collection has exactly one.
    public var copyAction: PluginPageItemAction? {
        let copies = actions.filter { $0.perform == "clipboard.write" }
        return copies.count == 1 ? copies[0] : nil
    }

    /// What the gesture on `item` carries.
    public func snapshot(of item: PluginPageItem) -> PluginPageItemSnapshot {
        PluginPageItemSnapshot(id: item.id, section: section(of: item.id), text: item.resolvedText, marks: item.marks)
    }
}

public struct PluginPageSection: Equatable {
    /// Nil for the one section of a collection with plain `items`.
    public let id: String?
    public let title: String?
    /// The given items within it.
    public let items: [PluginPageItem]
    /// The position of its first item, and how many it holds, given or not.
    public let start: Int
    public let count: Int

    init(id: String?, title: String?, items: [PluginPageItem], start: Int, count: Int) {
        self.id = id
        self.title = title
        self.items = items
        self.start = start
        self.count = count
    }

    /// A section of a whole collection, its items given.
    init(parsing value: JSONValue, offering: PluginPageItem.Offering, at start: Int) throws {
        let members = try PluginPage.object(value, "A section", allowed: ["id", "title", "items"])
        let id = try PluginPage.identifier(members["id"], "A section's id")
        self.id = id
        title = try members["title"].map { try PluginPage.text($0, "The section \(id)'s title") }
        items = try PluginPage.array(members["items"] ?? .null, "The section \(id)'s items",
                                     maximum: CollectionsContract.maximumItems)
            .map { try PluginPageItem(parsing: $0, offering: offering) }
        self.start = start
        count = items.count
    }

    /// A section header of a windowed collection: its `count` of items,
    /// which come in the collection's slice.
    init(parsingHeader value: JSONValue, at start: Int) throws {
        let members = try PluginPage.object(value, "A section of a collection with a total", allowed: ["id", "title", "count"])
        let id = try PluginPage.identifier(members["id"], "A section's id")
        self.id = id
        title = try members["title"].map { try PluginPage.text($0, "The section \(id)'s title") }
        guard members["count"] != nil else {
            throw PluginPage.violation("The section \(id) gives no count: a collection with a total gives its items apart")
        }
        count = try PluginPage.integer(members["count"], "The section \(id)'s count", in: 0...CollectionsContract.maximumItems,
                                       default: 0)
        items = []
        self.start = start
    }
}

public struct PluginPageItem: Equatable, Identifiable {
    /// What an item may name: its collection's item actions and the marks
    /// its toggle actions declare.
    struct Offering {
        let actions: Set<String>
        let marks: Set<String>
        let allowsMarks: Bool
        let allowsIcons: Bool
    }

    public let id: String
    public let title: String
    public let subtitle: String?
    public let symbol: String?
    public let accessory: String?
    /// The leading icon of a list row, or a grid cell's content;
    /// an item has a `symbol` or an `icon`, not both.
    public let icon: PluginPageIconSource?
    public let text: String?
    /// The item actions it offers by ID; all of the collection's when nil.
    public let actions: [String]?
    /// Revision 3: the marks it carries, each one a toggle item action of its
    /// collection names; such an action shows checked for it.
    public let marks: [String]

    public init(id: String, title: String, subtitle: String? = nil, symbol: String? = nil, accessory: String? = nil,
                text: String? = nil, actions: [String]? = nil, marks: [String] = [], icon: PluginPageIconSource? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.accessory = accessory
        self.icon = icon
        self.text = text
        self.actions = actions
        self.marks = marks
    }

    init(parsing value: JSONValue, offering declared: Offering) throws {
        var allowed: Set<String> = ["id", "title", "subtitle", "symbol", "accessory", "text", "actions"]
        if declared.allowsMarks { allowed.insert("marks") }
        if declared.allowsIcons { allowed.insert("icon") }
        let members = try PluginPage.object(value, "An item", allowed: allowed)
        let id = try PluginPage.identifier(members["id"], "An item's id")
        self.id = id
        title = try PluginPage.text(members["title"], "The item \(id)'s title", maximum: CollectionsContract.maximumTitleLength)
        subtitle = try members["subtitle"].map {
            try PluginPage.text($0, "The item \(id)'s subtitle", allowsBlank: true, maximum: CollectionsContract.maximumTitleLength)
        }
        symbol = try members["symbol"].map {
            try PluginPage.text($0, "The item \(id)'s symbol", maximum: CollectionsContract.maximumSymbolLength)
        }
        accessory = try members["accessory"].map {
            try PluginPage.text($0, "The item \(id)'s accessory", allowsBlank: true, maximum: CollectionsContract.maximumAccessoryLength)
        }
        text = try members["text"].map {
            try PluginPage.text($0, "The item \(id)'s text", allowsBlank: true, maximum: CollectionsContract.maximumItemTextLength)
        }
        icon = try members["icon"].map { try PluginPageIconSource(parsing: $0, "The item \(id)'s icon") }
        if icon != nil, symbol != nil {
            throw PluginPage.violation("The item \(id) has both a symbol and an icon; it shows one")
        }
        if let listed = members["actions"] {
            let names = try PluginPage.array(listed, "The item \(id)'s actions", maximum: CollectionsContract.maximumItemActions)
                .map { try PluginPage.identifier($0, "An item action of \(id)") }
            guard Set(names).count == names.count else { throw PluginPage.violation("The item \(id) offers an action twice") }
            if let unknown = names.first(where: { !declared.actions.contains($0) }) {
                throw PluginPage.violation("The item \(id) offers \(unknown), which its collection does not declare")
            }
            actions = names
        } else {
            actions = nil
        }
        if let listed = members["marks"] {
            let names = try PluginPage.array(listed, "The item \(id)'s marks", maximum: CollectionsContract.maximumItemActions)
                .map { try PluginPage.identifier($0, "A mark of \(id)") }
            guard Set(names).count == names.count else { throw PluginPage.violation("The item \(id) carries a mark twice") }
            if let unknown = names.first(where: { !declared.marks.contains($0) }) {
                throw PluginPage.violation("The item \(id) carries the mark \(unknown), which no toggle item action of its collection names")
            }
            marks = names
        } else {
            marks = []
        }
    }

    /// The text item actions use: `text`, else `symbol`, else `title`.
    public var resolvedText: String { text ?? symbol ?? title }
}

/// An action offered on items: one delivering `item_action`, one toggling a
/// mark, which delivers `item_action` too and shows checked
/// for an item carrying its mark, or one the Host performs on the item's
/// text by catalogue ID.
public struct PluginPageItemAction: Equatable {
    public let id: String
    public let title: String
    /// Drawn before the title in the item's context menu.
    public let icon: PluginPageIconSource?
    public let isDefault: Bool
    /// `selection.replace` or `clipboard.write`, performed by the Host.
    public let perform: String?
    public let closesView: Bool
    /// Revision 3: the mark this action toggles.
    public let toggle: String?
    /// Revision 3: a performed action's outcome reaches the Plugin.
    public let notify: Bool
    /// The action acts on one item only, so a multiple collection disables
    /// it while several items are selected (ADR 0025).
    public let isSingleItem: Bool
    /// The action names `single` at all, which only a multiple collection's may.
    let declaresSingle: Bool

    init(parsing value: JSONValue, permits: (PluginInterfaceMember) -> Bool) throws {
        var allowed: Set<String> = ["id", "title", "default", "perform", "closes_view", "single"]
        if permits(CollectionsContract.toggleItemActions) { allowed.insert("toggle") }
        if permits(CollectionsContract.performedActionOutcomes) { allowed.insert("notify") }
        if permits(PagePresentation.itemIcons) { allowed.insert("icon") }
        let members = try PluginPage.object(value, "An item action", allowed: allowed)
        let id = try PluginPage.identifier(members["id"], "An item action's id")
        self.id = id
        title = try PluginPage.text(members["title"], "The item action \(id)'s title")
        icon = try members["icon"].map { try PluginPageIconSource(parsing: $0, "The item action \(id)'s icon") }
        declaresSingle = members["single"] != nil
        isSingleItem = try PluginPage.flag(members["single"], "The item action \(id)'s single")
        switch members["default"] {
        case nil: isDefault = false
        case .bool(true)?: isDefault = true
        default: throw PluginPage.violation("The item action \(id)'s default is not true")
        }
        toggle = try members["toggle"].map { mark in
            let name = try PluginPage.identifier(mark, "The item action \(id)'s toggle")
            guard name.count <= CollectionsContract.maximumMarkLength else {
                throw PluginPage.violation("The item action \(id)'s toggle is longer than \(CollectionsContract.maximumMarkLength) characters")
            }
            return name
        }
        switch members["perform"] {
        case nil:
            perform = nil
            guard members["closes_view"] == nil else {
                throw PluginPage.violation("The item action \(id) delivers an event, so it has no closes_view; its answer closes the view")
            }
            guard members["notify"] == nil else {
                throw PluginPage.violation("The item action \(id) delivers an event, so it has no notify: the Plugin hears it anyway")
            }
            closesView = false
            notify = false
        case .string(let name)? where CollectionsContract.itemActionIDs.contains(name):
            guard permits(.standardAction(name)) else {
                throw PluginPage.violation("The item action \(id) performs \(name), which is not offered to this Plugin")
            }
            guard toggle == nil else {
                throw PluginPage.violation("The item action \(id) toggles a mark, which only the Plugin can do, so it performs nothing")
            }
            perform = name
            closesView = try PluginPage.flag(members["closes_view"], "The item action \(id)'s closes_view")
            notify = try PluginPage.flag(members["notify"], "The item action \(id)'s notify")
        default:
            throw PluginPage.violation("The item action \(id) may perform only "
                + CollectionsContract.itemActionIDs.joined(separator: " or "))
        }
    }

    /// The operation the Host performs for `item`, for one that performs;
    /// `snapshot` is the item as shown, which its outcome carries.
    public func operation(on item: PluginPageItem, snapshot: PluginPageItemSnapshot? = nil) -> RequestedHostOperation? {
        operation(on: [item], snapshot: snapshot, group: nil)
    }

    /// The operation the Host performs for a multiple collection's
    /// selection, `items` in Collection order: their resolved texts joined
    /// by newlines (ADR 0025). `group` is their snapshots, which its outcome
    /// carries with `snapshot`, the item the gesture started on.
    public func operation(on items: [PluginPageItem], snapshot: PluginPageItemSnapshot?,
                          group: [PluginPageItemSnapshot]?) -> RequestedHostOperation? {
        perform.map {
            RequestedHostOperation(perform: $0, input: .object(["text": .string(items.map(\.resolvedText).joined(separator: "\n"))]),
                                   id: id, closesView: closesView, notify: notify, item: notify ? snapshot : nil,
                                   items: notify ? group : nil)
        }
    }

    /// Whether this action shows checked for `item`: it toggles a mark the
    /// item carries.
    public func isChecked(for item: PluginPageItem) -> Bool {
        toggle.map(item.marks.contains) ?? false
    }

    /// Whether it shows checked for a selection: every item carries its mark.
    public func isChecked(for items: [PluginPageItem]) -> Bool {
        !items.isEmpty && items.allSatisfy(isChecked(for:))
    }

    /// Whether the user can choose it with `count` items selected: a single
    /// item action is not offered for several.
    public func isAvailable(forSelectionOf count: Int) -> Bool { !isSingleItem || count <= 1 }
}

/// The item as shown when the user acted, as `item_action` carries it.
public struct PluginPageItemSnapshot: Equatable, Hashable {
    public let id: String
    public let section: String?
    /// The item's resolved text.
    public let text: String
    /// Revision 3: the marks it carried.
    public let marks: [String]

    public init(id: String, section: String?, text: String, marks: [String] = []) {
        self.id = id
        self.section = section
        self.text = text
        self.marks = marks
    }

    /// Its JSON: the resolved text only where it differs from the ID, and
    /// marks only when it carried any.
    public var json: JSONValue {
        var members: [String: JSONValue] = ["id": .string(id)]
        if let section { members["section"] = .string(section) }
        if text != id { members["text"] = .string(text) }
        if !marks.isEmpty { members["marks"] = .array(marks.map(JSONValue.string)) }
        return .object(members)
    }
}

/// A Host resource control. No Plugin-supplied owner, rows or Stop actions.
public struct PluginPageActivityList: Equatable {
    public let id: String
    public let emptyText: String
}
