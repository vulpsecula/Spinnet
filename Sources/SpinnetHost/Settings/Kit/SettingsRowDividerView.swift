import AppKit

final class SettingsRowDividerView: HostView {
    private let inset: CGFloat

    init(inset: CGFloat = 0) {
        self.inset = inset
        super.init()
        observeDisplayOptionsForColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        // Auto Layout can round a half-point separator down to zero on a 1x display.
        NSSize(width: NSView.noIntrinsicMetric, height: pixelRounded(HostStyle.Settings.hairline, .up))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        invalidateIntrinsicContentSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        invalidateIntrinsicContentSize()
    }

    override func draw(_ dirtyRect: NSRect) {
        HostStyle.Settings.cardLine.setFill()
        bounds.insetBy(dx: min(inset, bounds.width / 2), dy: 0).fill()
    }

    override func updateLayerColors() { needsDisplay = true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
