import AppKit
import SpinnetWindowing

/// The chip fills its window, so a shadow drawn there is cut off at the edges,
/// and the system's window shadow adds a dark line. The shadow has a window of
/// its own behind it, which clicks pass through.
final class HostToastShadow {
    static let margin: CGFloat = 40

    let window: HostFeedbackPanel
    let view = HostToastShadowView()

    init() {
        window = HostFeedbackPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 112))
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.setAccessibilityElement(false)
        window.contentView = view
    }

    func show(behind chip: NSWindow, cornerRadius: CGFloat) {
        view.cornerRadius = cornerRadius
        window.appearance = chip.appearance
        window.setFrame(chip.frame.insetBy(dx: -Self.margin, dy: -Self.margin), display: true)
        window.order(.below, relativeTo: chip.windowNumber)
    }

    func hide() { window.orderOut(nil) }
}

/// Draws the shadow outside the chip only: the chip is translucent, and a
/// shadow under it would darken it.
final class HostToastShadowView: HostView {
    var cornerRadius: CGFloat = HostStyle.Radius.chip { didSet { needsLayout = true } }
    private let cast = CALayer()
    private let outside = CAShapeLayer()

    override init() {
        super.init()
        outside.fillRule = .evenOdd
        layer?.mask = outside
        layer?.addSublayer(cast)
        cast.shadowOpacity = 1
        setAccessibilityElement(false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let chip = bounds.insetBy(dx: HostToastShadow.margin, dy: HostToastShadow.margin)
        guard chip.width > 0, chip.height > 0 else { return }
        let radius = min(cornerRadius, min(chip.width, chip.height) / 2)
        let outline = CGPath(roundedRect: chip, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let around = CGMutablePath()
        around.addRect(bounds)
        around.addPath(outline)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cast.frame = bounds
        cast.shadowPath = outline
        outside.frame = bounds
        outside.path = around
        CATransaction.commit()
    }

    override func updateLayerColors() {
        let shadow = HostToastChip.shadow(dark: effectiveAppearance.isDark)
        cast.shadowColor = shadow.shadowColor?.cgColor
        cast.shadowRadius = shadow.shadowBlurRadius
        // The layer's y grows downwards in a flipped view, a shadow's upwards.
        cast.shadowOffset = CGSize(width: 0, height: isFlipped ? -shadow.shadowOffset.height : shadow.shadowOffset.height)
    }
}
