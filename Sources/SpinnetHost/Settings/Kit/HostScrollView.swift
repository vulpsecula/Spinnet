import AppKit

class HostScrollView: NSScrollView {
    var fadesEdges = false {
        didSet {
            wantsLayer = true
            layer?.mask = fadesEdges ? fade : nil
            updateFade()
        }
    }

    private static let fadeHeight: CGFloat = 56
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
        guard fadesEdges, bounds.height > 0 else { return }
        let length = min(Self.fadeHeight, bounds.height / 2)
        let visible = contentView.bounds, document = documentView?.frame ?? visible
        func edge(hiding hidden: CGFloat) -> CGColor {
            NSColor.black.withAlphaComponent(1 - min(max(hidden, 0) / length, 1)).cgColor
        }
        withoutLayerActions {
            fade.frame = bounds
            fade.colors = [edge(hiding: visible.minY - document.minY), NSColor.black.cgColor,
                           NSColor.black.cgColor, edge(hiding: document.maxY - visible.maxY)]
            fade.locations = [0, NSNumber(value: Double(length / bounds.height)),
                              NSNumber(value: Double(1 - length / bounds.height)), 1]
        }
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
