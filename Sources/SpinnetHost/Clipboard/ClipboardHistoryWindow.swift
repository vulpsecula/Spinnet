import AppKit
import SpinnetWindowing
import Combine
import SwiftUI
import SpinnetCore

/// Host-rendered browsing state. Refreshes call the same public broker as the
/// Plugin invocation; the window never holds a store or a helper connection.
/// Later pages are appended, so sorting and filtering see every loaded copy.
final class ClipboardHistoryWindowModel: ObservableObject {
    /// Stops a filter from paging an unbounded history into memory.
    static let maximumLoadedCopies = 1_000

    @Published private(set) var snapshot: ClipboardHistorySnapshot?
    @Published private(set) var error: String?
    @Published private(set) var accessDenied = false
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published var isPinned = false
    /// Counts requests to give the list the keyboard, such as when a detail
    /// opened from it closes.
    @Published private(set) var listFocusRequests = 0

    func focusList() { listFocusRequests += 1 }
    private let queryQueue = DispatchQueue(label: "com.spinnet.clipboard-history-query", qos: .userInitiated)
    private var queryRevision = UUID()
    private var queuedQuery: (id: UUID, offset: Int, append: Bool)?
    private var querying = false
    private var loadingEveryPage = false
    private var expiration: DispatchWorkItem?
    private let query: (Int) throws -> ClipboardHistorySnapshot

    init(query: @escaping (Int) throws -> ClipboardHistorySnapshot) { self.query = query }

    var canLoadMore: Bool {
        snapshot?.nextOffset != nil && (snapshot?.copies.count ?? 0) < Self.maximumLoadedCopies
    }

    func refresh() {
        discardSnapshot()
        error = nil
        accessDenied = false
        isLoading = true
        queuedQuery = (queryRevision, 0, false)
        runNextQuery()
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, canLoadMore, let next = snapshot?.nextOffset else { return }
        isLoadingMore = true
        queuedQuery = (queryRevision, next, true)
        runNextQuery()
    }

    /// Keeps appending pages until the history or the loading bound runs out.
    func loadEveryPage() {
        loadingEveryPage = true
        loadMore()
    }

    /// The broker can wait behind disk writes. Never do that on the main thread;
    /// coalesce refreshes and reject responses invalidated by close/revocation.
    private func runNextQuery() {
        guard !querying, let request = queuedQuery else { return }
        queuedQuery = nil
        querying = true
        queryQueue.async { [self] in
            let result = Result { try query(request.offset) }
            DispatchQueue.main.async { [self] in
                querying = false
                if queryRevision == request.id { apply(result, append: request.append) }
                runNextQuery()
            }
        }
    }

    private func apply(_ response: Result<ClipboardHistorySnapshot, Error>, append: Bool) {
        isLoading = false
        isLoadingMore = false
        do {
            var result = try response.get()
            if append, let snapshot { result = snapshot.appending(result) }
            if let expiry = result.expiresAt {
                guard expiry > Date() else {
                    discardSnapshot()
                    error = localized("Entries expired. Refresh to see retained history.")
                    return
                }
                expiration?.cancel()
                let task = DispatchWorkItem { [weak self] in
                    self?.discardSnapshot()
                    self?.error = localized("Entries expired. Refresh to see retained history.")
                }
                expiration = task
                DispatchQueue.main.asyncAfter(deadline: .now() + expiry.timeIntervalSinceNow, execute: task)
            }
            snapshot = result
            if loadingEveryPage { canLoadMore ? loadMore() : (loadingEveryPage = false) }
        }
        catch {
            loadingEveryPage = false
            accessDenied = (error as? PluginHostServiceError) == .capabilityDenied(.readClipboardHistory)
            self.error = accessDenied ? localized("Clipboard History access is not granted to this Plugin.") : error.localizedDescription
        }
    }

    func discardSnapshot() {
        queryRevision = UUID()
        queuedQuery = nil
        isLoading = false
        isLoadingMore = false
        loadingEveryPage = false
        expiration?.cancel()
        expiration = nil
        snapshot = nil
    }
    deinit { expiration?.cancel() }
}

struct ClipboardHistoryView: View {
    @ObservedObject var model: ClipboardHistoryWindowModel
    let openPrivacy: () -> Void
    let openPluginSettings: () -> Void
    let openIgnoredApplications: () -> Void
    let clearHistory: (@escaping (String?) -> Void) -> Void
    /// Restores a copy to the clipboard; `true` also pastes it into the previous app.
    var restore: (UUID, _ paste: Bool) -> Void = { _, _ in }
    /// Opens a copy's detail window: an image to zoom, or text to edit.
    var open: (ClipboardHistoryCopy) -> Void = { _ in }
    /// Space: opens the copy's detail, or closes it when it is open.
    var toggle: (ClipboardHistoryCopy) -> Void = { _ in }
    /// Reads a row's image preview from the copy's payload.
    var loadPreview: ((UUID) async -> NSImage?)?
    var deleteCopies: (Set<UUID>, @escaping (String?) -> Void) -> Void = { $1(nil) }
    /// Closes the window, as its title bar's Close does.
    var close: () -> Void = {}
    @State private var busy = false
    @State private var managementError: String?
    @State private var selection = Set<UUID>()
    /// After a delete, the row that took the first deleted row's place.
    @State private var selectionIndexAfterDelete: Int?
    @State private var browsing = ClipboardHistoryBrowsing()
    private enum Focus { case search, list }
    @FocusState private var focus: Focus?

    private var copies: [ClipboardHistoryCopy] { model.snapshot?.copies ?? [] }
    private var shown: [ClipboardHistoryCopy] { browsing.apply(to: copies) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The title bar every Host window that carries a Plugin shares (#141).
            SwiftUIHostTitleBar(title: localized("Clipboard History"), closeLabel: localized("Close"), close: close,
                         pin: .init(isPinned: model.isPinned, label: PluginViewModel.pinLabel(model.isPinned),
                                    help: model.isPinned ? localized("Unpin") : localized("Keep this view open"),
                                    toggle: { model.isPinned.toggle() }))
            header.padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 10)
            Divider()
            if let managementError {
                Label(managementError, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            content
        }
        .frame(minWidth: 560, minHeight: 420)
        .onChange(of: browsing) { _ in
            if browsing.needsEveryPage { model.loadEveryPage() }
            reconcileSelection()
        }
        .onChange(of: model.snapshot) { _ in
            if browsing.needsEveryPage { model.loadEveryPage() }
            reconcileSelection()
        }
        .onChange(of: model.listFocusRequests) { _ in focus = .list }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Phosphor(.magnifyingGlass, size: 14).foregroundStyle(.secondary)
                    TextField(localized("Search"), text: $browsing.text)
                        .textFieldStyle(.plain)
                        .focused($focus, equals: .search)
                        .onSubmit { pasteSelection() }
                    if !browsing.text.isEmpty {
                        Button { browsing.text = "" } label: { Phosphor(.xCircle.weight(.fill), size: 15) }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help(localized("Clear Search"))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(PluginFieldBox(accent: nil, focused: false))
                if busy { ProgressView().controlSize(.small) }
                Button { model.refresh() } label: { Phosphor(.arrowsClockwise, size: 15) }
                    .help(localized("Refresh"))
                    .keyboardShortcut("r", modifiers: .command)
                Menu {
                    Button(localized("Clear History…")) {
                        run { clearHistory($0) }
                    }.disabled(busy)
                    Button(localized("Ignored Applications…"), action: openIgnoredApplications)
                    Divider()
                    Button(localized("Plugin Settings…"), action: openPluginSettings)
                    Button(localized("Privacy Settings…"), action: openPrivacy)
                } label: { Phosphor(.dotsThreeCircle, size: 17) }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(localized("More"))
            }
            HStack(spacing: 12) {
                Picker(localized("Type"), selection: $browsing.kind) {
                    ForEach(ClipboardHistoryBrowsing.Kind.allCases) { Text($0.title).tag($0) }
                }
                Picker(localized("App"), selection: $browsing.application) {
                    Text(localized("All Applications")).tag(String?.none)
                    let applications = ClipboardHistoryBrowsing.applications(in: copies)
                    if !applications.isEmpty { Divider() }
                    ForEach(applications, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                Picker(localized("Sort"), selection: $browsing.sort) {
                    ForEach(ClipboardHistoryBrowsing.Sort.allCases) { Text($0.title).tag($0) }
                }
                Spacer(minLength: 0)
                if browsing != ClipboardHistoryBrowsing() {
                    Button(localized("Reset")) { browsing = ClipboardHistoryBrowsing() }.buttonStyle(.link)
                }
            }
            .pickerStyle(.menu).fixedSize().controlSize(.small)
        }
    }

    @ViewBuilder private var content: some View {
        if model.isLoading {
            ProgressView(localized("Loading Clipboard History…")).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.error {
            VStack(spacing: 10) {
                Text(error).foregroundStyle(.secondary)
                if model.accessDenied { Button(localized("Manage Access in Library…"), action: openPluginSettings) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let snapshot = model.snapshot {
            if snapshot.state != .collecting {
                HStack {
                    Label(snapshot.state == .off
                          ? localized("Collection is off. Retained entries remain readable until they expire.")
                          : localized("Collection is paused. No new entries are collected."), systemImage: "pause.circle")
                    Spacer()
                    Button(localized("Open Privacy Settings…"), action: openPrivacy)
                }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
            }
            if snapshot.entries.isEmpty {
                Text(snapshot.state == .collecting
                     ? localized("No retained entries. Copy text, an image, rich text, a file, or other content, then refresh.")
                     : localized("No retained entries. Enable or resume collection in Privacy Settings to collect new copies."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
                Divider()
                footer(snapshot)
            }
        } else {
            Spacer()
        }
    }

    private var list: some View {
        let shown = shown
        return List(selection: $selection) {
            ForEach(shown) { copy in
                ClipboardHistoryCopyRow(copy: copy, open: ClipboardHistoryDetail.opens(copy) ? { open(copy) } : nil,
                                        isSelected: selection.contains(copy.id), loadPreview: loadPreview)
            }
            if model.isLoadingMore {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
            } else if model.canLoadMore, !browsing.needsEveryPage {
                // Reaching the end of what is loaded pages in the next copies.
                Color.clear.frame(height: 1).onAppear { model.loadMore() }
            }
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if ids.count == 1, let id = ids.first {
                if let copy = copies.first(where: { $0.id == id }), ClipboardHistoryDetail.opens(copy) {
                    Button(localized("Open")) { open(copy) }
                    Divider()
                }
                Button(localized("Paste")) { restore(id, true) }
                Button(localized("Copy to Clipboard")) { restore(id, false) }
                Divider()
            }
            if !ids.isEmpty {
                Button(ids.count == 1 ? localized("Delete") : localized("Delete \(ids.count) Entries")) { delete(ids) }
            }
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first { restore(id, true) }
        }
        .modifier(ListKeys(openSelection: openSelection, deleteSelection: {
            guard !selection.isEmpty else { return false }
            delete(selection)
            return true
        }))
        .focused($focus, equals: .list)
        .overlay {
            if shown.isEmpty, !model.isLoadingMore { Text(localized("No entries match.")).foregroundStyle(.secondary) }
        }
        .onAppear { reconcileSelection() }
    }

    private func footer(_ snapshot: ClipboardHistorySnapshot) -> some View {
        HStack(spacing: 10) {
            // Collection state reads at the foot: green collecting, orange
            // paused, grey off. Settings own turning it on.
            Circle()
                .fill(snapshot.state == .collecting ? Color.green : snapshot.state == .paused ? Color.orange : Color.gray)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            if selection.count > 0 {
                Button(role: .destructive) { delete(selection) } label: {
                    Label(selection.count == 1 ? localized("Delete") : localized("Delete \(selection.count)"), systemImage: "trash")
                }.disabled(busy)
            }
            if selection.count == 1 { Button(localized("Paste")) { pasteSelection() } }
        }
        .font(.caption).controlSize(.small)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var summary: String {
        var parts: [String]
        switch (browsing.isFiltering, model.canLoadMore) {
        case (true, false): parts = [localized("\(shown.count) of \(copies.count) entries")]
        case (true, true): parts = [localized("\(shown.count) of \(copies.count) entries loaded")]
        case (false, false): parts = [localized("\(copies.count) entries")]
        case (false, true): parts = [localized("\(copies.count) entries loaded")]
        }
        switch model.snapshot?.state {
        case .collecting?: parts.insert(localized("Collecting"), at: 0)
        case .paused?: parts.insert(localized("Paused"), at: 0)
        case .off?: parts.insert(localized("Off"), at: 0)
        case nil: break
        }
        if selection.count > 1 { parts.append(localized("\(selection.count) selected")) }
        parts.append(localized("Double-click or Return to paste · ⌘⌫ to delete"))
        return parts.joined(separator: " · ")
    }

    /// Space opens the selected copy and closes it again, as Quick Look does
    /// in Finder.
    private func openSelection() -> Bool {
        guard selection.count == 1, let copy = copies.first(where: { $0.id == selection.first }),
              ClipboardHistoryDetail.opens(copy) else { return false }
        toggle(copy)
        return true
    }

    private func pasteSelection() {
        if selection.count == 1, let id = selection.first { restore(id, true) }
    }

    private func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty, !busy else { return }
        selectionIndexAfterDelete = shown.firstIndex { ids.contains($0.id) }
        run { deleteCopies(ids, $0) }
    }

    private func run(_ operation: (@escaping (String?) -> Void) -> Void) {
        busy = true
        managementError = nil
        operation { error in
            busy = false
            managementError = error
            model.refresh()
        }
    }

    /// Keeps the selection on rows that are still shown; with none left, selects
    /// the row where the user was working so the keyboard keeps a target. A
    /// search in progress keeps its focus: Return there pastes the selection.
    private func reconcileSelection() {
        // While a refresh is in flight there is nothing to reconcile against.
        guard model.snapshot != nil else { return }
        let shown = shown
        let visible = Set(shown.map(\.id))
        selection.formIntersection(visible)
        guard selection.isEmpty, !shown.isEmpty else { return }
        let index = min(selectionIndexAfterDelete ?? 0, shown.count - 1)
        selectionIndexAfterDelete = nil
        selection = [shown[index].id]
        if focus != .search { focus = .list }
    }
}

/// The list's keys: Space opens or closes the selected copy, and
/// Command-Delete deletes the selection. Delete alone does nothing, so a
/// stray key press cannot remove history.
private struct ListKeys: ViewModifier {
    let openSelection: () -> Bool
    let deleteSelection: () -> Bool

    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content
                .onKeyPress(.space) { openSelection() ? .handled : .ignored }
                .onKeyPress(phases: .down) { press in
                    // The Delete key sends U+007F, not `KeyEquivalent.delete`.
                    guard press.modifiers == .command, [KeyEquivalent.delete, KeyEquivalent("\u{7f}")].contains(press.key)
                    else { return .ignored }
                    return deleteSelection() ? .handled : .ignored
                }
        } else {
            content
        }
    }
}

final class ClipboardHistoryWindow: NSWindowController, NSWindowDelegate {
    let model: ClipboardHistoryWindowModel
    let pluginID: PluginID
    private let pins: PluginViewPins
    private var pinWatch: AnyCancellable?
    private var screenObserver: NSObjectProtocol?
    private var isPasting = false
    private let grants: PluginCapabilityGrantStore
    private var observer: UUID?
    private let restoration: (UUID) throws -> [ClipboardHistoryRestoredItem]
    private let saveText: (UUID, String, _ asNew: Bool, @escaping (String?) -> Void) -> Void
    private var details: [UUID: ClipboardHistoryDetailWindow] = [:]
    /// Copies whose detail is being read, so a second Space does not open
    /// another window for the same copy.
    private var opening: Set<UUID> = []
    private let previews = NSCache<NSUUID, NSImage>()
    private let previewQueue = DispatchQueue(label: "com.spinnet.clipboard-history-preview", qos: .userInitiated)
    private let notify: (String) -> Void
    private let paster: ClipboardHistoryPaster
    private let restoreQueue = DispatchQueue(label: "com.spinnet.clipboard-history-restore", qos: .userInitiated)
    /// The app a paste goes to: whichever other app was active most recently.
    private(set) var previousApplication: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?

    init(pluginID: PluginID, pins: PluginViewPins = PluginViewPins(defaults: nil),
         grants: PluginCapabilityGrantStore, query: @escaping (Int) throws -> ClipboardHistorySnapshot,
         restoration: @escaping (UUID) throws -> [ClipboardHistoryRestoredItem],
         openPrivacy: @escaping () -> Void, openPluginSettings: @escaping () -> Void,
         openIgnoredApplications: @escaping () -> Void,
         clearHistory: @escaping (@escaping (String?) -> Void) -> Void,
         deleteCopies: @escaping (Set<UUID>, @escaping (String?) -> Void) -> Void,
         saveText: @escaping (UUID, String, _ asNew: Bool, @escaping (String?) -> Void) -> Void = { $3(nil) },
         notify: @escaping (String) -> Void,
         paster: ClipboardHistoryPaster = ClipboardHistoryPaster()) {
        self.pluginID = pluginID
        self.pins = pins
        self.grants = grants
        self.restoration = restoration
        self.saveText = saveText
        self.notify = notify
        self.paster = paster
        model = ClipboardHistoryWindowModel(query: query)
        model.isPinned = pins.isPinned(pluginID)
        let window = ClipboardHistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 620),
                              styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = localized("Clipboard History")
        // The title bar is the Host's own, drawn by the view.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false
        window.delegate = self
        let hosting = NSHostingView(rootView: ClipboardHistoryView(model: model, openPrivacy: openPrivacy,
            openPluginSettings: openPluginSettings, openIgnoredApplications: openIgnoredApplications, clearHistory: clearHistory,
            restore: { [weak self] id, paste in self?.restore(id, paste: paste) },
            open: { [weak self] copy in self?.open(copy) },
            toggle: { [weak self] copy in self?.toggle(copy) },
            loadPreview: { [weak self] copyID in await self?.preview(of: copyID) }, deleteCopies: deleteCopies,
            close: { [weak window] in window?.performClose(nil) }))
        // The view draws its own title bar from the top edge: without this
        // the hidden title bar's safe area left a blank strip above it.
        if #available(macOS 13.3, *) { hosting.safeAreaRegions = [] }
        window.contentView = hosting
        window.center()
        window.isFloatingPanel = model.isPinned
        window.level = model.isPinned ? .floating : .normal
        pinWatch = model.$isPinned.dropFirst().removeDuplicates().sink { [weak self] pinned in
            guard let self else { return }
            window.isFloatingPanel = pinned
            window.level = pinned ? .floating : .normal
            self.details.values.forEach { $0.floats = pinned }
            pins.setPinned(pinned, for: pluginID)
            if pinned { self.rememberGeometry() }
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.window?.isVisible == true else { return }
            self.constrainGeometry()
        }
        observer = grants.observeChanges { [weak self] in
            if Thread.isMainThread { self?.refreshIfVisible() }
            else { DispatchQueue.main.async { [weak self] in self?.refreshIfVisible() } }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self?.previousApplication = app
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Pasting leaves a pinned history open, handing the keyboard back to
    /// the most recently active external App.
    private func put(_ items: [ClipboardHistoryRestoredItem], paste: Bool) {
        guard paste else {
            notify(paster.write(items) ? localized("Copied to the clipboard") : localized("The clipboard could not be updated"))
            return
        }
        isPasting = true
        if model.isPinned {
            details.values.forEach { $0.close() }
        } else {
            close()
        }
        paster.paste(items, into: previousApplication) { [weak self] message in
            self?.isPasting = false
            if let message { self?.notify(message) }
        }
    }

    deinit {
        if let observer { grants.removeChangeObserver(observer) }
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }
    func refreshIfVisible() {
        model.discardSnapshot()
        if window?.isVisible == true { model.refresh() }
    }
    func windowWillClose(_ notification: Notification) {
        rememberGeometry()
        model.discardSnapshot()
        // A detail belongs to the history it was opened from.
        details.values.forEach { $0.close() }
    }
    func present() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApplication = front
        }
        if window?.isVisible != true {
            if model.isPinned, let geometry = pins.geometry(for: pluginID) {
                window?.setFrame(PluginPanelLayout.constrain(geometry.frame, to: PluginPanelScreen.current()), display: false)
            } else {
                window?.setContentSize(NSSize(width: 640, height: 620))
                window?.center()
            }
        }
        model.refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        rememberGeometry()
    }
    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }

    func windowDidMove(_ notification: Notification) { rememberGeometry() }
    func windowDidResize(_ notification: Notification) { rememberGeometry() }

    private func rememberGeometry() {
        guard model.isPinned, let window, window.isVisible else { return }
        pins.remember(PluginPanelGeometry(frame: window.frame, isUserSized: true), for: pluginID)
    }

    private func constrainGeometry() {
        guard let window else { return }
        window.setFrame(PluginPanelLayout.constrain(window.frame, to: PluginPanelScreen.current()), display: true)
        rememberGeometry()
    }

    /// A row's image, read from the copy's payload through the same grant as
    /// a restore and scaled to what the row shows on this display.
    private func preview(of copyID: UUID) async -> NSImage? {
        if let cached = previews.object(forKey: copyID as NSUUID) { return cached }
        let scale = window?.backingScaleFactor ?? 2
        let longestEdge = Int(max(ClipboardHistoryRowIcon.imageSize.width, ClipboardHistoryRowIcon.imageSize.height) * scale)
        let image: NSImage? = await withCheckedContinuation { continuation in
            previewQueue.async { [restoration] in
                let items = try? restoration(copyID)
                let image = items.flatMap { ClipboardHistoryDetail.preview(restoring: $0, longestEdge: longestEdge) }
                continuation.resume(returning: image.map { NSImage(cgImage: $0, size: .zero) })
            }
        }
        if let image { previews.setObject(image, forKey: copyID as NSUUID) }
        return image
    }

    private func toggle(_ copy: ClipboardHistoryCopy) {
        if let open = details[copy.id] { open.close() } else { self.open(copy) }
    }

    /// Opens the copy's detail, or brings an open one forward. Its payloads
    /// are read the way a restore reads them, so the same grant bounds both.
    private func open(_ copy: ClipboardHistoryCopy) {
        if let open = details[copy.id] { open.present(); return }
        let presentation = ClipboardHistoryCopyPresentation(copy: copy)
        guard let entry = presentation.primary, opening.insert(copy.id).inserted else { return }
        restoreQueue.async { [weak self] in
            guard let self else { return }
            let result = Result { try self.restoration(copy.id) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.opening.remove(copy.id)
                switch result {
                case .failure(let error):
                    self.notify(error.localizedDescription)
                case .success(let items):
                    guard let detail = ClipboardHistoryDetail(restoring: items) else {
                        self.notify(localized("This entry has nothing to open"))
                        return
                    }
                    self.present(detail, of: copy.id, title: presentation.title(for: entry),
                                 source: entry.sourceApplicationName + " · "
                                    + entry.copiedAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
    }

    private func present(_ detail: ClipboardHistoryDetail, of copyID: UUID, title: String, source: String) {
        let text: (String) -> [ClipboardHistoryRestoredItem] = {
            [ClipboardHistoryRestoredItem(representations: [.init(format: "public.utf8-plain-text", data: Data($0.utf8))])]
        }
        let window = ClipboardHistoryDetailWindow(title: title, source: source, detail: detail, actions: .init(
            restoreOriginal: { [weak self] paste in self?.restore(copyID, paste: paste) },
            restoreText: { [weak self] value, paste in self?.put(text(value), paste: paste) },
            save: { [weak self] value, asNew, completion in
                guard let self else { completion(localized("Clipboard History closed")); return }
                self.saveText(copyID, value, asNew) { [weak self] error in
                    if error == nil { self?.model.refresh() }
                    completion(error)
                }
            }, willPaste: { [weak self] in self?.isPasting = true }))
        window.onClose = { [weak self] in
            guard let self else { return }
            self.details[copyID] = nil
            guard !self.isPasting else { return }
            // Hand the keyboard back to the list, so Space opens it again,
            // once the close is done and unless the history closed with it.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isPasting, self.window?.isVisible == true else { return }
                self.window?.makeKeyAndOrderFront(nil)
                self.model.focusList()
            }
        }
        details[copyID] = window
        window.floats = model.isPinned
        if let detailWindow = window.window {
            self.window?.addChildWindow(detailWindow, ordered: .above)
        }
        window.present()
    }

    /// Payload reads can wait behind Store writes, so they stay off main.
    private func restore(_ copyID: UUID, paste: Bool) {
        restoreQueue.async { [weak self] in
            guard let self else { return }
            let result = Result { try self.restoration(copyID) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                switch result {
                case .failure(let error):
                    self.isPasting = false
                    self.notify(error.localizedDescription)
                case .success(let items):
                    self.put(items, paste: paste)
                }
            }
        }
    }
}

/// Accepts history search and list input without activating the Host.
private final class ClipboardHistoryPanel: HostPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}
