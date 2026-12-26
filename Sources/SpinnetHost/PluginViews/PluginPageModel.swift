import AppKit
import Combine
import SpinnetCore

/// Typing never republishes the page: the field already shows it, so it costs
/// no redraw until the Plugin answers.
final class PluginPageModel: ObservableObject {
    struct FocusRequest: Equatable {
        let component: String
        let serial: Int
    }

    struct ScrollRequest: Equatable {
        let position: Int?
        let item: String?
        let atTop: Bool
        let serial: Int
    }

    struct MenuEntry: Equatable {
        let action: PluginPageItemAction
        let title: String
        let isChecked: Bool
        var isEnabled = true
    }

    typealias ClickModifier = PluginPageMemory.ClickModifier

    let activityList: HostActivityListModel
    func setActivityListVisible(_ visible: Bool) { activityList.setVisible(visible) }
    let session: PluginViewSession
    @Published private(set) var page: PluginPage
    /// The AppKit collection drawing the page's List or Grid, which the
    /// model tells what changed rather than republishing the page: a
    /// selection move redraws two cells, not the page.
    weak var collectionDisplay: PageCollectionDisplay?
    private(set) var collectionIsFocused = false
    var selectedItem: String? { memory.selectedItem?.id }
    var selectedItems: [String] { memory.selectedItems.map(\.id) }
    var selectsMultiple: Bool { memory.selectsMultiple }
    func isSelected(_ position: Int) -> Bool { memory.isSelected(position) }
    var selectedPosition: Int? { memory.selectedPosition }
    @Published var isPinned = false
    @Published private(set) var isBusy = false
    @Published private(set) var isPerformingOperation = false
    @Published private(set) var operationProgress: String?
    @Published private(set) var eventError: ActionFailure?
    @Published private(set) var toast: String?
    private(set) var focusRequest: FocusRequest?
    private(set) var scrollRequest: ScrollRequest?
    @Published private(set) var textRevisions: [String: Int] = [:]
    @Published private(set) var focused: String?

    private(set) var memory = PluginPageMemory()
    private(set) var composing: Set<String> = []
    private var requestedRange: (range: Range<Int>, layout: Int)?
    private var pendingReturn: InsertionTargetCapture?
    private var serial = 0
    private var toastCount = 0
    private var targetChanges: AnyCancellable?
    private let environment: PluginViewEnvironment
    func sourcesChanged() { objectWillChange.send() }
    func sourceText(_ id: String) -> HostSourceShown? {
        environment.sources?.shown(component: id, pluginID: session.pluginID)
    }
    private var scrollOffsets: [String: CGFloat] = [:]
    private var carets: [String: () -> PluginPageCaret?] = [:]
    private var focusTargets: [String: WeakFocusTarget] = [:]
    private var unhonouredFocus: String?

    private struct WeakFocusTarget {
        weak var view: PluginPageFocusTarget?
    }
    private var selectionSerial = 0
    var moveKeyIsHeld: () -> Bool = PluginPageModel.liveMoveKeyIsHeld

    /// Whether an input method rather than a keyboard layout is selected,
    /// so a key typed in the collection cannot safely go to the field.
    var inputMethodIsSelected: () -> Bool = PluginPageModel.liveInputMethodIsSelected

    init(session: PluginViewSession, presentation: PluginViewPresentation, page: PluginPage,
         environment: PluginViewEnvironment) {
        self.session = session
        self.page = page
        self.environment = environment
        self.activityList = HostActivityListModel(activities: environment.activities, owner: session.pluginID)
        update(presentation, page: page, newView: true, presentedAnew: true)
        if session.showsInsertionTargets {
            targetChanges = environment.insertionTargets?.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }
        }
    }

    var title: String { page.title }
    var error: ActionFailure? { eventError }
    var repairRoute: PluginViewRepairRoute? { error.flatMap(PluginViewRepairRoute.init) }
    var collection: PluginPageCollection? { page.collection }
    var window: PluginCollectionWindow? { memory.window }

    func item(at position: Int) -> PluginPageItem? { memory.window?.item(at: position) }

    func update(_ presentation: PluginViewPresentation, page next: PluginPage, newView: Bool, presentedAnew: Bool) {
        isBusy = presentation.isBusy
        isPerformingOperation = presentation.isPerformingOperation
        operationProgress = presentation.operationProgress
        eventError = presentation.error
        if newView { apply(next, presentedAnew: presentedAnew) }
        settleRange()
        if newView { requestRangeIfNeeded() }
        settlePendingReturn()
    }

    private func apply(_ next: PluginPage, presentedAnew: Bool) {
        let previous = memory.window
        let id = next.collection?.id
        let anchor = id.flatMap { memory.state.viewports[$0] }.flatMap { viewport in
            previous?.item(at: viewport.lowerBound).map { (id: $0.id, position: viewport.lowerBound) }
        }
        if let id, let anchor { memory.state.scrollAnchors[id] = anchor.id }
        saveCarets()
        let answersRange: Bool
        if case .loadRange? = session.answeredEvent { answersRange = true } else { answersRange = false }
        let selectedBefore = memory.selectedPosition
        let applied = memory.show(next, composing: composing, answersRange: answersRange)
        page = next
        if applied.selectionSettlesAgain { scheduleSelectionSettle(selectionSerial) }
        activityList.setAvailable(next.components.contains { if case .activityList = $0 { return true }; return false })
        let textFields = next.components.filter(\.kind.holdsText).map(\.id)
        for field in textFields where applied.renewed.contains(field) {
            textRevisions[field, default: 0] += 1
        }
        if applied.pageChanged {
            for field in textFields { textRevisions[field, default: 0] += 1 }
            composing = []
        }
        if let collection = next.collection {
            if applied.pageChanged || applied.renewed.contains(collection.id) {
                requestedRange = nil
                collectionDisplay?.reloadCollection()
                if applied.restored, let anchor = memory.state.scrollAnchors[collection.id],
                   let position = memory.window?.position(of: anchor) {
                    requestScroll(to: position, atTop: true)
                } else {
                    requestScroll(to: nil, atTop: true)
                }
            } else {
                collectionDisplay?.reloadCollection()
                if let anchor, let now = memory.window?.position(of: anchor.id), now != anchor.position {
                    requestScroll(to: now, atTop: true)
                } else if selectedBefore != memory.selectedPosition {
                    collectionDisplay?.selectionMoved(from: selectedBefore, to: memory.selectedPosition)
                }
            }
        } else {
            collectionDisplay?.reloadCollection()
        }
        if applied.pageChanged || next.reset == .page || presentedAnew, let focus = memory.state.focus {
            requestFocus(focus)
        } else if let focused, next.component(focused) == nil, let fallback = memory.state.focus {
            requestFocus(fallback)
        }
    }

    private func saveCarets() {
        for (id, read) in carets {
            if let caret = read() { memory.state.carets[id] = caret }
        }
    }

    func text(of field: String) -> String { memory.state.texts[field] ?? "" }

    func caret(of field: String) -> PluginPageCaret? { memory.state.carets[field] }

    func choice(of field: String) -> String { memory.state.choices[field] ?? "" }

    func isOn(_ field: String) -> Bool { memory.state.toggles[field] ?? false }

    func takes(_ text: String, in field: String) -> Bool {
        page.component(field)?.kind != .multilineTextField
            || text.utf8.count <= CollectionsContract.maximumMultilineTextBytes
    }

    /// The field's committed text changed. Composing text is never sent.
    func textChanged(_ field: String, to text: String, caret: PluginPageCaret?) {
        composing.remove(field)
        guard memory.state.texts[field] != nil, memory.state.texts[field] != text else {
            if let caret { memory.state.carets[field] = caret }
            return
        }
        guard memory.setText(text, of: field, caret: caret) else { return }
        eventError = nil
        session.send(.pageFieldChanged(page: page.id, field: field, values: memory.values))
    }

    func compositionChanged(_ field: String, isComposing: Bool) {
        if isComposing { composing.insert(field) } else { composing.remove(field) }
    }

    func choose(_ value: String, in field: String) {
        guard memory.state.choices[field] != value else { return }
        memory.setChoice(value, of: field)
        objectWillChange.send()
        session.send(.pageFieldChanged(page: page.id, field: field, values: memory.values))
    }

    func setToggle(_ on: Bool, in field: String) {
        guard memory.state.toggles[field] != nil, memory.state.toggles[field] != on else { return }
        memory.setToggle(on, of: field)
        objectWillChange.send()
        eventError = nil
        session.flushFieldChanges()
        session.send(.pageFieldChanged(page: page.id, field: field, values: memory.values))
        session.flushFieldChanges()
    }

    func scrollOffset(of field: String) -> CGFloat? { scrollOffsets["\(page.id)/\(field)"] }

    func scrolled(_ field: String, to offset: CGFloat) { scrollOffsets["\(page.id)/\(field)"] = offset }

    func registerCaret(of field: String, _ read: @escaping () -> PluginPageCaret?) { carets[field] = read }

    func didFocus(_ component: String) {
        guard focused != component else { return }
        focused = component
        memory.state.focus = component
        let collectionFocused = component == collection?.id || searchesCollection(component)
        if collectionIsFocused != collectionFocused {
            collectionIsFocused = collectionFocused
            collectionDisplay?.focusChanged()
        }
    }

    private func requestFocus(_ component: String) {
        serial += 1
        focusRequest = FocusRequest(component: component, serial: serial)
        didFocus(component)
        unhonouredFocus = component
        if let view = focusTarget(component), view.window != nil {
            unhonouredFocus = nil
            Self.focus(view)
        }
    }

    func register(_ view: PluginPageFocusTarget) {
        focusTargets[view.component] = WeakFocusTarget(view: view)
        focusTargets = focusTargets.filter { $0.value.view != nil }
    }

    func focusTarget(_ component: String) -> NSView? {
        guard let view = focusTargets[component]?.view, view.component == component else { return nil }
        return view
    }

    func viewAppeared(_ view: PluginPageFocusTarget) {
        guard view.window != nil, unhonouredFocus == view.component || focused == view.component else { return }
        unhonouredFocus = nil
        DispatchQueue.main.async { [weak self] in
            guard self?.focused == view.component else { return }
            Self.focus(view)
        }
    }

    var focusStops: [String] {
        page.components.filter { $0.kind.isInput || [.list, .grid].contains($0.kind) }.map(\.id)
    }

    func moveFocus(from component: String, forward: Bool) {
        let stops = focusStops
        guard !stops.isEmpty else { return }
        let index = stops.firstIndex(of: component) ?? (forward ? -1 : 0)
        let next = (index + (forward ? 1 : stops.count - 1)) % stops.count
        requestFocus(stops[next])
    }

    @discardableResult
    func moveSelection(_ move: PluginPageCollection.Move) -> Bool {
        guard let handled = memory.press(move) else { return false }
        handle(handled)
        return true
    }

    @discardableResult
    func extendSelection(_ move: PluginPageCollection.Move) -> Bool {
        guard let handled = memory.press(move, extending: true) else { return false }
        handle(handled)
        return true
    }

    @discardableResult
    func selectAll() -> Bool {
        guard let handled = memory.selectAll() else { return false }
        handle(handled)
        return true
    }

    func searchFieldKey(_ move: PluginPageCollection.Move, in field: String) -> Bool {
        guard searchesCollection(field) else { return false }
        switch move {
        case .up, .down: return moveSelection(move)
        case .left where collection?.style == .grid,
             .right where collection?.style == .grid: return moveSelection(move)
        default: return false
        }
    }

    func searchesCollection(_ field: String) -> Bool { memory.searches(field) }

    func returnPressed(in field: String) {
        let shown = shownTarget()
        if searchesCollection(field), session.hasPendingFieldChange {
            pendingReturn = shown
            session.flushFieldChanges()
            return
        }
        handle(memory.pressReturn(in: field), shown: shown)
    }

    func returnPressedInCollection() { handle(memory.pressReturn(), shown: shownTarget()) }

    private func settlePendingReturn() {
        guard let shown = pendingReturn, !session.hasPendingFieldChange else { return }
        pendingReturn = nil
        if let failed = session.errorEvent, failed.coalesces { return }
        handle(memory.pressReturn(), shown: shown)
    }

    func copySelection() -> Bool {
        guard let handled = memory.copySelection() else { return false }
        handle(handled, shown: shownTarget())
        return true
    }

    func fieldForTypedKey() -> String? {
        guard !inputMethodIsSelected(), let field = searchField else { return nil }
        requestFocus(field)
        return field
    }

    var searchField: String? {
        for case .textField(let field) in page.components where searchesCollection(field.id) { return field.id }
        return nil
    }

    var hasSeveralTextFields: Bool {
        page.components.filter {
            switch $0 {
            case .textField, .multilineTextField: true
            default: false
            }
        }.count > 1
    }

    func click(_ item: String) {
        guard let position = memory.window?.position(of: item) else { return }
        click(at: position)
    }

    func click(at position: Int, modifier: ClickModifier = .none) {
        handle(memory.click(at: position, modifier: modifier))
    }

    func click(_ item: String, modifier: ClickModifier) {
        guard let position = memory.window?.position(of: item) else { return }
        click(at: position, modifier: modifier)
    }

    func doubleClick(_ item: String) {
        guard let position = memory.window?.position(of: item) else { return }
        doubleClick(at: position)
    }

    func doubleClick(at position: Int) {
        handle(memory.doubleClick(at: position), shown: shownTarget())
    }

    func rightClick(at position: Int) {
        handle(memory.rightClick(at: position))
    }

    func menu(of item: String) -> [MenuEntry] {
        guard let position = memory.window?.position(of: item) else { return [] }
        return menu(at: position)
    }

    func contextMenu(at position: Int) -> [MenuEntry] {
        memory.contextMenu(at: position).map(entry)
    }

    func menu(at position: Int) -> [MenuEntry] {
        memory.itemMenu(at: position).map(entry)
    }

    private func entry(_ entry: PluginPageMemory.MenuEntry) -> MenuEntry {
        MenuEntry(action: entry.action, title: title(of: entry.action), isChecked: entry.isChecked, isEnabled: entry.isEnabled)
    }

    private func title(of action: PluginPageItemAction) -> String {
        action.perform == "selection.replace"
            ? "\(action.title) \(insertionTargetName.map { localized("into \($0)") } ?? Self.noInsertionTarget)"
            : action.title
    }

    func choose(_ action: PluginPageItemAction, on item: String) {
        guard let position = memory.window?.position(of: item) else { return }
        choose(action, at: position)
    }

    func choose(_ action: PluginPageItemAction, at position: Int) {
        handle(memory.choose(action, at: position), shown: shownTarget())
    }

    func chooseAlone(_ action: PluginPageItemAction, at position: Int) {
        handle(memory.chooseAlone(action, at: position), shown: shownTarget())
    }

    private func handle(_ handled: PluginPageMemory.Handled, shown: InsertionTargetCapture = .notShown) {
        if let focus = handled.focus { requestFocus(focus) }
        switch handled.redraw {
        case .none: break
        case .moved(let from, let to): collectionDisplay?.selectionMoved(from: from, to: to)
        case .all: collectionDisplay?.selectionChanged()
        }
        if let position = handled.reveal {
            requestScroll(to: position, atTop: false)
            if collectionDisplay == nil { memory.reveal(position) }
        }
        if handled.asksForRange { requestRangeIfNeeded() }
        if handled.settling {
            selectionSerial += 1
            scheduleSelectionSettle(selectionSerial)
        }
        if let gesture = handled.gesture {
            eventError = nil
            if let settled = handled.selectionChanged { session.send(settled) }
            switch gesture {
            case .perform(let operation):
                session.perform(operation, insertionTarget: operation.perform == "selection.replace" ? shown : .notShown)
            case .deliver(let event):
                session.send(event, insertionTarget: shown)
            }
        } else if let submitted = handled.submitted {
            if let settled = handled.selectionChanged { session.send(settled) }
            session.send(submitted, insertionTarget: shown)
        }
    }

    func choose(_ action: PluginPageAction) {
        eventError = nil
        settleSelectionNow()
        switch action.kind {
        case .event(let id, _):
            session.send(.pageActionChosen(page: page.id, action: id, values: memory.values, selection: memory.selection),
                         insertionTarget: shownTarget())
        case .perform(let operation):
            let shown = operation.perform == "selection.replace" ? capture() : .notShown
            session.perform(operation, insertionTarget: shown)
        }
    }

    func chooseCancel(of progress: PluginPageProgress) {
        guard let cancel = progress.cancel, progress.offersCancel else { return }
        eventError = nil
        session.send(.pageActionChosen(page: page.id, action: cancel.id, values: memory.values, selection: memory.selection),
                     insertionTarget: shownTarget())
    }

    func imageState(of request: PageImageRequest) -> PageImageState {
        guard let images = environment.images else { return .failed(localized("Images are not available")) }
        return images.state(of: request, in: session)
    }

    func retryImage(_ request: PageImageRequest) {
        environment.images?.retry(request, in: session)
    }

    func imagesChanged() { objectWillChange.send() }

    func open(_ url: URL) {
        session.perform(RequestedHostOperation(perform: "open.url", input: .string(url.absoluteString)),
                        insertionTarget: .notShown)
    }

    @discardableResult
    func collectionMeasured(itemsWidth: CGFloat, visibleRows: Int) -> Bool {
        guard memory.window != nil else { return false }
        return memory.fitCollection(itemsWidth: Double(itemsWidth), visibleRows: visibleRows)
    }

    func viewportChanged(_ viewport: Range<Int>) {
        guard memory.window != nil else { return }
        memory.setViewport(viewport)
        requestRangeIfNeeded()
    }

    private func requestScroll(to position: Int?, atTop: Bool) {
        serial += 1
        let request = ScrollRequest(position: position, item: position.flatMap { memory.window?.item(at: $0)?.id },
                                    atTop: atTop, serial: serial)
        scrollRequest = request
        collectionDisplay?.scroll(to: request)
    }

    private func requestRangeIfNeeded() {
        guard let collection, let window = memory.window, window.isWindowed, let range = memory.missingRange else { return }
        if session.isDispatched(where: Self.isLoadRange) { return }
        if requestedRange?.range == range, session.isPending(where: Self.isLoadRange) { return }
        requestedRange = (range, window.layoutRevision)
        session.send(.loadRange(page: page.id, collection: collection.id, start: range.lowerBound, count: range.count))
    }

    private func settleRange() {
        guard let requested = requestedRange, !session.isPending(where: Self.isLoadRange) else { return }
        requestedRange = nil
        if memory.window?.layoutRevision == requested.layout { memory.settleRange(requested.range) }
        requestRangeIfNeeded()
    }

    private static func isLoadRange(_ event: PluginViewEvent) -> Bool {
        if case .loadRange = event { return true }
        return false
    }

    private func scheduleSelectionSettle(_ serial: Int) {
        environment.schedule(ScriptedActionBudgets.selectionChangeSettle) { [weak self] in
            guard let self, self.selectionSerial == serial, self.memory.isSettlingSelection else { return }
            if self.moveKeyIsHeld() { return self.scheduleSelectionSettle(serial) }
            self.settleSelectionNow()
        }
    }

    private func settleSelectionNow() {
        if let event = memory.settleSelection() { session.send(event) }
    }

    private static let moveKeys: [CGKeyCode] = [123, 124, 125, 126, 116, 121, 115, 119]

    static func liveMoveKeyIsHeld() -> Bool {
        moveKeys.contains { CGEventSource.keyState(.combinedSessionState, key: $0) }
    }

    var showsInsertionTargets: Bool { session.showsInsertionTargets && environment.insertionTargets != nil }
    var insertionTargetApp: InsertionTargetApp? { environment.insertionTargets?.current }
    var insertionTargetName: String? { insertionTargetApp?.name }

    var insertionTargetLine: String? {
        guard showsInsertionTargets, page.drawsInsertionTarget else { return nil }
        return insertionTargetName.map { localized("Inserts into \($0)") } ?? Self.noInsertionTarget
    }

    func insertionTargetLabel(of action: PluginPageAction) -> String? {
        guard showsInsertionTargets, case .perform(let operation) = action.kind, operation.perform == "selection.replace" else {
            return nil
        }
        return insertionTargetName.map { localized("into \($0)") } ?? Self.noInsertionTarget
    }

    static let noInsertionTarget = PluginViewModel.noInsertionTarget

    private func capture() -> InsertionTargetCapture {
        guard showsInsertionTargets, let targets = environment.insertionTargets else { return .notShown }
        return targets.capture()
    }

    private func shownTarget() -> InsertionTargetCapture {
        page.drawsInsertionTarget ? capture() : .notShown
    }

    func showToast(_ text: String) {
        toast = text
        toastCount += 1
        let shown = toastCount
        environment.schedule(PluginViewModel.toastDuration) { [weak self] in
            guard let self, self.toastCount == shown else { return }
            self.toast = nil
        }
    }

    func repair() {
        guard let route = repairRoute else { return }
        environment.repair(route, session.pluginID)
    }

    func close() { session.close() }

    func accessibilityLabel(of item: PluginPageItem) -> String {
        [item.title, item.subtitle, item.accessory].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func accessibilityActions(of item: String) -> [String] {
        menu(of: item).map(Self.accessibilityName)
    }

    static func accessibilityName(of entry: MenuEntry) -> String {
        guard entry.action.toggle != nil else { return entry.title }
        return "\(entry.title), \(entry.isChecked ? localized("checked") : localized("not checked"))"
    }

    static var placeholderLabel: String { localized("Loading") }

    var selectionAccessibilityValue: String? {
        guard memory.selectsMultiple else { return nil }
        let count = memory.selectedItems.count
        return count == 1 ? localized("1 item selected") : localized("\(count) items selected")
    }

    var collectionLabel: String {
        if let field = searchField, case .textField(let declared)? = page.component(field) {
            return localized("\(declared.title) results")
        }
        return page.title
    }

    static func liveInputMethodIsSelected() -> Bool { HostInputSource.isInputMethodSelected() }
}

protocol PageCollectionDisplay: AnyObject {
    func reloadCollection()
    func selectionMoved(from: Int?, to: Int?)
    func selectionChanged()
    func scroll(to request: PluginPageModel.ScrollRequest)
    func focusChanged()
}
