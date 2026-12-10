import AppKit
import SpinnetWindowing
import SpinnetCore
import SwiftUI

/// What the panel asks of its SwiftUI content: to leave the window's size
/// alone, and to run under the transparent title bar.
protocol HostingSizing {
    func stopSizingWindow()
}

extension NSHostingController: HostingSizing {
    func stopSizingWindow() {
        // No size constraints of the hosting view's own: with any, AppKit
        // pins the window to the content and fights a size the user chose.
        // The content reports its size (`PluginPanelFill`) and
        // `PluginPanelLayout` decides.
        sizingOptions = []
        // The view draws its own header, so the content runs under the
        // transparent title bar instead of leaving an empty band above it.
        if #available(macOS 13.3, *) { safeAreaRegions = [] }
    }
}

/// Whether the panel's content fills the panel (a user-sized panel) or sets
/// its size (a panel following its content), and how it reports that size.
final class PluginPanelFill: ObservableObject {
    @Published var fillsPanel = false {
        didSet {
            if fillsPanel { lastContentSize = nil }
        }
    }
    /// The content's own size, reported while it does not fill the panel.
    var onContentSize: ((NSSize) -> Void)?
    /// The smallest height the content can be drawn in without losing what
    /// lies outside its scrolling region (#80).
    var onMinimumHeight: ((CGFloat) -> Void)?

    private var lastContentSize: NSSize?
    private var lastMinimumHeight: CGFloat?

    /// Called by the AppKit content at the end of layout. The panel queues
    /// geometry changes so it can apply them after the pass has finished.
    func reportLayout(contentSize: NSSize, minimumHeight: CGFloat) {
        if !fillsPanel, contentSize != lastContentSize, let report = onContentSize {
            lastContentSize = contentSize
            report(contentSize)
        }
        if minimumHeight > 0, minimumHeight != lastMinimumHeight, let report = onMinimumHeight {
            lastMinimumHeight = minimumHeight
            report(minimumHeight)
        }
    }
}

/// The smallest height a page can be drawn in: everything outside its
/// scrolling region, and the least of that region.
struct PluginPanelMinimumHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct PluginPanelFillsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True when the content is in a panel the user sized: it fills the
    /// panel and its scrolling region takes the height left.
    var pluginPanelFills: Bool {
        get { self[PluginPanelFillsKey.self] }
        set { self[PluginPanelFillsKey.self] = newValue }
    }
}

/// The root of a panel's SwiftUI content, telling it whether it fills.
struct PluginPanelRoot<Content: View>: View {
    @ObservedObject var fill: PluginPanelFill
    let content: Content

    var body: some View {
        // One structure either way, so filling keeps the content's identity
        // and state. Not filling, it is at its own size, measured for the
        // panel to follow.
        let fills = fill.fillsPanel
        content
            .environment(\.pluginPanelFills, fills)
            .fixedSize(horizontal: !fills, vertical: !fills)
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { report(proxy.size) }
                    .onChange(of: proxy.size) { report($0) }
            })
            .onPreferenceChange(PluginPanelMinimumHeightKey.self) { height in
                if height > 0 { fill.onMinimumHeight?(height) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // The panel is Host glass (#137); the content sits on it.
            .background(HostGlassBackground(glass: .panel, cornerRadius: 0).ignoresSafeArea())
    }

    private func report(_ size: CGSize) {
        if !fill.fillsPanel { fill.onContentSize?(size) }
    }
}

/// A panel that takes typing without activating Spinnet, so the App the
/// user was in stays frontmost behind it and inserted text can go there.
final class PluginViewNSPanel: HostPanel {
    private struct Confirmation {
        let id = UUID()
        let content: HostConfirmation
        let requester: HostConfirmationRequester?
        let answer: (HostConfirmationAnswer) -> Void
    }

    var onCancel: (() -> Void)?
    private let pageContainer = PluginViewPageContainer()
    private var confirmations: [Confirmation] = []
    private weak var pageResponder: NSResponder?

    override var canBecomeKey: Bool { true }

    func setPageView(_ view: NSView) {
        pageContainer.frame = view.frame
        view.autoresizingMask = [.width, .height]
        pageContainer.addSubview(view)
        contentView = pageContainer
    }

    func presentConfirmation(_ confirmation: HostConfirmation, requester: HostConfirmationRequester? = nil,
                             answer: @escaping (HostConfirmationAnswer) -> Void) -> () -> Void {
        let request = Confirmation(content: confirmation, requester: requester, answer: answer)
        confirmations.append(request)
        if confirmations.count == 1 {
            // The window's field editor can be shared by different controls.
            // Save its owner so AppKit can restore the right editing session.
            if let editor = firstResponder as? NSTextView, editor.isFieldEditor {
                pageResponder = editor.delegate as? NSResponder
            } else {
                pageResponder = firstResponder
            }
            showConfirmation(request)
        }
        let id = request.id
        return { [weak self] in self?.finishConfirmation(id, answer: nil) }
    }

    private func showConfirmation(_ request: Confirmation) {
        let id = request.id
        let overlay = HostConfirmationOverlayView(confirmation: request.content, requester: request.requester) { [weak self] answer in
            self?.finishConfirmation(id, answer: answer)
        }
        overlay.setAccessibilityElement(true)
        overlay.setAccessibilityRole(.group)
        overlay.setAccessibilityLabel(request.content.localizedTitle)
        overlay.frame = pageContainer.bounds
        overlay.autoresizingMask = [.width, .height]
        pageContainer.setOverlay(overlay)
        overlay.layoutSubtreeIfNeeded()
        recalculateKeyViewLoop()
        if !makeFirstResponder(overlay) { _ = makeFirstResponder(nil) }
    }

    private func finishConfirmation(_ id: UUID, answer: HostConfirmationAnswer?) {
        guard let index = confirmations.firstIndex(where: { $0.id == id }) else { return }
        let request = confirmations.remove(at: index)
        if index == 0 {
            if let next = confirmations.first {
                showConfirmation(next)
            } else {
                pageContainer.setOverlay(nil)
                recalculateKeyViewLoop()
                if !makeFirstResponder(pageResponder) { _ = makeFirstResponder(nil) }
                pageResponder = nil
            }
        }
        if let answer { request.answer(answer) }
    }

    override func close() {
        let pending = confirmations
        confirmations.removeAll()
        pageContainer.setOverlay(nil)
        pageResponder = nil
        super.close()
        for request in pending { request.answer(.declined) }
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if let overlay = pageContainer.overlay, let responder, responder !== self {
            guard let view = responder as? NSView, view.isDescendant(of: overlay) else { return false }
        }
        return super.makeFirstResponder(responder)
    }

    override func cancelOperation(_ sender: Any?) {
        if let request = confirmations.first {
            finishConfirmation(request.id, answer: .declined)
        } else {
            onCancel?()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let overlay = pageContainer.overlay else { return super.performKeyEquivalent(with: event) }
        if handlesConfirmationKey(event) { return true }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        // The page's key equivalents are outside the active confirmation.
        return overlay.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if pageContainer.overlay != nil, event.type == .keyDown, handlesConfirmationKey(event) { return }
        super.sendEvent(event)
    }

    private func handlesConfirmationKey(_ event: NSEvent) -> Bool {
        switch event.charactersIgnoringModifiers {
        case "\u{1B}", "\r", "\u{03}": // Escape, Return, keypad Enter
            if !event.isARepeat { cancelOperation(nil) }
            return true
        default:
            return false
        }
    }
}

/// The Host overlay is a sibling above the View Page, with its own responder
/// subtree. Covering the page also removes it from hit testing and accessibility.
private final class PluginViewPageContainer: NSView {
    private(set) var overlay: NSView?

    func setOverlay(_ view: NSView?) {
        overlay?.removeFromSuperview()
        overlay = view
        if let view { addSubview(view, positioned: .above, relativeTo: nil) }
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let overlay else { return super.hitTest(point) }
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        return overlay.hitTest(localPoint) ?? self
    }

    override func accessibilityChildren() -> [Any]? {
        guard let overlay else { return super.accessibilityChildren() }
        return [overlay]
    }
}

/// The Host's window for one Plugin View: a non-activating panel near the
/// pointer that grows downwards as its content does and stays on screen.
/// Pinned, it floats. A page that declares it may be resized (#80) lets the
/// user resize the panel, pinned or not; from then on its size is the
/// user's (`PluginPanelLayout`) and its content fills it.
final class PluginViewPanelWindow: NSObject, PluginViewWindow, NSWindowDelegate {
    /// Space between the pointer and the panel's top edge.
    static let pointerGap = PluginPanelLayout.pointerGap
    /// Space kept between the panel and the screen's edges.
    static let screenMargin = PluginPanelLayout.screenMargin
    static let width: CGFloat = 440

    var onResignKey: (() -> Void)?
    var onUserClose: (() -> Void)?
    var onGeometryChange: ((PluginPanelGeometry) -> Void)?
    var onSourceVisibility: ((Bool) -> Void)?
    private var sourceWatches: [(NotificationCenter, NSObjectProtocol)] = []
    private var displaysAwake = true
    private var userSessionActive = true
    var sourceIsVisible: Bool { panel.isVisible && panel.occlusionState.contains(.visible) && displaysAwake && userSessionActive && !isClosing }
    private func sourceVisibilityChanged() { onSourceVisibility?(sourceIsVisible) }
    /// Where the screens are: AppKit's, unless a test gives its own.
    var screens: () -> [PluginPanelScreen] = PluginPanelScreen.current
    private let panel: PluginViewNSPanel
    private weak var pageModel: PluginPageModel?
    private let hosting: NSViewController & HostingSizing
    private let fill: PluginPanelFill
    private var layout: PluginPanelLayout?
    /// True while the panel applies `layout` itself, so the moves and
    /// resizes that causes are not taken for the user's.
    private var isApplying = false
    private var isClosing = false
    private var screenWatch: NSObjectProtocol?
    /// The size the content last reported at its own size.
    private var contentSize: NSSize?
    /// The smallest height the content reported it can be drawn in.
    private var contentMinimumHeight: CGFloat = 0

    convenience init(model: PluginViewModel) {
        let fill = PluginPanelFill()
        self.init(content: PluginViewViewController(model: model, fill: fill),
                  fill: fill, title: model.title)
    }

    /// The window of a page (the current interface).
    convenience init(pageModel: PluginPageModel) {
        let fill = PluginPanelFill()
        self.init(content: PluginPageViewController(model: pageModel, fill: fill),
                  fill: fill, title: pageModel.title)
        self.pageModel = pageModel
    }

    private init(content hosting: NSViewController & HostingSizing, fill: PluginPanelFill, title: String) {
        panel = PluginViewNSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 160),
                                  styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        self.hosting = hosting
        self.fill = fill
        super.init()
        hosting.stopSizingWindow()
        panel.setPageView(hosting.view)
        panel.contentMinSize = PluginPanelLayout.minimumSize
        // The content's size reaches the panel through `PluginPanelLayout`,
        // which follows it until the size is the user's. The change is taken
        // after the layout pass that reported it.
        fill.onContentSize = { [weak self] size in
            guard size.width > 0, size.height > 0 else { return }
            self?.contentSize = size
            DispatchQueue.main.async { self?.contentSizeChanged(to: size) }
        }
        fill.onMinimumHeight = { [weak self] height in
            DispatchQueue.main.async { self?.contentMinimumHeightChanged(to: height) }
        }
        hosting.view.layoutSubtreeIfNeeded()
        if let contentSize { panel.setContentSize(contentSize) }
        // Restart opens no view: AppKit's window restoration must not bring
        // a panel back either.
        panel.isRestorable = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovableByWindowBackground = true
        // Normal level until pinned (`floats`).
        panel.level = .normal
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        // The view draws its own close and pin buttons in its header.
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        self.title = title
        panel.onCancel = { [weak self] in self?.userClosed() }
        panel.delegate = self
        screenWatch = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }
        let center = NSWorkspace.shared.notificationCenter
        let changes: [(Notification.Name, Bool?, Bool?)] = [
            (NSWorkspace.screensDidSleepNotification, false, nil),
            (NSWorkspace.screensDidWakeNotification, true, nil),
            (NSWorkspace.sessionDidResignActiveNotification, nil, false),
            (NSWorkspace.sessionDidBecomeActiveNotification, nil, true)
        ]
        for (name, awake, active) in changes {
            let watch = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                if let awake { self.displaysAwake = awake }
                if let active { self.userSessionActive = active }
                self.sourceVisibilityChanged()
            }
            sourceWatches.append((center, watch))
        }
    }

    deinit {
        if let screenWatch { NotificationCenter.default.removeObserver(screenWatch) }
        for (center, token) in sourceWatches { center.removeObserver(token) }
    }

    /// Pinned: floats above other Apps' windows. Pinning and unpinning
    /// leave the size alone.
    var floats: Bool {
        get { panel.isFloatingPanel }
        set {
            panel.isFloatingPanel = newValue
            panel.level = newValue ? .floating : .normal
        }
    }

    /// The page's declaration that the user may resize the panel, and how
    /// small; nil keeps the Host's default layout, so a panel the user had
    /// sized follows its content again.
    var resizing: PluginPageResizing? {
        didSet {
            guard resizing != oldValue else { return }
            if resizing != nil {
                panel.styleMask.insert(.resizable)
                minimumSizeChanged()
            } else {
                panel.contentMinSize = minimumSize
                panel.styleMask.remove(.resizable)
                if layout?.followsContent == false, let contentSize {
                    let screens = screens()
                    change(reports: true) { $0.followContent(of: contentSize, screens: screens) }
                }
            }
        }
    }

    /// The smallest size the user may give the panel: what the page
    /// declares, and never less than its content needs.
    private var minimumSize: NSSize {
        guard let resizing else { return PluginPanelLayout.minimumSize }
        return NSSize(width: max(resizing.minimumWidth, PluginPanelLayout.minimumSize.width),
                      height: max(resizing.minimumHeight, PluginPanelLayout.minimumSize.height, contentMinimumHeight))
    }

    private func contentMinimumHeightChanged(to height: CGFloat) {
        guard !isClosing, height != contentMinimumHeight else { return }
        contentMinimumHeight = height
        if resizing != nil { minimumSizeChanged() }
    }

    /// AppKit keeps live resizing above the minimum, and a panel below a
    /// larger minimum grows from its top: a size the user chose, or one
    /// following content narrower than the minimum.
    private func minimumSizeChanged() {
        let minimumSize = minimumSize
        panel.contentMinSize = minimumSize
        guard let layout, layout.frame.width < minimumSize.width || layout.frame.height < minimumSize.height else { return }
        if layout.followsContent {
            let screens = screens()
            change(reports: true) { $0.hold(resizableMinimum: minimumSize, screens: screens) }
        } else {
            let frame = layout.frame
            change(reports: true) { $0.userResized(to: frame, minimumSize: minimumSize) }
        }
    }

    var geometry: PluginPanelGeometry {
        layout?.geometry ?? PluginPanelGeometry(frame: panel.frame, isUserSized: false)
    }

    var title: String {
        get { panel.title }
        set {
            panel.title = newValue
            panel.setAccessibilityLabel(newValue)
        }
    }

    /// A remembered size comes back only for a page that may be resized;
    /// any other opens at its content's size where the pinned panel was.
    func show(near pointer: NSPoint, restoring pinned: PluginPanelGeometry? = nil) {
        hosting.view.layoutSubtreeIfNeeded()
        let restoring = resizing == nil ? pinned.map { PluginPanelGeometry(frame: $0.frame, isUserSized: false) } : pinned
        apply(PluginPanelLayout.opening(contentSize: contentSize ?? panel.frame.size, pointer: pointer, screens: screens(),
                                        restoring: restoring, minimumSize: minimumSize,
                                        resizableMinimum: resizing == nil ? nil : minimumSize))
        bringForward()
        // A choice field can be reachable by Tab without being an initial
        // focus target. Clear AppKit's automatic Pin selection whenever the
        // page has no desired component focus; keep declared/restored focus.
        if let pageModel, pageModel.focused == nil { _ = panel.makeFirstResponder(nil) }
    }

    func focus() {
        bringForward()
    }

    /// Key without activating: the panel is non-activating, so Spinnet does
    /// not come forward and the user's App keeps its focus state. Unpinned,
    /// the panel is at the normal level, where ordering a window of an App
    /// that is not active leaves it behind the active App's windows, so it
    /// is ordered front regardless.
    private func bringForward() {
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        sourceVisibilityChanged()
    }

    func close() {
        guard !isClosing else { return }
        isClosing = true
        sourceVisibilityChanged()
        panel.delegate = nil
        panel.close()
    }

    private func userClosed() {
        onUserClose?()
    }

    /// Centred under the pointer, its top just below it, and always inside
    /// the screen's visible frame.
    static func topLeft(for size: NSSize, near pointer: NSPoint, within visible: NSRect) -> NSPoint {
        PluginPanelLayout.besidePointer(size: size, pointer: pointer, visible: visible)
    }

    /// Puts the panel where `layout` says, and lets the content set the size
    /// or fill the panel accordingly.
    private func apply(_ newLayout: PluginPanelLayout) {
        // A panel starts out following its content.
        let followed = layout?.followsContent ?? true
        layout = newLayout
        if followed != newLayout.followsContent {
            fill.fillsPanel = !newLayout.followsContent
        }
        guard panel.frame != newLayout.frame else { return }
        isApplying = true
        panel.setFrame(newLayout.frame, display: true)
        isApplying = false
    }

    /// Following its content, the panel keeps its top and stays on screen
    /// as the view grows; a size the user chose is left alone.
    private func contentSizeChanged(to size: NSSize) {
        guard !isClosing, !panel.inLiveResize, size.width > 0, size.height > 0 else { return }
        let screens = screens()
        change(reports: false) { $0.contentSizeChanged(to: size, screens: screens) }
    }

    private func change(reports: Bool, _ update: (inout PluginPanelLayout) -> Void) {
        guard var changed = layout else { return }
        update(&changed)
        apply(changed)
        if reports { onGeometryChange?(changed.geometry) }
    }

    private func screensChanged() {
        let screens = screens()
        change(reports: true) { $0.screensChanged(screens) }
    }

    // MARK: - NSWindowDelegate

    /// Each step of a drag stays at or above the minimum, so the panel
    /// never shrinks past it only to spring back on release. AppKit's own
    /// `contentMinSize` cannot be relied on: the SwiftUI hosting view that
    /// is the panel's content view resets it.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        liveResizeProposal(frameSize)
    }

    /// The size a drag's step to `frameSize` is given.
    func liveResizeProposal(_ frameSize: NSSize) -> NSSize {
        let minimumSize = minimumSize
        return NSSize(width: max(frameSize.width, minimumSize.width), height: max(frameSize.height, minimumSize.height))
    }

    /// The size is the user's from the moment they take an edge.
    func windowWillStartLiveResize(_ notification: Notification) {
        change(reports: false) { $0.userBeganResizing() }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        let frame = panel.frame, minimumSize = minimumSize
        change(reports: true) { $0.userResized(to: frame, minimumSize: minimumSize) }
    }

    /// The user may drag the view; it then grows from where they left it.
    func windowDidMove(_ notification: Notification) {
        guard !isApplying, !panel.inLiveResize else { return }
        let frame = panel.frame
        change(reports: true) { $0.moved(to: frame) }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { sourceVisibilityChanged() }
    func windowDidMiniaturize(_ notification: Notification) { sourceVisibilityChanged() }
    func windowDidDeminiaturize(_ notification: Notification) { sourceVisibilityChanged() }

    func windowDidResignKey(_ notification: Notification) {
        // A Host Confirmation taking the keyboard is not the user leaving:
        // it confirms this view's operation and hands the keyboard back.
        if NSApp.windows.contains(where: { $0 is ConfirmationNSPanel && $0.isVisible }) { return }
        onResignKey?()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        userClosed()
        return false
    }

    var presentationSnapshot: (isVisible: Bool, isKey: Bool, frame: NSRect, becomesKeyOnlyIfNeeded: Bool,
                               isNonActivating: Bool) {
        (panel.isVisible, panel.isKeyWindow, panel.frame, panel.becomesKeyOnlyIfNeeded,
         panel.styleMask.contains(.nonactivatingPanel))
    }

    /// The panel's AppKit configuration, which Pin and the page's
    /// declaration change.
    var panelSnapshot: (level: NSWindow.Level, isFloating: Bool, isResizable: Bool, minimumSize: NSSize,
                        canBecomeKey: Bool, canBecomeMain: Bool, hidesOnDeactivate: Bool, isRestorable: Bool,
                        fills: Bool) {
        (panel.level, panel.isFloatingPanel, panel.styleMask.contains(.resizable), minimumSize,
         panel.canBecomeKey, panel.canBecomeMain, panel.hidesOnDeactivate, panel.isRestorable, fill.fillsPanel)
    }

    /// Resizes the panel as the user's drag of an edge does, for tests:
    /// AppKit's live resize cannot be driven without a real drag.
    func simulateUserResize(to frame: NSRect) {
        windowWillStartLiveResize(Notification(name: NSWindow.willStartLiveResizeNotification))
        isApplying = true
        panel.setFrame(frame, display: true)
        isApplying = false
        windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification))
    }

    /// Reacts as to `didChangeScreenParametersNotification`, for tests.
    func simulateScreenChange() { screensChanged() }

    var contentView: NSView? { panel.contentView }
}
