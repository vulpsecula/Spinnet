import AppKit
import SpinnetWindowing
import UniformTypeIdentifiers

final class AppListPresenter: NSObject, NSWindowDelegate {
    enum Alignment { case leading, trailing }

    private let alignment: Alignment
    private let listHeight: CGFloat
    private let staysOpen: Bool
    private let content: () -> AppListContent
    private let onChoose: (ListedApp) -> Void
    private let catalog: AppCatalog
    var chooseInFinder: () -> URL? = AppListPresenter.runOpenPanel

    private(set) var panel: AppListPanel?
    private(set) var shadow: HostWindowShadow?
    private(set) var listView: AppListView?
    private weak var anchor: NSView?
    private var monitor: Any?

    init(alignment: Alignment, listHeight: CGFloat = 288, staysOpen: Bool = false, catalog: AppCatalog = .shared,
         content: @escaping () -> AppListContent, onChoose: @escaping (ListedApp) -> Void) {
        self.alignment = alignment
        self.listHeight = listHeight
        self.staysOpen = staysOpen
        self.catalog = catalog
        self.content = content
        self.onChoose = onChoose
    }

    deinit { monitor.map(NSEvent.removeMonitor) }

    var isPresented: Bool { panel != nil }

    func toggle(under anchor: NSView) {
        if isPresented { close() } else { present(under: anchor) }
    }

    func present(under anchor: NSView) {
        guard !isPresented, let parent = anchor.window else { return }
        let model = AppListModel(catalog: catalog, content: content)
        let view = AppListView(model: model, listHeight: listHeight)
        view.onChoose = { [weak self] in self?.choose($0) }
        view.onFinder = { [weak self] in self?.openFinder() }
        view.onRemoval = { [weak self] in
            self?.close()
            model.content.removal?.perform()
        }
        view.onClose = { [weak self] in self?.close() }
        let panel = AppListPanel(content: view)
        panel.onFinder = { [weak self] in self?.openFinder() }
        panel.onClose = { [weak self] in self?.close() }
        panel.appearance = anchor.effectiveAppearance
        panel.delegate = self
        view.updateHostEnvironment { $0 = anchor.hostEnvironment }
        self.anchor = anchor
        self.panel = panel
        listView = view
        panel.setFrame(frame(size: view.intrinsicContentSize, under: anchor, in: parent), display: false)
        parent.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        let shadow = AppListPanel.makeShadow()
        shadow.attach(to: panel, cornerRadius: AppListPanel.cornerRadius)
        self.shadow = shadow
        _ = panel.makeFirstResponder(view.search.field)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, event.window !== panel else { return event }
            let isOnAnchor = self.anchor.map { $0.window === event.window
                && $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) } ?? false
            self.close()
            return isOnAnchor ? nil : event
        }
        model.refreshCatalog { [weak self, weak view] in
            guard self?.listView === view else { return }
            view?.reload(scrolls: true)
        }
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        listView = nil
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        panel.delegate = nil
        shadow?.hide()
        shadow = nil
        let parent = panel.parent
        let wasKey = panel.isKeyWindow
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        if wasKey { parent?.makeKey() }
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    private func choose(_ app: ListedApp) {
        guard staysOpen else {
            close()
            onChoose(app)
            return
        }
        onChoose(app)
        listView?.model.reload()
        listView?.reload(scrolls: false)
    }

    private func openFinder() {
        let anchor = anchor
        close()
        guard let url = chooseInFinder() else { return }
        let app = ListedApp(at: url)
        catalog.remember(app)
        onChoose(app)
        if staysOpen, let anchor { present(under: anchor) }
    }

    private func frame(size: NSSize, under anchor: NSView, in parent: NSWindow) -> NSRect {
        let control = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let gap = NSView.menuBelowGap
        var frame = NSRect(x: alignment == .leading ? control.minX : control.maxX - size.width,
                           y: control.minY - gap - size.height, width: size.width, height: size.height)
        if let screen = parent.screen?.usableFrame {
            if frame.minY < screen.minY, control.maxY + gap + size.height <= screen.maxY { frame.origin.y = control.maxY + gap }
            frame.origin.y = min(max(frame.minY, screen.minY), screen.maxY - size.height)
            frame.origin.x = min(max(frame.minX, screen.minX), screen.maxX - size.width)
        }
        return frame
    }

    private static func runOpenPanel() -> URL? {
        let panel = HostDialogs.makeOpenPanel()
        panel.prompt = localized("Choose")
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

final class AppListPanel: HostPanel {
    static let cornerRadius = HostStyle.Settings.Radius.md

    var onFinder: () -> Void = {}
    var onClose: () -> Void = {}

    init(content: NSView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = true
        level = .popUpMenu
        animationBehavior = .none
        setAccessibilityLabel(localized("Apps"))
        contentView = AppListSurface(content: content)
    }

    static func makeShadow() -> HostWindowShadow {
        let window = AppListShadowPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = true
        window.animationBehavior = .none
        return HostWindowShadow(window: window, margin: 80, casts: shadows)
    }

    static func shadows(dark: Bool) -> [NSShadow] {
        func cast(drop: CGFloat, blur: CGFloat, light: CGFloat, dark darkAlpha: CGFloat) -> NSShadow {
            let shadow = NSShadow()
            shadow.shadowColor = dark ? NSColor(white: 0, alpha: darkAlpha) : HostStyle.rgb(0x142450, alpha: light)
            shadow.shadowOffset = NSSize(width: 0, height: -drop)
            shadow.shadowBlurRadius = blur
            return shadow
        }
        return [cast(drop: 14, blur: 20, light: 0.26, dark: 0.5), cast(drop: 2, blur: 3, light: 0.1, dark: 0.2)]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "o": onFinder()
        case "w": onClose()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

private final class AppListShadowPanel: HostPanel {
    /// macOS keeps windows below the menu bar, which would part the shadow
    /// from a list near the top of the screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class AppListSurface: HostView {
    private let glass = SettingsGlassView(cornerRadius: AppListPanel.cornerRadius)
    private let tint = HostView()
    private let content: NSView

    init(content: NSView) {
        self.content = content
        super.init()
        // The glass casts a shadow of its own, which would end square at the window's edges.
        layer?.cornerRadius = AppListPanel.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        tint.layer?.cornerRadius = AppListPanel.cornerRadius
        tint.layer?.cornerCurve = .continuous
        tint.layer?.borderWidth = HostStyle.Settings.hairline
        for view in [glass, tint, content] { addSubview(view) }
        setAccessibilityElement(false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        tint.layer?.backgroundColor = OpenMenuPanel.tint.cgColor
        tint.layer?.borderColor = HostStyle.Chrome.line(0.12).cgColor
    }

    override func layout() {
        super.layout()
        for view in [glass, tint, content] { view.frame = bounds }
    }
}
