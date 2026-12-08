import AppKit
import QuartzCore

final class PageColouredBarComponentView: HostView {
    private let fill = CALayer()
    var value: Double = 0 { didSet { needsLayout = true } }
    var color: NSColor = .controlAccentColor { didSet { refreshLayerColors() } }

    override init() {
        super.init()
        layer?.cornerRadius = 3
        fill.cornerRadius = 3
        layer?.addSublayer(fill)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { .init(width: NSView.noIntrinsicMetric, height: 6) }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.faded(.secondaryLabelColor, 0.2).cgColor
        fill.backgroundColor = color.cgColor
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = CGRect(x: 0, y: 0, width: pixelRounded(bounds.width * min(max(value, 0), 1)), height: bounds.height)
        CATransaction.commit()
    }
}
