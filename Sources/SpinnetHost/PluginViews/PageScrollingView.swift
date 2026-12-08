import AppKit

/// An overflow region with the transient scroller of a SwiftUI ScrollView.
final class PageScrollingView: NSScrollView {
    init() {
        super.init(frame: .zero)
        borderType = .noBorder
        drawsBackground = false
        hasVerticalScroller = true
        scrollerStyle = .overlay
        autohidesScrollers = true
        focusRingType = .none
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var acceptsFirstResponder: Bool { false }
}
