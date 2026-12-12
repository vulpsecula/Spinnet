import AppKit

/// The 0.5-point hairline between the rows of a single-layer card, in the
/// card's line colour, across the width.
final class SettingsRowDividerView: HostView {
    override init() {
        super.init()
        observeDisplayOptionsForColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 0.5) }

    override func draw(_ dirtyRect: NSRect) {
        HostStyle.Settings.cardLine.setFill()
        bounds.fill()
    }

    override func updateLayerColors() { needsDisplay = true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
