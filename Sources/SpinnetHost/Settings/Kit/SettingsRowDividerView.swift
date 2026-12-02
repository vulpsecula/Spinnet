import AppKit

/// SwiftUI's SettingsRowDivider: a 0.5-point hairline of Chrome.line(0.10)
/// across the width.
final class SettingsRowDividerView: HostView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 0.5) }

    override func draw(_ dirtyRect: NSRect) {
        HostStyle.Chrome.line(0.10).setFill()
        bounds.fill()
    }

    override func updateLayerColors() { needsDisplay = true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
