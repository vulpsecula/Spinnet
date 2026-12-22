import AppKit

final class ClipboardHistoryImageDetailContentView: HostView {
    private typealias Controls = ClipboardHistoryControls
    private let zoom = ClipboardHistoryZoom()
    private let card = HostCard(padding: 0)
    private let source: HostLabel
    private let percent = ClipboardHistoryControls.label("100%", style: HostTextStyle(size: 12, monospacedDigit: true),
                                                        color: .secondaryLabelColor)
    private let content: NSView
    private var magnificationObserver: NSObjectProtocol?
    private let restore: (Bool) -> Void
    private lazy var zoomOut = zoomButton(.minus, help: localized("Zoom Out"), key: "-") { $0.zoom(by: 1 / 1.25) }
    private lazy var zoomIn = zoomButton(.plus, help: localized("Zoom In"), key: "=") { $0.zoom(by: 1.25) }
    private lazy var fit = ClipboardHistoryButton(localized("Fit"), small: true, key: "9") { [weak self] in self?.zoom.fit() }
    private lazy var actual = ClipboardHistoryButton(localized("Actual Size"), small: true, key: "0") { [weak self] in self?.zoom.zoom(to: 1) }
    private lazy var copy = ClipboardHistoryButton(localized("Copy"), small: true) { [weak self] in self?.restore(false) }
    private lazy var paste = ClipboardHistoryButton(localized("Paste"), small: true, key: "\r") { [weak self] in self?.restore(true) }

    init(image: NSImage?, source: String, restore: @escaping (Bool) -> Void) {
        self.restore = restore
        if let rep = image?.representations.first {
            self.source = Controls.label(localized("\(rep.pixelsWide) × \(rep.pixelsHigh), \(source)"), style: HostStyle.Settings.Font.bodySm)
        } else {
            self.source = Controls.label(source, style: HostStyle.Settings.Font.bodySm)
        }
        let scroll = image.map(Self.makeScrollView)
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
        for view in [self.source, zoomOut, percent, zoomIn, fit, actual, copy, paste] {
            addSubview(view)
        }
        for button in [zoomOut, zoomIn, fit, actual, copy, paste] { button.isEnabled = image != nil }
        guard let scroll else { return }
        zoom.scrollView = scroll
        scroll.onFirstLayout = { [weak zoom] in zoom?.fit() }
        scroll.contentView.postsBoundsChangedNotifications = true
        magnificationObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak self, weak scroll] _ in
            MainActor.assumeIsolated {
                guard let self, let scroll else { return }
                self.percent.text = "\(Int((scroll.magnification * 100).rounded()))%"
                self.needsLayout = true
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    deinit {
        if let magnificationObserver { NotificationCenter.default.removeObserver(magnificationObserver) }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 280 - HostStyle.titleBarHeight) }

    override func layout() {
        super.layout()
        let inset = HostStyle.panelSurfaceInset
        let bodyHeight = max(0, bounds.height - 120)
        card.frame = NSRect(x: inset, y: 0, width: max(0, bounds.width - 2 * inset), height: bodyHeight)
        if content is NSScrollView {
            content.frame = NSRect(origin: .zero, size: card.frame.size)
            content.wantsLayer = true
            content.layer?.cornerRadius = HostStyle.panelSurfaceRadius
            content.layer?.masksToBounds = true
        } else {
            Controls.place(content, x: (card.frame.width - content.intrinsicContentSize.width) / 2, centerY: bodyHeight / 2)
        }
        _ = Controls.placeTrailing([copy, paste], edge: bounds.width - HostStyle.panelContentInset, centerY: bounds.height - 30, spacing: 8)
        let center = bodyHeight + 22
        // The zoom row runs 16 in, 8 apart, and 16 before Fit.
        let rowInset = HostStyle.panelContentInset
        var x = rowInset
        for view in [zoomOut, percent, zoomIn, fit, actual] as [NSView] {
            if view === fit { x += HostStyle.Settings.Space.s2 }
            let size = view === percent ? NSSize(width: 36, height: 16) : view.intrinsicContentSize
            Controls.place(view, x: x, centerY: center, size: size)
            x = view.frame.maxX + 8
        }
        let width = min(max(0, bounds.width - rowInset - x), source.intrinsicContentSize.width)
        Controls.place(source, x: bounds.width - rowInset - width, centerY: center,
                       size: NSSize(width: width, height: 16))
    }

    private func zoomButton(_ icon: PhosphorIcon, help: String, key: String,
                            action: @escaping (ClipboardHistoryZoom) -> Void) -> ClipboardHistoryButton {
        let button = ClipboardHistoryButton(small: true, image: icon.image(size: 13), help: help, key: key) {
            [weak self] in
            if let self { action(self.zoom) }
        }
        button.isCircular = true
        button.accessibleName = help
        button.preferredSize = NSSize(width: 24, height: 24)
        button.clipsToBounds = true
        return button
    }

    private static func makeScrollView(_ image: NSImage) -> ClipboardHistoryFittingScrollView {
        let scrollView = ClipboardHistoryFittingScrollView()
        scrollView.contentView = ClipboardHistoryCenteringClipView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.05
        scrollView.maxMagnification = 16
        scrollView.drawsBackground = false
        // Actual Size shows one image pixel per point.
        let rep = image.representations.first
        let pixelSize = NSSize(width: rep?.pixelsWide ?? 0, height: rep?.pixelsHigh ?? 0)
        let size = pixelSize.width > 0 && pixelSize.height > 0 ? pixelSize : image.size
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: size))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityLabel(localized("Copied image"))
        scrollView.documentView = imageView
        return scrollView
    }
}

/// Zooms with a pinch, ⌘+ and ⌘−, and scrolls when the image is larger than
/// the window.
class ClipboardHistoryZoom {
    weak var scrollView: NSScrollView?

    func fit() {
        guard let scrollView, let size = scrollView.documentView?.frame.size, size.width > 0, size.height > 0 else { return }
        let bounds = scrollView.contentSize
        let scale = min(1, bounds.width / size.width, bounds.height / size.height)
        scrollView.magnification = max(scrollView.minMagnification, scale)
    }

    func zoom(to value: CGFloat) {
        guard let scrollView else { return }
        let center = NSPoint(x: scrollView.contentView.bounds.midX, y: scrollView.contentView.bounds.midY)
        scrollView.setMagnification(value, centeredAt: center)
    }

    func zoom(by factor: CGFloat) {
        guard let scrollView else { return }
        zoom(to: min(scrollView.maxMagnification, max(scrollView.minMagnification, scrollView.magnification * factor)))
    }
}
