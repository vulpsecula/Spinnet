import AppKit

/// The glass a button or pop-up lies on (DESIGN.md, Components: radius 10,
/// glass): system Liquid Glass on macOS 26 and later, tinted for a primary
/// button; before that the glass colour. On a white panel white glass has
/// nothing to bend, so in Light a hairline and a short shadow give it its
/// edge, as on Settings' own buttons. Under Increase Contrast it has a
/// border, as a field does. It takes no clicks: the control in front of it
/// does.
final class HostControlGlass: HostView {
    var cornerRadius: CGFloat { didSet { if cornerRadius != oldValue { refreshLayerColors(); needsLayout = true } } }
    /// A primary button's accent.
    var tint: NSColor? { didSet { refreshLayerColors() } }

    private var effect: NSView?
    /// The shadow falls outside the shape only: glass would show it through.
    let cast = CALayer()
    private let outside = CALayer()
    private let outsideShape = CAShapeLayer()
    /// The hairline, and before macOS 26 the glass colour.
    let edge = CALayer()
    private static let shadowReach: CGFloat = 4

    init(cornerRadius: CGFloat = HostStyle.Settings.Radius.sm) {
        self.cornerRadius = cornerRadius
        super.init()
        clipsToBounds = false
        setAccessibilityElement(false)
        outsideShape.fillRule = .evenOdd
        outside.mask = outsideShape
        outside.addSublayer(cast)
        cast.shadowRadius = 1.25
        cast.shadowOffset = CGSize(width: 0, height: 1)
        cast.shadowOpacity = 1
        edge.cornerCurve = .continuous
        edge.zPosition = 1
        // No corner radius on the view's own layer: AppKit then clips the
        // view, and its shadow with it.
        layer?.addSublayer(outside)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
            addSubview(glass)
            effect = glass
        }
        layer?.addSublayer(edge)
        observeDisplayOptionsForColors()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The control it lies in lets the shadow out.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        superview?.clipsToBounds = false
    }

    override func layout() {
        super.layout()
        effect?.frame = bounds
        withoutLayerActions {
            let shape = CGPath(roundedRect: bounds, cornerWidth: min(cornerRadius, bounds.width / 2),
                               cornerHeight: min(cornerRadius, bounds.height / 2), transform: nil)
            let around = CGMutablePath()
            around.addRect(bounds.insetBy(dx: -Self.shadowReach, dy: -Self.shadowReach))
            around.addPath(shape)
            outside.frame = bounds
            outsideShape.frame = bounds
            outsideShape.path = around
            cast.frame = bounds
            cast.shadowPath = shape
            edge.frame = bounds
        }
    }

    override func updateLayerColors() {
        let contrast = HostStyle.increaseContrast
        withoutLayerActions {
            if #available(macOS 26.0, *), let glass = effect as? NSGlassEffectView {
                glass.cornerRadius = cornerRadius
                glass.tintColor = tint
            } else {
                edge.backgroundColor = (tint ?? HostStyle.Settings.buttonGlass.0).cgColor
            }
            cast.shadowColor = Self.shade(0.10).cgColor
            edge.cornerRadius = cornerRadius
            edge.borderWidth = contrast ? 1 : HostStyle.Settings.hairline
            edge.borderColor = (contrast ? HostStyle.quietFill(0.4) : Self.shade(0.12)).cgColor
        }
    }

    /// Black in Light. In Dark the glass is lighter than the panel and needs
    /// neither.
    private static func shade(_ opacity: CGFloat) -> NSColor {
        HostStyle.dynamic(light: 0x000000, dark: 0x000000, lightAlpha: opacity, darkAlpha: 0)
    }
}
