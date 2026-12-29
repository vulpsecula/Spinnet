import AppKit
import SpinnetWindowing

/// For a borderless window its content fills, such as the toast or the App
/// list: a shadow drawn in that window is cut off at the edges, and the
/// system's window shadow adds a dark line. The shadow has a window of its own
/// behind it, which clicks pass through.
final class HostWindowShadow {
    let window: NSPanel
    let view: HostWindowShadowView

    init(window: NSPanel = HostFeedbackPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 112)),
         margin: CGFloat = 40, casts: @escaping (_ dark: Bool) -> [NSShadow] = { [HostToastChip.shadow(dark: $0)] }) {
        self.window = window
        view = HostWindowShadowView(margin: margin, casts: casts)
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
        window.setFrame(caster.frame.insetBy(dx: -view.margin, dy: -view.margin), display: true)
    }
}

/// The window for a shadow that is attached to its caster.
final class HostShadowPanel: HostPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = true
        animationBehavior = .none
    }

    /// macOS keeps windows below the menu bar, which would part the shadow
    /// from a caster near the top of the screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Draws the shadows outside the caster only: it is translucent, and a shadow
/// under it would darken it.
final class HostWindowShadowView: HostView {
    var cornerRadius: CGFloat = HostStyle.Radius.chip { didSet { needsLayout = true } }
    let margin: CGFloat
    private let casts: (Bool) -> [NSShadow]
    private let layers: [CALayer]
    private let outside = CAShapeLayer()

    init(margin: CGFloat, casts: @escaping (_ dark: Bool) -> [NSShadow]) {
        self.margin = margin
        self.casts = casts
        layers = casts(false).map { _ in CALayer() }
        super.init()
        outside.fillRule = .evenOdd
        layer?.mask = outside
        for cast in layers {
            cast.shadowOpacity = 1
            layer?.addSublayer(cast)
        }
        setAccessibilityElement(false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let caster = bounds.insetBy(dx: margin, dy: margin)
        guard caster.width > 0, caster.height > 0 else { return }
        let radius = min(cornerRadius, min(caster.width, caster.height) / 2)
        let outline = CGPath(roundedRect: caster, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let around = CGMutablePath()
        around.addRect(bounds)
        around.addPath(outline)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for cast in layers {
            cast.frame = bounds
            cast.shadowPath = outline
        }
        outside.frame = bounds
        outside.path = around
        CATransaction.commit()
    }

    override func updateLayerColors() {
        for (cast, shadow) in zip(layers, casts(effectiveAppearance.isDark)) {
            cast.shadowColor = shadow.shadowColor?.cgColor
            cast.shadowRadius = shadow.shadowBlurRadius
            // The layer's y grows downwards in a flipped view, a shadow's upwards.
            cast.shadowOffset = CGSize(width: 0, height: isFlipped ? -shadow.shadowOffset.height : shadow.shadowOffset.height)
        }
    }
}
