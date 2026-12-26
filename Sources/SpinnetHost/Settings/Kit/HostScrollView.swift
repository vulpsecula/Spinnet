import AppKit

class HostScrollView: NSScrollView {
    var fadesLowerEdge = false {
        didSet {
            wantsLayer = true
            layer?.mask = fadesLowerEdge ? fade : nil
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

    var continuesBelow: Bool {
        guard let documentView else { return false }
        return documentView.frame.maxY - contentView.bounds.maxY > 1
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        updateFade()
    }

    override func layout() {
        super.layout()
        updateFade()
    }

    private func updateFade() {
        guard fadesLowerEdge else { return }
        let fading = continuesBelow && bounds.height > Self.fadeHeight
        withoutLayerActions {
            fade.frame = bounds
            fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.black.withAlphaComponent(fading ? 0 : 1).cgColor]
            fade.locations = [0, NSNumber(value: fading ? Float(1 - Self.fadeHeight / bounds.height) : 1), 1]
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
