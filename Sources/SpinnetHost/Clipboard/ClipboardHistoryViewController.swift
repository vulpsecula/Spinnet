import AppKit
import SpinnetCore

final class ClipboardHistoryViewController: HostViewController {
    struct Actions {
        let openPrivacy: () -> Void
        let openPluginSettings: () -> Void
        let openIgnoredApplications: () -> Void
        let clearHistory: (@escaping (String?) -> Void) -> Void
        var restore: (UUID, Bool) -> Void = { _, _ in }
        var open: (ClipboardHistoryCopy) -> Void = { _ in }
        var toggle: (ClipboardHistoryCopy) -> Void = { _ in }
        var loadPreview: ((UUID) async -> NSImage?)?
        var deleteCopies: (Set<UUID>, @escaping (String?) -> Void) -> Void = { $1(nil) }
        var close: () -> Void = {}
        var retentionDays: () -> Int? = { nil }
    }

    private let model: ClipboardHistoryWindowModel
    private let actions: Actions
    private let content = ClipboardHistoryContentView()
    private var busy = false
    private var managementError: String?
    private var selection = Set<UUID>()
    private var selectionIndexAfterDelete: Int?
    private var browsing = ClipboardHistoryBrowsing()
    private var shown: [ClipboardHistoryCopy] = []
    private var lastSnapshot: ClipboardHistorySnapshot?
    private var lastFocusRequest: Int
    private var needsListFocus = false
    private var needsReconciliation = true

    init(model: ClipboardHistoryWindowModel, actions: Actions) {
        self.model = model
        self.actions = actions
        lastFocusRequest = model.listFocusRequests
        super.init(nibName: nil, bundle: nil)
        observe(model)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() { view = content }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.titleBar.onClose = actions.close
        content.titleBar.onTogglePin = { [weak self] in self?.model.isPinned.toggle() }
        content.onManageAccess = actions.openPluginSettings
        content.onPrivacy = actions.openPrivacy
        let header = content.header
        header.onBrowsingChange = { [weak self] in self?.changeBrowsing($0) }
        header.onSubmit = { [weak self] in self?.pasteSelection() }
        header.onRefresh = { [weak self] in self?.model.refresh() }
        content.footer.onClear = { [weak self] in self?.confirmClearHistory() }
        header.onIgnoredApplications = actions.openIgnoredApplications
        header.onPluginSettings = actions.openPluginSettings
        header.onPrivacy = actions.openPrivacy
        let list = content.list
        list.onSelectionChange = { [weak self] ids in
            self?.selection = ids
            self?.updateFooter()
        }
        list.onPaste = { [weak self] in self?.pasteSelection() }
        list.onToggle = { [weak self] in self?.toggleSelection() ?? false }
        list.onDelete = { [weak self] in
            guard let self, !self.selection.isEmpty else { return false }
            self.delete(self.selection)
            return true
        }
        list.onOpen = actions.open
        list.onMenu = { [weak self] in self?.menu(for: $0) }
        list.onLoadMore = { [weak self] in self?.model.loadMore() }
        list.loadPreview = actions.loadPreview
        applyModelState()
    }

    private func confirmClearHistory() {
        guard !busy, let window = view.window else { return }
        ClipboardHistoryClearConfirmation.present(over: window) { [weak self] in
            guard let self else { return }
            self.run(self.actions.clearHistory)
        }
    }

    override func applyModelState() {
        let pinned = model.isPinned
        content.titleBar.pin = .init(isPinned: pinned, label: PluginViewModel.pinLabel(pinned),
                                    help: pinned ? localized("Unpin") : localized("Keep this view open"))
        let snapshot = model.snapshot
        let copies = snapshot?.copies ?? []
        if lastSnapshot != snapshot {
            lastSnapshot = snapshot
            needsReconciliation = true
        }
        if lastFocusRequest != model.listFocusRequests {
            lastFocusRequest = model.listFocusRequests
            needsListFocus = true
        }
        if needsReconciliation {
            needsReconciliation = false
            shown = browsing.apply(to: copies)
            if snapshot != nil {
                if browsing.needsEveryPage { model.loadEveryPage() }
                reconcileSelection()
            }
        }
        content.header.update(browsing: browsing, applications: ClipboardHistoryBrowsing.applications(in: copies),
                              bundleIDs: ClipboardHistoryBrowsing.applicationBundleIDs(in: copies), busy: busy)
        var banner: String?
        let body: ClipboardHistoryContentView.Body
        if model.isLoading {
            body = .loading
        } else if let error = model.error {
            body = .message(error, manageAccess: model.accessDenied)
        } else if let snapshot {
            switch snapshot.state {
            case .off: banner = localized("Collection is off. Retained entries remain readable until they expire.")
            case .paused: banner = localized("Collection is paused. No new entries are collected.")
            case .collecting: break
            }
            if snapshot.entries.isEmpty {
                body = .message(snapshot.state == .collecting
                    ? localized("No retained entries. Copy text, an image, rich text, a file, or other content, then refresh.")
                    : localized("No retained entries. Enable or resume collection in Privacy Settings to collect new copies."),
                    manageAccess: false)
            } else {
                body = .list
            }
        } else {
            body = .none
        }
        let list = content.list
        if case .list = body {
            list.update(copies: shown, selection: selection, loadingMore: model.isLoadingMore,
                        mayLoadMore: model.canLoadMore && !model.isLoadingMore && !browsing.needsEveryPage)
        } else {
            if content.window?.firstResponder === list.table { needsListFocus = true }
            list.update(copies: [], selection: [], loadingMore: false, mayLoadMore: false)
        }
        content.update(body: body, banner: banner, managementError: managementError)
        updateFooter()
        if case .list = body, needsListFocus, content.window?.makeFirstResponder(list.table) == true {
            needsListFocus = false
        }
    }

    private func changeBrowsing(_ value: ClipboardHistoryBrowsing) {
        browsing = value
        needsReconciliation = true
        applyModelState()
    }

    private func reconcileSelection() {
        selection.formIntersection(shown.map(\.id))
        guard selection.isEmpty, !shown.isEmpty else { return }
        let index = min(selectionIndexAfterDelete ?? 0, shown.count - 1)
        selectionIndexAfterDelete = nil
        selection = [shown[index].id]
        let search = content.header.search
        if search.currentEditor() == nil, content.window?.firstResponder !== search { needsListFocus = true }
    }

    private func updateFooter() {
        guard let snapshot = model.snapshot else { return }
        let count = snapshot.copies.count
        let entries: String
        switch (browsing.isFiltering, model.canLoadMore) {
        case (true, false): entries = localized("\(shown.count) of \(count) entries")
        case (true, true): entries = localized("\(shown.count) of \(count) entries loaded")
        case (false, false): entries = localized("\(count) entries")
        case (false, true): entries = localized("\(count) entries loaded")
        }
        let state: String = switch snapshot.state {
        case .collecting: localized("Collecting")
        case .paused: localized("Paused")
        case .off: localized("Off")
        }
        var parts = [state, entries]
        if selection.count > 1 { parts.append(localized("\(selection.count) selected")) }
        if let days = actions.retentionDays() {
            parts.append(days == 1 ? localized("kept 1 day") : localized("kept \(days) days"))
        }
        content.footer.update(state: snapshot.state, summary: parts.joined(separator: localized(", ")), busy: busy)
        content.needsLayout = true
    }

    private func toggleSelection() -> Bool {
        guard selection.count == 1, let copy = shown.first(where: { $0.id == selection.first }),
              ClipboardHistoryDetail.opens(copy) else { return false }
        actions.toggle(copy)
        return true
    }

    private func pasteSelection() {
        if selection.count == 1, let id = selection.first { actions.restore(id, true) }
    }

    private func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty, !busy else { return }
        selectionIndexAfterDelete = shown.firstIndex { ids.contains($0.id) }
        run { actions.deleteCopies(ids, $0) }
    }

    private func run(_ operation: (@escaping (String?) -> Void) -> Void) {
        guard !busy else { return }
        busy = true
        managementError = nil
        applyModelState()
        operation { [weak self] error in
            guard let self else { return }
            self.busy = false
            self.managementError = error
            self.model.refresh()
        }
    }

    private func menu(for ids: Set<UUID>) -> NSMenu? {
        guard !ids.isEmpty else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        if ids.count == 1, let id = ids.first {
            if let copy = shown.first(where: { $0.id == id }), ClipboardHistoryDetail.opens(copy) {
                menu.addItem(ClipboardHistoryMenuAction(localized("Open")) { [weak self] in self?.actions.open(copy) })
                menu.addItem(.separator())
            }
            menu.addItem(ClipboardHistoryMenuAction(localized("Paste")) { [weak self] in self?.actions.restore(id, true) })
            menu.addItem(ClipboardHistoryMenuAction(localized("Copy to Clipboard")) { [weak self] in self?.actions.restore(id, false) })
            menu.addItem(.separator())
        }
        let delete = ClipboardHistoryMenuAction(ids.count == 1 ? localized("Delete") : localized("Delete \(ids.count) Entries")) {
            [weak self] in self?.delete(ids)
        }
        menu.addItem(delete)
        return menu
    }
}

private final class ClipboardHistoryMenuAction: NSMenuItem {
    private let perform: () -> Void

    init(_ title: String, perform: @escaping () -> Void) {
        self.perform = perform
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("Not supported") }

    @objc private func invoke() { perform() }
}
