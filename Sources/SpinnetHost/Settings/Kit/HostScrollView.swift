import AppKit

class HostScrollView: NSScrollView {
    var fadesEdges = true { didSet { updateFade() } }

    private static let fadeHeight: CGFloat = 56
    var fadeLength: CGFloat { min(Self.fadeHeight, bounds.height / 4) }
    private let fade: CAGradientLayer = {
        let fade = CAGradientLayer()
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: 1)
        return fade
    }()

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        updateFade()
    }

    override func layout() {
        super.layout()
        updateFade()
    }

    private func updateFade() {
        let length = fadeLength
        let visible = contentView.bounds, document = documentView?.frame ?? visible
        let above = visible.minY - document.minY, below = document.maxY - visible.maxY
        // Glass under a mask loses its backdrop, so there is none while nothing is hidden.
        guard fadesEdges, length > 0, max(above, below) > 0 else {
            if layer?.mask === fade { layer?.mask = nil }
            return
        }
        wantsLayer = true
        if layer?.mask !== fade { layer?.mask = fade }
        func edge(hiding hidden: CGFloat) -> CGColor {
            NSColor.black.withAlphaComponent(1 - min(max(hidden, 0) / length, 1)).cgColor
        }
        withoutLayerActions {
            // A page's clip view can be wider than the scroll view.
            fade.frame = NSRect(x: min(0, contentView.frame.minX), y: 0,
                                width: max(bounds.width, contentView.frame.width), height: bounds.height)
            fade.colors = [edge(hiding: above), NSColor.black.cgColor,
                           NSColor.black.cgColor, edge(hiding: below)]
            fade.locations = [0, NSNumber(value: Double(length / bounds.height)),
                              NSNumber(value: Double(1 - length / bounds.height)), 1]
        }
    }

    /// Scrolls until `rect` of `view` is on view and clear of the faded edges.
    func reveal(_ rect: NSRect, of view: NSView) {
        guard let documentView else { return }
        let shown = documentView.convert(rect, from: view).insetBy(dx: 0, dy: -fadeLength)
        documentView.scrollToVisible(shown.intersection(documentView.bounds))
    }

    func installHostScroller() {
        restoreOverlayStyle()
        NotificationCenter.default.addObserver(self, selector: #selector(restoreOverlayStyle),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    @objc private func restoreOverlayStyle() {
        if !(verticalScroller is HostScroller) { verticalScroller = HostScroller() }
        if !hasVerticalScroller { hasVerticalScroller = true }
        if hasHorizontalScroller { hasHorizontalScroller = false }
        if scrollerStyle != .overlay { scrollerStyle = .overlay }
        if !autohidesScrollers { autohidesScrollers = true }
    }
}
