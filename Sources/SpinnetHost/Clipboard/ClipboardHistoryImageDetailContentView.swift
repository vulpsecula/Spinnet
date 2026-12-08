import AppKit

final class ClipboardHistoryImageDetailContentView: HostView {
    private typealias Controls = ClipboardHistoryControls
    private let zoom = ClipboardHistoryZoom()
    private let divider = ClipboardHistoryControls.divider()
    private let verticalDivider = ClipboardHistoryControls.divider()
    private let source: HostLabel
    private let percent = ClipboardHistoryControls.label("100%", style: HostTextStyle(size: 11, monospacedDigit: true),
                                                        color: .labelColor)
    private let content: NSView
    private var magnificationObserver: NSObjectProtocol?
    private let restore: (Bool) -> Void
    private lazy var zoomOut = zoomButton("minus.magnifyingglass", help: localized("Zoom Out"), key: "-") { $0.zoom(by: 1 / 1.25) }
    private lazy var zoomIn = zoomButton("plus.magnifyingglass", help: localized("Zoom In"), key: "=") { $0.zoom(by: 1.25) }
    private lazy var fit = ClipboardHistoryButton(localized("Fit"), small: true, key: "9") { [weak self] in self?.zoom.fit() }
    private lazy var actual = ClipboardHistoryButton(localized("Actual Size"), small: true, key: "0") { [weak self] in self?.zoom.zoom(to: 1) }
    private lazy var copy = ClipboardHistoryButton(localized("Copy"), small: true) { [weak self] in self?.restore(false) }
    private lazy var paste = ClipboardHistoryButton(localized("Paste"), small: true, key: "\r") { [weak self] in self?.restore(true) }

    init(image: NSImage?, source: String, restore: @escaping (Bool) -> Void) {
        self.restore = restore
        if let rep = image?.representations.first {
            self.source = Controls.label("\(rep.pixelsWide) × \(rep.pixelsHigh) · \(source)", style: HostTextStyle(size: 11))
        } else {
            self.source = Controls.label(source, style: HostTextStyle(size: 11))
        }
        let scroll = image.map(Self.makeScrollView)
        content = scroll ?? Controls.label(localized("This image could not be read."))
        super.init()
        for view in [content, divider, self.source, zoomOut, percent, zoomIn, fit, actual, verticalDivider, copy, paste] {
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
        let bodyHeight = max(0, bounds.height - 37)
        if content is NSScrollView {
            content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bodyHeight)
        } else {
            Controls.place(content, x: (bounds.width - content.intrinsicContentSize.width) / 2, centerY: bodyHeight / 2)
        }
        divider.frame = NSRect(x: 0, y: bodyHeight, width: bounds.width, height: 1)
        let footerMiddle = bounds.height - 18
        var x = Controls.placeTrailing([copy, paste], edge: bounds.width - 12, centerY: footerMiddle, spacing: 8)
        Controls.place(verticalDivider, x: x - 1, centerY: footerMiddle, size: NSSize(width: 1, height: 16))
        x = Controls.placeTrailing([zoomIn, fit, actual], edge: x - 9, centerY: footerMiddle, spacing: 8)
        let percentSize = percent.intrinsicContentSize
        let percentWidth = max(44, percentSize.width)
        Controls.place(percent, x: x - percentWidth + (percentWidth - percentSize.width) / 2, centerY: footerMiddle)
        x = Controls.placeTrailing([zoomOut], edge: x - percentWidth - 8, centerY: footerMiddle, spacing: 8)
        Controls.place(source, x: 12, centerY: footerMiddle,
                       size: NSSize(width: max(0, min(source.intrinsicContentSize.width, x - 37)), height: 14))
    }

    private func zoomButton(_ symbol: String, help: String, key: String,
                            action: @escaping (ClipboardHistoryZoom) -> Void) -> ClipboardHistoryButton {
        let button = ClipboardHistoryButton(small: true, image: Controls.symbol(symbol, size: 11), help: help, key: key) {
            [weak self] in
            if let self { action(self.zoom) }
        }
        button.accessibleName = help
        button.preferredSize = NSSize(width: button.intrinsicContentSize.width, height: 19)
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
        scrollView.backgroundColor = .windowBackgroundColor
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
