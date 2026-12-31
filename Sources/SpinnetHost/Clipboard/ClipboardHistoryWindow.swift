import AppKit
import SpinnetWindowing
import Combine
import SpinnetCore

final class ClipboardHistoryWindowModel: ObservableObject {
    /// Stops a filter from paging an unbounded history into memory.
    static let maximumLoadedCopies = 1_000
    /// Reading at the very moment an entry expires could still find it.
    private static let expiryMargin: TimeInterval = 0.25

    @Published private(set) var snapshot: ClipboardHistorySnapshot? {
        didSet { copies = snapshot?.copies ?? [] }
    }
    private(set) var copies: [ClipboardHistoryCopy] = []
    @Published private(set) var error: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published var isPinned = false
    @Published private(set) var listFocusRequests = 0

    func focusList() { listFocusRequests += 1 }
    private let queryQueue = DispatchQueue(label: "com.spinnet.clipboard-history-query", qos: .userInitiated)
    private var queryRevision = UUID()
    private enum Query {
        case reload
        case append(offset: Int)
        case recheck(entries: Int)
    }
    private var queuedQuery: (id: UUID, query: Query)?
    private var querying = false
    private var loadingEveryPage = false
    private var rechecksAfterLoading = false
    private var expiration: DispatchWorkItem?
    private let query: (Int) throws -> ClipboardHistorySnapshot

    init(query: @escaping (Int) throws -> ClipboardHistorySnapshot) { self.query = query }

    var canLoadMore: Bool {
        snapshot?.nextOffset != nil && copies.count < Self.maximumLoadedCopies
    }

    func refresh() {
        discardSnapshot()
        error = nil
        isLoading = true
        queuedQuery = (queryRevision, .reload)
        runNextQuery()
    }

    func recheck() {
        guard !isLoading else { return }
        guard let snapshot, !isLoadingMore else { return refresh() }
        queuedQuery = (queryRevision, .recheck(entries: snapshot.entries.count))
        runNextQuery()
    }

    /// Something was copied, removed or expired. A list still loading may
    /// have read the history before that.
    func historyDidChange() {
        if isLoading || isLoadingMore { rechecksAfterLoading = true } else { recheck() }
    }

    func loadMore() {
        guard !isLoading, !isLoadingMore, canLoadMore, let next = snapshot?.nextOffset else { return }
        isLoadingMore = true
        queuedQuery = (queryRevision, .append(offset: next))
        runNextQuery()
    }

    func loadEveryPage() {
        loadingEveryPage = true
        loadMore()
    }

    /// The broker can wait behind disk writes. Never do that on the main thread;
    /// coalesce refreshes and reject responses invalidated by a close.
    private func runNextQuery() {
        guard !querying, let request = queuedQuery else { return }
        queuedQuery = nil
        querying = true
        queryQueue.async { [self] in
            let result = Result { try read(request.query) }
            DispatchQueue.main.async { [self] in
                querying = false
                if queryRevision == request.id { apply(result, of: request.query) }
                runNextQuery()
            }
        }
    }

    private func read(_ request: Query) throws -> ClipboardHistorySnapshot {
        switch request {
        case .reload: return try query(0)
        case .append(let offset): return try query(offset)
        case .recheck(let entries):
            var result = try query(0)
            while result.entries.count < entries, let next = result.nextOffset {
                let page = try query(next)
                guard !page.entries.isEmpty else { break }
                result = result.appending(page)
            }
            return result
        }
    }

    private func apply(_ response: Result<ClipboardHistorySnapshot, Error>, of request: Query) {
        if case .recheck = request {
            if case .success(let result) = response, result == snapshot { return }
            // A page queued meanwhile would continue the list being replaced.
            invalidateQueries()
            if case .failure = response { snapshot = nil }
        }
        isLoading = false
        isLoadingMore = false
        do {
            var result = try response.get()
            if case .append = request, let snapshot { result = snapshot.appending(result) }
            if let expiry = result.expiresAt {
                // The list leaves out what expired by reading again: the
                // history drops an expired entry before it answers.
                expiration?.cancel()
                let task = DispatchWorkItem { [weak self] in self?.historyDidChange() }
                expiration = task
                DispatchQueue.main.asyncAfter(deadline: .now() + max(expiry.timeIntervalSinceNow, 0) + Self.expiryMargin, execute: task)
            }
            snapshot = result
            if loadingEveryPage { canLoadMore ? loadMore() : (loadingEveryPage = false) }
            if rechecksAfterLoading, !isLoadingMore {
                rechecksAfterLoading = false
                recheck()
            }
        }
        catch {
            loadingEveryPage = false
            rechecksAfterLoading = false
            self.error = error.localizedDescription
        }
    }

    func discardSnapshot() {
        invalidateQueries()
        snapshot = nil
    }

    private func invalidateQueries() {
        queryRevision = UUID()
        queuedQuery = nil
        isLoading = false
        isLoadingMore = false
        loadingEveryPage = false
        rechecksAfterLoading = false
        expiration?.cancel()
        expiration = nil
    }
    deinit { expiration?.cancel() }
}

final class ClipboardHistoryWindow: NSWindowController, NSWindowDelegate {
    let model: ClipboardHistoryWindowModel
    let pluginID: PluginID
    private let pins: PluginViewPins
    private var pinWatch: AnyCancellable?
    private var screenObserver: NSObjectProtocol?
    private var isPasting = false
    private let entryCount: () -> Int
    private var clearSheet: ConfirmationNSPanel?
    private let restoration: (UUID) throws -> [ClipboardHistoryRestoredItem]
    private let saveText: (UUID, String, _ asNew: Bool, @escaping (String?) -> Void) -> Void
    private var details: [UUID: ClipboardHistoryDetailWindow] = [:]
    private var opening: Set<UUID> = []
    private let previews = NSCache<NSUUID, NSImage>()
    private let previewQueue = DispatchQueue(label: "com.spinnet.clipboard-history-preview", qos: .userInitiated)
    private let notify: (String) -> Void
    private let paster: ClipboardHistoryPaster
    private let restoreQueue = DispatchQueue(label: "com.spinnet.clipboard-history-restore", qos: .userInitiated)
    private(set) var previousApplication: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?

    init(pluginID: PluginID, pins: PluginViewPins = PluginViewPins(defaults: nil),
         query: @escaping (Int) throws -> ClipboardHistorySnapshot,
         restoration: @escaping (UUID) throws -> [ClipboardHistoryRestoredItem],
         turnOnCollection: @escaping () -> Void, openPluginSettings: (() -> Void)? = nil,
         openIgnoredApplications: @escaping () -> Void,
         entryCount: @escaping () -> Int,
         clearHistory: @escaping (@escaping (String?) -> Void) -> Void,
         deleteCopies: @escaping (Set<UUID>, @escaping (String?) -> Void) -> Void,
         setPinned: @escaping ClipboardHistoryViewController.SetPinned = { _, _, complete in complete(nil) },
         saveText: @escaping (UUID, String, _ asNew: Bool, @escaping (String?) -> Void) -> Void = { $3(nil) },
         notify: @escaping (String) -> Void,
         paster: ClipboardHistoryPaster = ClipboardHistoryPaster()) {
        self.pluginID = pluginID
        self.pins = pins
        self.restoration = restoration
        self.saveText = saveText
        self.entryCount = entryCount
        self.notify = notify
        self.paster = paster
        model = ClipboardHistoryWindowModel(query: query)
        model.isPinned = pins.isPinned(pluginID)
        let window = ClipboardHistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 640),
                              styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init(window: window)
        window.title = localized("Clipboard History")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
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
        let controller = ClipboardHistoryViewController(model: model, actions: .init(
            turnOnCollection: turnOnCollection, openPluginSettings: openPluginSettings,
            openIgnoredApplications: openIgnoredApplications,
            confirmClearing: { [weak self] in self?.confirmClearing($0) }, clearHistory: clearHistory,
            restore: { [weak self] id, paste in self?.restore(id, paste: paste) },
            open: { [weak self] copy in self?.open(copy) },
            toggle: { [weak self] copy in self?.toggle(copy) },
            follow: { [weak self] copy in
                guard let self, let viewer = self.imageViewer, ClipboardHistoryDetail.opensImage(copy) else { return }
                self.show(copy, in: viewer)
            },
            step: { [weak self] in self?.imageViewer?.step($0) ?? false },
            shownChanged: { [weak self] in self?.details.values.forEach { $0.updateSteps() } },
            loadPreview: { [weak self] copyID in await self?.preview(of: copyID) }, deleteCopies: deleteCopies,
            setPinned: setPinned, close: { [weak window] in window?.performClose(nil) }))
        window.contentViewController = controller
        window.onKeyEquivalent = { [weak self] in self?.imageViewer?.window?.contentView?.performKeyEquivalent(with: $0) ?? false }
        window.contentMinSize = NSSize(width: 560, height: 420)
        window.setContentSize(NSSize(width: 640, height: 640))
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
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self?.previousApplication = app
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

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
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }
    func historyDidChange() {
        if window?.isVisible == true { model.historyDidChange() } else { model.discardSnapshot() }
    }
    func windowWillClose(_ notification: Notification) {
        rememberGeometry()
        endClearSheet()
        model.discardSnapshot()
        details.values.forEach { $0.close() }
    }
    func present() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApplication = front
        }
        let opens = window?.isVisible != true
        if opens {
            if model.isPinned, let geometry = pins.geometry(for: pluginID) {
                window?.setFrame(PluginPanelLayout.constrain(geometry.frame, to: PluginPanelScreen.current()), display: false)
            } else {
                window?.setContentSize(NSSize(width: 640, height: 640))
                window?.center()
            }
        }
        model.refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        if opens {
            // AppKit picks a first control of its own when a window becomes
            // key: with macOS's Keyboard navigation off, the search field.
            window?.makeFirstResponder(nil)
            model.focusList()
        }
        rememberGeometry()
    }
    func windowDidBecomeKey(_ notification: Notification) { model.recheck() }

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

    private func preview(of copyID: UUID) async -> NSImage? {
        if let cached = previews.object(forKey: copyID as NSUUID) { return cached }
        let scale = window?.backingScaleFactor ?? 2
        let longestEdge = Int(max(ClipboardHistoryRowIconView.imageSize.width, ClipboardHistoryRowIconView.imageSize.height) * scale)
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

    private func open(_ copy: ClipboardHistoryCopy) {
        if let open = details[copy.id] { open.present(); return }
        guard opening.insert(copy.id).inserted else { return }
        read(copy) { [weak self] content in
            guard let self else { return }
            self.opening.remove(copy.id)
            if let content { self.present(content, of: copy.id) }
        }
    }

    private var imageViewer: ClipboardHistoryDetailWindow? {
        let viewers = details.values.filter(\.showsImage)
        return viewers.count == 1 ? viewers.first : nil
    }

    private func show(_ copy: ClipboardHistoryCopy, in viewer: ClipboardHistoryDetailWindow) {
        guard viewer.requestedID != copy.id, details[copy.id] == nil || details[copy.id] === viewer else { return }
        viewer.requestedID = copy.id
        read(copy) { [weak self, weak viewer] content in
            guard let self, let viewer, viewer.requestedID == copy.id, let shown = viewer.copyID,
                  self.details[shown] === viewer else { return }
            guard let content, self.details[copy.id] == nil || shown == copy.id else {
                viewer.requestedID = shown
                return
            }
            self.details[shown] = nil
            self.details[copy.id] = viewer
            viewer.copyID = copy.id
            viewer.show(content)
        }
    }

    private func read(_ copy: ClipboardHistoryCopy, then: @escaping (ClipboardHistoryDetailWindow.Content?) -> Void) {
        let presentation = ClipboardHistoryCopyPresentation(copy: copy)
        guard let entry = presentation.primary else { return then(nil) }
        restoreQueue.async { [weak self] in
            guard let self else { return }
            let result = Result { try self.restoration(copy.id) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                switch result {
                case .failure(let error):
                    self.notify(error.localizedDescription)
                    then(nil)
                case .success(let items):
                    guard let detail = ClipboardHistoryDetail(restoring: items) else {
                        self.notify(localized("This entry has nothing to open"))
                        return then(nil)
                    }
                    let application = entry.sourceApplicationName
                    let copied = entry.copiedAt.formatted(date: .abbreviated, time: .shortened)
                    then(.init(title: presentation.title(for: entry), application: application,
                               source: localized("\(application), \(copied)"), detail: detail, actions: self.actions(for: copy.id)))
                }
            }
        }
    }

    private func actions(for copyID: UUID) -> ClipboardHistoryDetailActions {
        let text: (String) -> [ClipboardHistoryRestoredItem] = {
            [ClipboardHistoryRestoredItem(representations: [.init(format: "public.utf8-plain-text", data: Data($0.utf8))])]
        }
        return .init(
            restoreOriginal: { [weak self] paste in self?.restore(copyID, paste: paste) },
            restoreText: { [weak self] value, paste in self?.put(text(value), paste: paste) },
            save: { [weak self] value, asNew, completion in
                guard let self else { completion(localized("Clipboard History closed")); return }
                self.saveText(copyID, value, asNew) { [weak self] error in
                    if error == nil { self?.model.refresh() }
                    completion(error)
                }
            }, willPaste: { [weak self] in self?.isPasting = true })
    }

    private func present(_ content: ClipboardHistoryDetailWindow.Content, of copyID: UUID) {
        weak var opened: ClipboardHistoryDetailWindow?
        let neighbour: (Int) -> ClipboardHistoryCopy? = { [weak self] offset in
            (self?.window?.contentViewController as? ClipboardHistoryViewController)?
                .image(offset, from: opened?.requestedID ?? copyID)
        }
        let window = ClipboardHistoryDetailWindow(content, screen: self.window?.screen, stepper: .init(
            canStep: { neighbour($0) != nil },
            step: { [weak self] offset in
                guard let self, let viewer = opened, let copy = neighbour(offset) else { return }
                self.show(copy, in: viewer)
                (self.window?.contentViewController as? ClipboardHistoryViewController)?.select(copy.id)
            }))
        opened = window
        window.copyID = copyID
        window.requestedID = copyID
        window.updateSteps()
        window.onClose = { [weak self, weak window] in
            guard let self else { return }
            if let shown = window?.copyID { self.details[shown] = nil }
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

    private func confirmClearing(_ clear: @escaping () -> Void) {
        let count = entryCount()
        guard let window, clearSheet == nil, count > 0 else { return }
        // A panel that does not activate Spinnet, like the window under it:
        // in any other sheet the keys would still go to the App in front.
        let sheet = ConfirmationNSPanel(contentRect: .zero, styleMask: [.titled, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
        let controller = ClipboardHistoryClearSheetViewController(count: count) { [weak self] answer in
            guard let self, self.endClearSheet() else { return }
            if answer == .confirmed { clear() }
        }
        sheet.contentViewController = controller
        sheet.setContentSize(controller.view.fittingSize)
        sheet.isReleasedWhenClosed = false
        sheet.setAccessibilityLabel(controller.title)
        sheet.onCancel = { [weak self] in self?.endClearSheet() }
        clearSheet = sheet
        // Quitting ends a window's sheet without an answer.
        window.beginSheet(sheet) { [weak self, weak sheet] _ in
            if let self, self.clearSheet === sheet { self.clearSheet = nil }
        }
    }

    @discardableResult
    private func endClearSheet() -> Bool {
        guard let sheet = clearSheet else { return false }
        clearSheet = nil
        window?.endSheet(sheet)
        return true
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
    var onKeyEquivalent: (NSEvent) -> Bool = { _ in false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        super.performKeyEquivalent(with: event) || onKeyEquivalent(event)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
}
