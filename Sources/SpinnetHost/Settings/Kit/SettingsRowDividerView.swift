import AppKit

/// The 0.5-point hairline between the rows of a single-layer card, in the
/// card's line colour, across the width.
final class SettingsRowDividerView: HostView {
    private let inset: CGFloat

    init(inset: CGFloat = 0) {
        self.inset = inset
        super.init()
        observeDisplayOptionsForColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: HostStyle.Settings.hairline) }

    override func draw(_ dirtyRect: NSRect) {
        HostStyle.Settings.cardLine.setFill()
        bounds.insetBy(dx: min(inset, bounds.width / 2), dy: 0).fill()
    }

    override func updateLayerColors() { needsDisplay = true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
