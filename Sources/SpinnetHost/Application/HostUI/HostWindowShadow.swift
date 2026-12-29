import AppKit
import SpinnetWindowing

/// For a borderless window its content fills, such as the toast or the App
/// list: a shadow drawn in that window is cut off at the edges, and the
/// system's window shadow adds a dark line. The shadow has a window of its own
/// behind it, which clicks pass through.
final class HostWindowShadow {
    static let margin: CGFloat = 40

    let window: NSPanel
    let view = HostWindowShadowView()

    init(window: NSPanel = HostFeedbackPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 112))) {
        self.window = window
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.setAccessibilityElement(false)
        window.contentView = view
    }

    func show(behind caster: NSWindow, cornerRadius: CGFloat) {
        fit(caster, cornerRadius: cornerRadius)
        window.order(.below, relativeTo: caster.windowNumber)
    }

    /// Follows a window that belongs to another one, as its child.
    func attach(to caster: NSWindow, cornerRadius: CGFloat) {
        fit(caster, cornerRadius: cornerRadius)
        window.level = caster.level
        caster.addChildWindow(window, ordered: .below)
    }

    func hide() {
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
    }

    private func fit(_ caster: NSWindow, cornerRadius: CGFloat) {
        view.cornerRadius = cornerRadius
        window.appearance = caster.appearance
        window.setFrame(caster.frame.insetBy(dx: -Self.margin, dy: -Self.margin), display: true)
    }
}

/// Draws the shadow outside the chip only: the chip is translucent, and a
/// shadow under it would darken it.
final class HostWindowShadowView: HostView {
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
        let chip = bounds.insetBy(dx: HostWindowShadow.margin, dy: HostWindowShadow.margin)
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
