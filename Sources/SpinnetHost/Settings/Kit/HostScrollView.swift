import AppKit

/// Scrolls up and down with the Host's overlay scroller, whatever style the
/// user's mouse makes macOS prefer.
class HostScrollView: NSScrollView {
    /// Fades the lower edge while the content goes on below it. The scroller
    /// shows only while scrolling, so content cut off between two cards would
    /// otherwise look complete.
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

    /// Whether there is more below what shows.
    var continuesBelow: Bool {
        guard let documentView else { return false }
        return documentView.frame.maxY - contentView.bounds.maxY > 1
    }

    /// Follows every scroll and every change of the content's height.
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
