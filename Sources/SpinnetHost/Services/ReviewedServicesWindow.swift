import AppKit
import SpinnetWindowing
import SpinnetCore

private final class ReviewedServicesPanel: HostConfirmingPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelWithoutConfirmation() { performClose(nil) }
}

/// Controlled Host Surface: names/status come from a reviewed profile and
/// every native control enters the existing confirmed Task admission path.
final class ReviewedServicesWindowController: NSObject, NSWindowDelegate {
    private var panel: HostConfirmingPanel?
    private let content = ReviewedServicesView()
    private var model: ReviewedServicesSurface?
    private var owner: PluginID?
    private var sessionActive = true
    private var displaysAwake = true
    private var observations: [(NotificationCenter, NSObjectProtocol)] = []

    func show(_ model: ReviewedServicesSurface, owner: PluginID) {
        self.model?.close()
        self.model = model; self.owner = owner
        let panel = self.panel ?? makePanel()
        model.onChange = { [weak self] in self?.update() }
        panel.center(); panel.makeKeyAndOrderFront(nil)
        model.setVisible(true); update()
    }
    func invalidate(_ owner: PluginID) { if self.owner == owner { close() } }
    /// The open Homebrew Services window of `pluginID`, which shows its
    /// Host Confirmations over its own content.
    func confirmationHost(for pluginID: PluginID) -> HostConfirmingPanel? {
        owner == pluginID && model != nil && panel?.isVisible == true ? panel : nil
    }
    func close() { model?.close(); model = nil; panel?.orderOut(nil) }
    func windowWillClose(_ notification: Notification) { model?.close(); model = nil }

    private func makePanel() -> HostConfirmingPanel {
        let panel = ReviewedServicesPanel(contentRect: NSRect(origin: .zero, size: ReviewedServicesView.boardSize),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = localized("Homebrew Services")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.delegate = self; panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false; panel.hidesOnDeactivate = false; panel.isRestorable = false
        panel.contentMinSize = NSSize(width: 360, height: 200)
        content.frame = NSRect(origin: .zero, size: ReviewedServicesView.boardSize)
        content.onClose = { [weak panel] in panel?.performClose(nil) }
        panel.setConfirmableContent(content)
        self.panel = panel
        func observe(_ center: NotificationCenter, _ name: Notification.Name, of object: Any?, _ note: @escaping (ReviewedServicesWindowController) -> Void) {
            observations.append((center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                guard let self else { return }
                note(self)
                self.reconcileVisibility()
            }))
        }
        observe(.default, NSWindow.didChangeOcclusionStateNotification, of: panel) { _ in }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification, of: nil) { $0.sessionActive = false }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification, of: nil) { $0.sessionActive = true }
        observe(workspace, NSWorkspace.screensDidSleepNotification, of: nil) { $0.displaysAwake = false }
        observe(workspace, NSWorkspace.screensDidWakeNotification, of: nil) { $0.displaysAwake = true }
        return panel
    }
    private func reconcileVisibility() {
        model?.setVisible(sessionActive && displaysAwake && panel?.isVisible == true && panel?.occlusionState.contains(.visible) == true)
    }
    private func update() {
        // Nothing can be chosen while a confirmation covers the rows; they
        // stay as they were for when it goes.
        guard let model, !model.isControlling else { return }
        content.update(model)
    }
    deinit {
        model?.close()
        for (center, observation) in observations { center.removeObserver(observation) }
    }
}

/// DESIGN.md, Host panels: the title bar, then one card with a row for each
/// service, its status and what can be done to it now.
final class ReviewedServicesView: HostView {
    static let boardSize = NSSize(width: 440, height: 320)
    private static let inset = PluginUIStyle.surfacePadding

    var onClose: () -> Void = {}
    private let glass = HostGlassView(glass: .panel, cornerRadius: HostStyle.Radius.panel, veil: HostStyle.hostWindowLightVeil)
    private let titleBar = HostTitleBar(title: localized("Homebrew Services"), closeLabel: localized("Close"))
    private let problem = PluginFrameErrorBannerView()
    private let placeholder = HostLabel(style: HostStyle.Settings.Font.body, color: .secondaryLabelColor)
    private let card = HostView()
    private let scroll = HostScrollView()
    private let document = HostView()
    private(set) var rows: [ReviewedServicesRow] = []

    override init() {
        super.init()
        titleBar.onClose = { [weak self] in self?.onClose() }
        card.layer?.cornerRadius = PluginUIStyle.surfaceRadius
        card.layer?.masksToBounds = true
        scroll.drawsBackground = false
        scroll.installHostScroller()
        scroll.documentView = document
        card.addSubview(scroll)
        for view in [glass, titleBar, problem, placeholder, card] as [NSView] { addSubview(view) }
        problem.isHidden = true
        card.isHidden = true
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ model: ReviewedServicesSurface) {
        problem.isHidden = model.problem == nil
        problem.update(message: model.localizedProblem ?? "", guidance: nil,
                       repairTitle: model.readProblem == nil ? nil : localized("Retry"), repair: { [weak model] in model?.refresh() })
        placeholder.text = model.localizedPlaceholder
        placeholder.isHidden = !model.rows.isEmpty || model.readProblem != nil
        card.isHidden = model.rows.isEmpty
        let contents = model.rows.map { service in
            ReviewedServicesRow.Content(service: service, operations: (service.isLoaded ? [.restart, .stop] : [.start])
                .filter { service.userOwned && model.canChoose($0, name: service.name) })
        }
        // A read that finds nothing new leaves the button in use alone.
        if contents != rows.map(\.content) {
            rows.forEach { $0.removeFromSuperview() }
            rows = contents.map { content in
                ReviewedServicesRow(content) { [weak self, weak model] operation in
                    guard let model else { return }
                    do { try model.choose(operation, name: content.service.name) } catch { self?.update(model) }
                }
            }
            rows.forEach(document.addSubview)
            window?.recalculateKeyViewLoop()
        }
        needsLayout = true
    }

    override func updateLayerColors() { card.layer?.backgroundColor = PluginUIStyle.List.card.cgColor }

    override func layout() {
        super.layout()
        glass.frame = bounds
        titleBar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: HostStyle.titleBarHeight)
        let width = max(0, bounds.width - 2 * Self.inset)
        var y = titleBar.frame.maxY
        if !problem.isHidden {
            problem.frame = NSRect(x: Self.inset, y: y, width: width, height: problem.size(forWidth: width).height)
            y = problem.frame.maxY + Self.inset
        }
        let room = max(0, bounds.height - y - Self.inset)
        let height = CGFloat(rows.count) * ReviewedServicesRow.height
        card.frame = NSRect(x: Self.inset, y: y, width: width, height: min(room, height))
        scroll.frame = card.bounds
        document.frame = NSRect(x: 0, y: 0, width: width, height: height)
        for (index, row) in rows.enumerated() {
            row.frame = NSRect(x: 0, y: CGFloat(index) * ReviewedServicesRow.height, width: width, height: ReviewedServicesRow.height)
        }
        let text = placeholder.size(forWidth: max(1, width - 2 * Self.inset))
        placeholder.frame = NSRect(x: pixelRounded((bounds.width - text.width) / 2), y: pixelRounded(y + (room - text.height) / 2),
                                   width: text.width, height: text.height)
    }
}

final class ReviewedServicesRow: HostView {
    struct Content: Equatable {
        let service: ReviewedServicesSurface.Row
        let operations: [ReviewedServicesSurface.Operation]
    }

    static let height: CGFloat = 44
    let content: Content
    let buttons: [HostCapsuleButton]
    private let name: HostLabel
    private let status: HostLabel
    private let dot = HostView()
    private let lock = HostIconView(.lockSimple, size: 12, color: HostStyle.Chrome.secondary)

    init(_ content: Content, choose: @escaping (ReviewedServicesSurface.Operation) -> Void) {
        self.content = content
        name = HostLabel(content.service.name, style: HostStyle.Settings.Font.body)
        status = HostLabel(content.service.localizedStatus, style: HostStyle.Settings.Font.bodySm, color: .secondaryLabelColor)
        buttons = content.operations.map { operation in
            let button = HostCapsuleButton(title: operation.title, height: 24) { choose(operation) }
            button.textStyle = HostStyle.Settings.Font.bodySmStrong
            // Concentric with the card: 14 less its 8 inset.
            button.cornerRadius = PluginUIStyle.surfaceRadius - PluginUIStyle.surfacePadding
            button.accessibleName = localized("\(operation.title) \(content.service.name)")
            return button
        }
        super.init()
        for label in [name, status] { label.lineLimit = 1 }
        dot.layer?.cornerRadius = 3
        lock.isHidden = content.service.userOwned
        for view in [name, dot, status, lock] + buttons as [NSView] { addSubview(view) }
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() { dot.layer?.backgroundColor = content.service.statusColor.cgColor }

    override func layout() {
        super.layout()
        let inset = PluginUIStyle.surfacePadding
        var end = bounds.width - inset
        if !lock.isHidden {
            lock.frame = NSRect(x: end - lock.size, y: (bounds.height - lock.size) / 2, width: lock.size, height: lock.size)
            end = lock.frame.minX - inset
        }
        for button in buttons.reversed() {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: end - size.width, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            end = button.frame.minX - inset
        }
        let nameHeight = name.intrinsicContentSize.height, statusHeight = status.intrinsicContentSize.height
        let width = max(0, end - inset)
        name.frame = NSRect(x: inset, y: pixelRounded((bounds.height - nameHeight - statusHeight) / 2), width: width, height: nameHeight)
        dot.frame = NSRect(x: inset, y: name.frame.maxY + pixelRounded((statusHeight - 6) / 2), width: 6, height: 6)
        let textX = dot.frame.maxX + HostStyle.Settings.glyphGap
        status.frame = NSRect(x: textX, y: name.frame.maxY, width: max(0, end - textX), height: statusHeight)
    }
}

private extension ReviewedServicesSurface.Operation {
    var title: String {
        switch self {
        case .start: return localized("Start")
        case .stop: return localized("Stop")
        case .restart: return localized("Restart")
        }
    }
}
