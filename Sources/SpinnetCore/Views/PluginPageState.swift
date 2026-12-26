import Foundation

public struct PluginPageCaret: Equatable, Hashable {
    public var location: Int
    public var length: Int

    public init(location: Int, length: Int = 0) {
        self.location = location
        self.length = length
    }

    public static func end(of text: String) -> PluginPageCaret { PluginPageCaret(location: text.utf16.count) }
}

public struct PluginCollectionWindow: Equatable {
    public struct Section: Equatable {
        public let id: String?
        public let title: String?
        public let start: Int
        public let count: Int

        public var range: Range<Int> { start..<(start + count) }
    }

    public private(set) var total = 0
    public private(set) var sections: [Section] = []
    public var columns: Int { fittedColumns ?? declaredColumns }
    public var rows: Int { fittedRows ?? declaredRows }
    private var declaredColumns = 1
    private var declaredRows = 1
    private var minimumCellSize: Double?
    private var fittedColumns: Int?
    private var fittedRows: Int?
    private var measuredWidth: Double?
    public private(set) var isWindowed = false
    public private(set) var layoutRevision = 0
    private var items: [Int: PluginPageItem] = [:]
    private var positions: [String: Int] = [:]
    private var stale: Set<Int> = []
    private var declined: Set<Int> = []

    public init() {}

    public init(_ collection: PluginPageCollection) {
        replace(with: collection)
    }

    public var screen: Int { max(columns * rows, 1) }

    public var heldCount: Int { items.count }

    public func item(at position: Int) -> PluginPageItem? { items[position] }

    public func position(of id: String) -> Int? { positions[id] }

    public func isStale(_ position: Int) -> Bool { stale.contains(position) }

    public var heldPositions: [Int] { items.keys.sorted() }

    public func sectionIndex(at position: Int) -> Int? {
        sections.firstIndex { $0.range.contains(position) }
    }

    public func snapshot(at position: Int) -> PluginPageItemSnapshot? {
        guard let item = items[position] else { return nil }
        return PluginPageItemSnapshot(id: item.id, section: sectionIndex(at: position).flatMap { sections[$0].id },
                                      text: item.resolvedText, marks: item.marks)
    }

    private static func layout(of collection: PluginPageCollection) -> [Section] {
        collection.sections.map { Section(id: $0.id, title: $0.title, start: $0.start, count: $0.count) }
    }

    mutating func replace(with collection: PluginPageCollection) {
        total = collection.total
        sections = Self.layout(of: collection)
        declare(collection)
        isWindowed = collection.isWindowed
        items = [:]
        positions = [:]
        stale = []
        declined = []
        layoutRevision += 1
        hold(collection)
    }

    @discardableResult
    mutating func merge(_ collection: PluginPageCollection, answersRange: Bool) -> Bool {
        let layout = Self.layout(of: collection)
        let sameLayout = collection.isWindowed && isWindowed && total == collection.total
            && layout.map(\.id) == sections.map(\.id) && layout.map(\.count) == sections.map(\.count)
        guard sameLayout else {
            replace(with: collection)
            return true
        }
        sections = layout
        declare(collection)
        if !answersRange {
            stale.formUnion(items.keys.filter { !collection.slice.contains($0) })
        }
        hold(collection)
        return false
    }

    private mutating func declare(_ collection: PluginPageCollection) {
        declaredColumns = collection.columns
        declaredRows = collection.rows
        if collection.minimumCellSize != minimumCellSize {
            minimumCellSize = collection.minimumCellSize
            fittedColumns = measuredWidth.flatMap { width in
                minimumCellSize.map { PageSizing.columns(fitting: width, minimumCellSize: $0) }
            }
        }
    }

    public func columns(fitting itemsWidth: Double) -> Int {
        guard let minimumCellSize else { return declaredColumns }
        return PageSizing.columns(fitting: itemsWidth, minimumCellSize: minimumCellSize)
    }

    @discardableResult
    public mutating func fit(itemsWidth: Double, visibleRows: Int) -> Bool {
        let before = (columns, rows)
        measuredWidth = itemsWidth
        if minimumCellSize != nil { fittedColumns = columns(fitting: itemsWidth) }
        fittedRows = min(max(visibleRows, 1), max(CollectionsContract.maximumWindowItems / columns, 1))
        return before != (columns, rows)
    }

    private mutating func hold(_ collection: PluginPageCollection) {
        for (offset, item) in collection.items.enumerated() {
            let position = collection.start + offset
            if let previous = items[position], positions[previous.id] == position { positions[previous.id] = nil }
            items[position] = item
            positions[item.id] = position
            stale.remove(position)
            declined.remove(position)
        }
    }

    private func zone(around viewport: Range<Int>, screens: Int) -> Range<Int> {
        let lower = max(viewport.lowerBound - screens * screen, 0)
        let upper = min(viewport.upperBound + screens * screen, total)
        return lower..<max(lower, upper)
    }

    public func keptRange(around viewport: Range<Int>) -> Range<Int> {
        let zone = zone(around: viewport, screens: CollectionsContract.windowScreens)
        guard zone.count > CollectionsContract.maximumWindowItems else { return zone }
        let centre = (viewport.lowerBound + viewport.upperBound) / 2
        let lower = min(max(centre - CollectionsContract.maximumWindowItems / 2, 0), total - CollectionsContract.maximumWindowItems)
        return lower..<(lower + CollectionsContract.maximumWindowItems)
    }

    mutating func evict(around viewport: Range<Int>) {
        guard isWindowed else { return }
        let kept = keptRange(around: viewport)
        for position in items.keys where !kept.contains(position) {
            if let item = items.removeValue(forKey: position), positions[item.id] == position { positions[item.id] = nil }
        }
        stale = stale.filter(kept.contains)
        declined = declined.filter(kept.contains)
    }

    public func missingRange(around viewport: Range<Int>) -> Range<Int>? {
        guard isWindowed, total > 0 else { return nil }
        func needed(_ position: Int) -> Bool {
            (items[position] == nil && !declined.contains(position)) || stale.contains(position)
        }
        let near = zone(around: viewport, screens: CollectionsContract.prefetchScreens)
        guard near.contains(where: needed) else { return nil }
        let kept = keptRange(around: viewport)
        guard let first = kept.first(where: needed), let last = kept.last(where: needed) else { return nil }
        return first..<min(last + 1, first + CollectionsContract.maximumWindowItems)
    }

    mutating func settle(_ range: Range<Int>) {
        for position in range where items[position] == nil || stale.contains(position) {
            declined.insert(position)
        }
    }

    mutating func reconsider(_ position: Int) {
        declined.remove(position)
    }
}

public struct PluginPageImmediateState: Equatable {
    public var texts: [String: String] = [:]
    public var carets: [String: PluginPageCaret] = [:]
    public var choices: [String: String] = [:]
    public var toggles: [String: Bool] = [:]
    public var selections: [String: PluginCollectionSelection] = [:]
    public var scrollAnchors: [String: String] = [:]
    public var viewports: [String: Range<Int>] = [:]
    public var windows: [String: PluginCollectionWindow] = [:]
    public var focus: String?

    public init() {}
}

public struct PluginPageMemory: Equatable {
    public struct Applied: Equatable {
        public var pageChanged = false
        public var restored = false
        public var renewed: Set<String> = []
        public var keptComposing: Set<String> = []
        public var layoutChanged = false
        public var selectionSettlesAgain = false
    }

    public private(set) var page: PluginPage?
    public var state = PluginPageImmediateState()
    public private(set) var remembered: [(page: PluginPage, state: PluginPageImmediateState)] = []
    var heardSelection: [String] = []
    var settlingSelection: (page: String, collection: String)?
    var clickedFrom: (position: Int, selection: PluginCollectionSelection)?

    public init() {}

    public static func == (lhs: PluginPageMemory, rhs: PluginPageMemory) -> Bool {
        lhs.page == rhs.page && lhs.state == rhs.state
            && lhs.remembered.map(\.page.id) == rhs.remembered.map(\.page.id)
            && lhs.remembered.map(\.state) == rhs.remembered.map(\.state)
    }

    public var rememberedPages: [String] { remembered.map(\.page.id) }

    /// A field named in `composing` drops its reset, so no answer interrupts an
    /// input-method composition.
    @discardableResult
    public mutating func show(_ next: PluginPage, composing: Set<String> = [], answersRange: Bool = false) -> Applied {
        var applied = Applied()
        let selectedBefore = selectedItems.map(\.id)
        let waitedForItem = selectedPosition != nil && selectedItem == nil
        var composing = composing
        if page?.id != next.id {
            if let current = page { remember(current, state) }
            composing = []
            applied.pageChanged = true
            if let index = remembered.firstIndex(where: { $0.page.id == next.id }) {
                let restored = remembered.remove(at: index)
                page = restored.page
                state = restored.state
                applied.restored = true
            } else {
                page = nil
                state = PluginPageImmediateState()
            }
        }
        if next.reset == .page {
            remembered.removeAll()
            applied.restored = false
        }
        let previous = page
        var kept = PluginPageImmediateState()
        for component in next.components {
            let id = component.id
            let resets = next.reset?.resets(id) == true
            let sameKind = previous?.component(id)?.kind == component.kind
            let keepsComposition = resets && sameKind && component.kind.holdsText && composing.contains(id)
            if keepsComposition { applied.keptComposing.insert(id) }
            if sameKind, !resets || keepsComposition {
                let changed = carry(id, from: state, to: &kept, reconciling: component.collection, answersRange: answersRange)
                if changed { applied.layoutChanged = true }
            } else {
                applied.renewed.insert(id)
                start(component, in: &kept)
            }
        }
        let startsAnew = (applied.pageChanged && !applied.restored) || next.reset == .page
        if startsAnew {
            kept.focus = Self.initialFocus(of: next)
        } else if let focus = state.focus, next.component(focus) != nil {
            kept.focus = focus
        } else {
            kept.focus = Self.fallbackFocus(of: next)
        }
        page = next
        state = kept
        applied.selectionSettlesAgain = reconcileSettlingSelection(before: selectedBefore, waitedForItem: waitedForItem,
                                                                   applied: applied)
        return applied
    }

    public mutating func showViewPayload() {
        if let current = page { remember(current, state) }
        page = nil
        state = PluginPageImmediateState()
        settlingSelection = nil
        heardSelection = []
        clickedFrom = nil
    }

    private mutating func remember(_ page: PluginPage, _ state: PluginPageImmediateState) {
        remembered.removeAll { $0.page.id == page.id }
        remembered.insert((page, state), at: 0)
        if remembered.count > CollectionsContract.pageMemory { remembered.removeLast(remembered.count - CollectionsContract.pageMemory) }
    }

    private func carry(_ id: String, from old: PluginPageImmediateState, to kept: inout PluginPageImmediateState,
                       reconciling collection: PluginPageCollection?, answersRange: Bool) -> Bool {
        if let text = old.texts[id] { kept.texts[id] = text }
        if let caret = old.carets[id] { kept.carets[id] = caret }
        if let choice = old.choices[id] { kept.choices[id] = choice }
        if let toggle = old.toggles[id] { kept.toggles[id] = toggle }
        if let anchor = old.scrollAnchors[id] { kept.scrollAnchors[id] = anchor }
        guard let collection else { return false }
        var window = old.windows[id] ?? PluginCollectionWindow(collection)
        let layoutChanged = old.windows[id] == nil ? false : window.merge(collection, answersRange: answersRange)
        let viewport = Self.clamp(old.viewports[id] ?? 0..<window.screen, to: window.total)
        kept.viewports[id] = viewport
        kept.selections[id] = (old.selections[id] ?? PluginCollectionSelection()).carried(into: window, of: collection)
        window.evict(around: viewport)
        kept.windows[id] = window
        return layoutChanged
    }

    private static func clamp(_ viewport: Range<Int>, to total: Int) -> Range<Int> {
        let lower = min(viewport.lowerBound, max(total - viewport.count, 0))
        return lower..<min(lower + viewport.count, total)
    }

    private func start(_ component: PluginPageComponent, in kept: inout PluginPageImmediateState) {
        switch component {
        case .textField(let field):
            kept.texts[field.id] = field.value
            kept.carets[field.id] = .end(of: field.value)
        case .multilineTextField(let field):
            kept.texts[field.id] = field.value
            kept.carets[field.id] = .end(of: field.value)
        case .choiceField(let field):
            kept.choices[field.id] = field.value
        case .toggleField(let field):
            kept.toggles[field.id] = field.value
        case .collection(let collection):
            var window = PluginCollectionWindow(collection)
            let viewport = Self.clamp(0..<window.screen, to: window.total)
            window.evict(around: viewport)
            kept.windows[collection.id] = window
            kept.viewports[collection.id] = viewport
            kept.selections[collection.id] = PluginCollectionSelection(starting: collection, in: window)
        default:
            break
        }
    }

    public static func initialFocus(of page: PluginPage) -> String? { page.focus ?? fallbackFocus(of: page) }

    static func fallbackFocus(of page: PluginPage) -> String? {
        page.components.first { $0.kind.holdsText }?.id ?? page.collection?.id
    }

    @discardableResult
    public mutating func setText(_ text: String, of field: String, caret: PluginPageCaret? = nil) -> Bool {
        guard state.texts[field] != nil else { return false }
        if page?.component(field)?.kind == .multilineTextField,
           text.utf8.count > CollectionsContract.maximumMultilineTextBytes { return false }
        state.texts[field] = text
        state.carets[field] = caret ?? .end(of: text)
        return true
    }

    public mutating func setToggle(_ on: Bool, of field: String) {
        guard state.toggles[field] != nil else { return }
        state.toggles[field] = on
    }

    public mutating func setChoice(_ value: String, of field: String) {
        guard case .choiceField(let declared)? = page?.component(field),
              declared.choices.contains(where: { $0.value == value }) else { return }
        state.choices[field] = value
    }

    public var window: PluginCollectionWindow? {
        page?.collection.flatMap { state.windows[$0.id] }
    }

    var current: (collection: PluginPageCollection, window: PluginCollectionWindow,
              selection: PluginCollectionSelection)? {
        guard let collection = page?.collection, let window = state.windows[collection.id] else { return nil }
        return (collection, window, state.selections[collection.id] ?? PluginCollectionSelection())
    }

    mutating func changeSelection(_ change: (inout PluginCollectionSelection, PluginCollectionWindow) -> Void) {
        guard let (collection, window, selection) = current else { return }
        var changed = selection
        change(&changed, window)
        state.selections[collection.id] = changed
    }

    public mutating func select(_ item: String) {
        guard let position = window?.position(of: item) else { return }
        select(position: position)
    }

    public mutating func select(position: Int) {
        guard let collection = page?.collection, var window = state.windows[collection.id],
              (0..<window.total).contains(position) else { return }
        var selection = state.selections[collection.id] ?? PluginCollectionSelection(multiple: collection.selection == .multiple)
        if selection.select(position, in: window) {
            window.reconsider(position)
            state.windows[collection.id] = window
        }
        state.selections[collection.id] = selection
    }

    public var selectsMultiple: Bool { page?.collection?.selection == .multiple && window != nil }

    public func isSelected(_ position: Int) -> Bool {
        guard let (_, window, selection) = current else { return false }
        return selection.contains(position, in: window)
    }

    public mutating func setViewport(_ viewport: Range<Int>) {
        guard let collection = page?.collection, var window = state.windows[collection.id] else { return }
        let clamped = Self.clamp(viewport, to: window.total)
        state.viewports[collection.id] = clamped
        window.evict(around: clamped)
        state.windows[collection.id] = window
    }

    @discardableResult
    public mutating func fitCollection(itemsWidth: Double, visibleRows: Int) -> Bool {
        guard let collection = page?.collection, var window = state.windows[collection.id] else { return false }
        let changed = window.fit(itemsWidth: itemsWidth, visibleRows: visibleRows)
        state.windows[collection.id] = window
        return changed
    }

    public var missingRange: Range<Int>? {
        guard let collection = page?.collection, let window = state.windows[collection.id],
              let viewport = state.viewports[collection.id] else { return nil }
        return window.missingRange(around: viewport)
    }

    public mutating func settleRange(_ range: Range<Int>) {
        guard let collection = page?.collection, var window = state.windows[collection.id] else { return }
        window.settle(range)
        state.windows[collection.id] = window
    }

    public var selectedItem: PluginPageItem? { current?.selection.item }

    public var selectedPosition: Int? { current?.selection.position }

    public var selectedSnapshot: PluginPageItemSnapshot? {
        guard let item = selectedItem, let position = selectedPosition else { return nil }
        let section = window?.sectionIndex(at: position).flatMap { window?.sections[$0].id }
        return PluginPageItemSnapshot(id: item.id, section: section, text: item.resolvedText, marks: item.marks)
    }

    public var selectedItems: [PluginPageItem] {
        guard let (_, window, selection) = current else { return [] }
        return selection.items(in: window)
    }

    public var selectedSnapshots: [PluginPageItemSnapshot] {
        guard selectsMultiple, let window else { return selectedSnapshot.map { [$0] } ?? [] }
        return selectedItems.compactMap { window.position(of: $0.id).flatMap(window.snapshot(at:)) }
    }

    public enum ItemGesture: Equatable {
        case perform(RequestedHostOperation)
        case deliver(PluginViewEvent)

        public var event: PluginViewEvent? {
            if case .deliver(let event) = self { return event }
            return nil
        }
    }

    public var selectionActions: [PluginPageItemAction] {
        page?.collection?.actions(of: selectedItems) ?? []
    }

    public func isAvailable(_ action: PluginPageItemAction) -> Bool {
        selectionActions.contains(action) && action.isAvailable(forSelectionOf: selectedItems.count)
    }

    public func isChecked(_ action: PluginPageItemAction) -> Bool { action.isChecked(for: selectedItems) }

    public func gesture(_ action: PluginPageItemAction) -> ItemGesture? {
        guard let page, let collection = page.collection, let lead = selectedItem, isAvailable(action) else { return nil }
        let snapshot = selectedSnapshot ?? collection.snapshot(of: lead)
        let group = selectsMultiple ? selectedSnapshots : nil
        if let operation = action.operation(on: selectsMultiple ? selectedItems : [lead], snapshot: snapshot, group: group) {
            return .perform(operation)
        }
        return .deliver(.itemAction(page: page.id, collection: collection.id, action: action.id, item: snapshot,
                                    values: values, items: group))
    }

    public var selectionChangedEvent: PluginViewEvent? {
        guard let page, let collection = page.collection, collection.selectionEvents else { return nil }
        return .selectionChanged(page: page.id, collection: collection.id, items: selectedSnapshots, values: values)
    }

    public var values: JSONValue {
        var values: [String: JSONValue] = [:]
        for input in page?.inputs ?? [] {
            switch input {
            case .textField(let field): values[field.id] = .string(state.texts[field.id] ?? field.value)
            case .multilineTextField(let field): values[field.id] = .string(state.texts[field.id] ?? field.value)
            case .choiceField(let field): values[field.id] = .string(state.choices[field.id] ?? field.value)
            case .toggleField(let field): values[field.id] = .bool(state.toggles[field.id] ?? field.value)
            default: break
            }
        }
        return .object(values)
    }

    public var selection: JSONValue {
        guard let collection = page?.collection else { return .object([:]) }
        if selectsMultiple { return .object([collection.id: .array(selectedItems.map { .string($0.id) })]) }
        return .object([collection.id: selectedItem.map { .string($0.id) } ?? .null])
    }
}

public extension PluginPageCollection {
    enum Move: Equatable {
        case up, down
        case left, right
        case pageUp, pageDown
        case home, end
    }
}

public extension PluginCollectionWindow {
    func index(moving move: PluginPageCollection.Move, from index: Int?) -> Int? {
        guard total > 0 else { return nil }
        guard let index, (0..<total).contains(index) else { return 0 }
        switch move {
        case .left: return max(index - 1, 0)
        case .right: return min(index + 1, total - 1)
        case .home: return 0
        case .end: return total - 1
        case .up: return row(from: index, by: -1)
        case .down: return row(from: index, by: 1)
        case .pageUp, .pageDown:
            var moved = index
            for _ in 0..<rows { moved = row(from: moved, by: move == .pageUp ? -1 : 1) }
            return moved
        }
    }

    private func row(from index: Int, by step: Int) -> Int {
        guard let section = sectionIndex(at: index) else { return index }
        let start = sections[section].start
        let count = sections[section].count
        let local = index - start
        let row = local / columns
        let column = local % columns
        let next = row + step
        if next >= 0, next * columns < count {
            return start + min(next * columns + column, count - 1)
        }
        var other = section + step
        while sections.indices.contains(other), sections[other].count == 0 { other += step }
        guard sections.indices.contains(other) else { return index }
        let otherCount = sections[other].count
        let targetRow = step > 0 ? 0 : (otherCount - 1) / columns
        return sections[other].start + min(targetRow * columns + column, otherCount - 1)
    }
}
