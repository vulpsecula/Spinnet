import AppKit

/// A copied image over one row of controls, so the window is nearly all image.
final class ClipboardHistoryImageDetailContentView: HostView {
    /// Goes to the image before (-1) or after (1) this one in the history.
    struct Stepper {
        var canStep: (Int) -> Bool
        var step: (Int) -> Void
    }

    private typealias Controls = ClipboardHistoryControls
    private static let rowHeight = HostStyle.Settings.Control.lg
    /// What the view keeps around the image.
    static let chrome = NSSize(width: 2 * HostStyle.panelSurfaceInset, height: rowHeight)
    /// The narrowest the control row fits in, and room for a small image.
    static let smallestSize = NSSize(width: 480, height: 276)

    private let card = HostCard(padding: 0)
    private let source: HostLabel
    private let percent = ClipboardHistoryControls.label("100%", style: HostTextStyle(size: 12, monospacedDigit: true),
                                                        color: .secondaryLabelColor)
    private let scroll: ClipboardHistoryImageScrollView?
    private let content: NSView
    private let stepper: Stepper?
    private var magnificationObserver: NSObjectProtocol?
    private let restore: (Bool) -> Void
    private lazy var previous = circleButton(.chevronLeft, help: localized("Previous Image")) { $0.stepper?.step(-1) }
    private lazy var next = circleButton(.chevronRight, help: localized("Next Image")) { $0.stepper?.step(1) }
    private lazy var zoomOut = circleButton(.minus, help: localized("Zoom Out"), key: "-") { $0.scroll?.zoomOut() }
    private lazy var zoomIn = circleButton(.plus, help: localized("Zoom In"), key: "=") { $0.scroll?.zoomIn() }
    private lazy var fit = ClipboardHistoryButton(localized("Fit"), small: true, key: "9") { [weak self] in self?.scroll?.show(.whole) }
    private lazy var actual = ClipboardHistoryButton(localized("Actual Size"), small: true, key: "0") { [weak self] in self?.scroll?.show(.actualSize) }
    private lazy var copy = ClipboardHistoryButton(localized("Copy"), small: true) { [weak self] in self?.restore(false) }
    private lazy var paste = ClipboardHistoryButton(localized("Paste"), small: true, key: "\r") { [weak self] in self?.restore(true) }

    /// `actualSize` is the image's size at 100%; nil takes the image's own.
    init(image: NSImage?, actualSize: NSSize? = nil, source: String, stepper: Stepper? = nil, restore: @escaping (Bool) -> Void) {
        self.restore = restore
        self.stepper = stepper
        self.source = Controls.label(source, style: HostStyle.Settings.Font.bodySm)
        scroll = image.map { ClipboardHistoryImageScrollView(image: $0, actualSize: actualSize ?? ClipboardHistoryImageFit.actualSize(of: $0, backingScale: 1)) }
        content = scroll ?? Controls.label(localized("This image could not be read."))
        super.init()
        addSubview(card)
        // A surface 8 in from the panel: radius 14 (DESIGN.md, Shapes).
        card.layer?.cornerRadius = HostStyle.panelSurfaceRadius
        card.contentView.addSubview(content)
        percent.alignment = .center
        paste.isPrimary = true
        fit.isBordered = false
        fit.font = HostStyle.Settings.Font.bodySmStrong.nsFont(scale: 1)
        actual.isBordered = false
        actual.font = HostStyle.Settings.Font.bodySmStrong.nsFont(scale: 1)
        for view in (stepper == nil ? [] : [previous, next]) + [self.source, zoomOut, percent, zoomIn, fit, actual, copy, paste] {
            addSubview(view)
        }
        for button in [zoomOut, zoomIn, fit, actual, copy, paste] { button.isEnabled = image != nil }
        updateSteps()
        guard let scroll else { return }
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = HostStyle.panelSurfaceRadius
        scroll.layer?.masksToBounds = true
        scroll.onMenu = { [weak self] in self?.imageMenu() }
        scroll.contentView.postsBoundsChangedNotifications = true
        magnificationObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updatePercent() } }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit {
        if let magnificationObserver { NotificationCenter.default.removeObserver(magnificationObserver) }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.smallestSize.height) }

    /// The history changed: there may be another image before or after now.
    func updateSteps() {
        previous.isEnabled = stepper?.canStep(-1) == true
        next.isEnabled = stepper?.canStep(1) == true
    }

    private func updatePercent() {
        guard let scroll else { return }
        percent.text = "\(Int((scroll.magnification * 100).rounded()))%"
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.panelSurfaceInset
        let bodyHeight = max(0, bounds.height - Self.rowHeight)
        card.frame = NSRect(x: inset, y: 0, width: max(0, bounds.width - 2 * inset), height: bodyHeight)
        if let scroll {
            scroll.frame = NSRect(origin: .zero, size: card.frame.size)
            scroll.roomChanged()
            updatePercent()
        } else {
            Controls.place(content, x: (card.frame.width - content.intrinsicContentSize.width) / 2, centerY: bodyHeight / 2)
        }
        let center = bodyHeight + Self.rowHeight / 2
        let actions = Controls.placeTrailing([copy, paste], edge: bounds.width - HostStyle.panelContentInset, centerY: center, spacing: 8)
        // From 16 in: the steps, the zoom, then the two sizes, 16 between
        // the groups and 8 within one.
        var x = HostStyle.panelContentInset
        let groups: [[NSView]] = (stepper == nil ? [] : [[previous, next]]) + [[zoomOut, percent, zoomIn], [fit, actual]]
        for group in groups {
            for view in group {
                let size = view === percent ? NSSize(width: 36, height: 16) : view.intrinsicContentSize
                Controls.place(view, x: x, centerY: center, size: size)
                x = view.frame.maxX + HostStyle.Settings.Space.s2
            }
            x += HostStyle.Settings.Space.s2
        }
        // Where it was copied from takes what is left, or stays out of it.
        let room = actions - HostStyle.Settings.Space.s2 - x
        let width = min(max(0, room), source.intrinsicContentSize.width)
        source.isHidden = room < 48
        Controls.place(source, x: actions - HostStyle.Settings.Space.s2 - width, centerY: center, size: NSSize(width: width, height: 16))
    }

    private func imageMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        // The history's own items for a copy, by the same names.
        menu.addItem(HostMenuItem(localized("Paste"), icon: .clipboardList) { [weak self] in self?.restore(true) })
        menu.addItem(HostMenuItem(localized("Copy to Clipboard"), icon: .copy) { [weak self] in self?.restore(false) })
        return menu
    }

    private func circleButton(_ icon: LucideIcon, help: String, key: String = "",
                              action: @escaping (ClipboardHistoryImageDetailContentView) -> Void) -> ClipboardHistoryButton {
        let button = ClipboardHistoryButton(small: true, image: icon.image(size: 13), help: help, key: key) { [weak self] in
            if let self { action(self) }
        }
        button.isCircular = true
        button.accessibleName = help
        button.preferredSize = NSSize(width: 24, height: 24)
        button.clipsToBounds = true
        return button
    }
}
