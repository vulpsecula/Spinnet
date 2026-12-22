import AppKit

/// Scrolls up and down with the Host's overlay scroller, whatever style the
/// user's mouse makes macOS prefer.
final class HostScrollView: NSScrollView {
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
