import AppKit
import QuartzCore

// What the Settings controls share: the pill content and its capsule
// artwork, the cell that reports presses, and the label placement.

@MainActor
final class SettingsPillContent: NSView {
    let label: HostLabel
    let shape = SettingsCapsuleLayer()
    private let padding: CGFloat
    private let height: CGFloat

    init(title: String, fontSize: CGFloat, padding: CGFloat, height: CGFloat) {
        self.padding = padding
        self.height = height
        label = HostLabel(title, style: HostTextStyle(size: fontSize, weight: .semibold))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.allowsGroupOpacity = false
        layer?.addSublayer(shape)
        setAccessibilityElement(false)
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: label.intrinsicContentSize.width + 2 * padding, height: height)
    }

    override func layout() {
        super.layout()
        withoutLayerActions { shape.resize(to: bounds) }
        placeSettingsLabel(label, inside: bounds.insetBy(dx: padding, dy: 0))
    }
}

// NSButton uses its cell for tracking and for keyboard and accessibility
// activation. Supply the artwork in the view while keeping those semantics.
final class SettingsActionCell: NSButtonCell {
    var highlightChanged: (() -> Void)?

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {}

    override var isHighlighted: Bool {
        didSet { if oldValue != isHighlighted { highlightChanged?() } }
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        let wasHighlighted = isHighlighted
        super.highlight(flag, withFrame: cellFrame, in: controlView)
        if wasHighlighted != isHighlighted { highlightChanged?() }
    }
}

extension NSButton {
    func installSettingsCell(title: String, target: AnyObject? = nil, action: Selector,
                             highlightChanged: (() -> Void)? = nil) {
        let cell = SettingsActionCell(textCell: title)
        self.cell = cell
        self.title = title
        cell.highlightChanged = highlightChanged
        isBordered = false
        focusRingType = .exterior
        setButtonType(.momentaryChange)
        self.target = target ?? self
        self.action = action
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        wantsLayer = true
    }
}

extension NSView {
    var settingsAccessibilityFrame: NSRect {
        window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? .zero
    }
}

@MainActor
func placeSettingsLabel(_ label: HostLabel, inside rect: NSRect,
                        rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero) {
    guard !rect.isEmpty else { label.frame = .zero; return }
    let width = min(label.intrinsicContentSize.width, rect.width)
    let x = label.pixelRounded(rect.midX - width / 2)
    let height = settingsLabelHeight(label, width: width)
    let top = label.pixelRounded((rect.height - height) / 2, rounding)
    label.frame = NSRect(x: x, y: rect.maxY - height - top, width: width, height: height)
}

@MainActor
func settingsLabelHeight(_ label: HostLabel, width: CGFloat) -> CGFloat {
    let natural = label.intrinsicContentSize
    guard width > 0, width < natural.width, label.minimumScaleFactor < 1, label.window != nil else {
        return natural.height
    }
    // The label's accessibility frame reports the height of the actual
    // line, including any shrink caused by the width of the label.
    label.setFrameSize(NSSize(width: width, height: natural.height))
    return label.accessibilityFrame().height
}

func withoutLayerActions(_ updates: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    updates()
    CATransaction.commit()
}

/// A capsule, or a rounded rectangle when `radius` is given.
func settingsCapsule(_ rect: NSRect, radius: CGFloat? = nil) -> NSBezierPath {
    let radius = max(0, min(radius ?? .greatestFiniteMagnitude, rect.width / 2, rect.height / 2))
    return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func settingsCapsulePath(_ rect: CGRect, radius: CGFloat? = nil) -> CGPath {
    let radius = max(0, min(radius ?? .greatestFiniteMagnitude, rect.width / 2, rect.height / 2))
    return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Layer artwork in local, y-up coordinates. Each fill, edge, and shadow
/// carries its own opacity so offscreen rendering gets the same blend.
/// Host it in the layer of a view that is not flipped: AppKit flips a
/// flipped view's layer geometry, which would turn the gradients and
/// the gloss upside down. Symmetric artwork, as the segments draw, may
/// go anywhere.
final class SettingsCapsuleLayer: CALayer {
    private let fill = CAGradientLayer()
    private let gloss = CAGradientLayer()
    private let edge = CAGradientLayer()
    private let edgeMask = CAShapeLayer()
    private var edgeWidth: CGFloat = 0
    private var glossInset: CGFloat = 0
    private var glossHeight: CGFloat = 0
    private var shadowFollowsFill = false
    /// The corner radius; nil draws a capsule.
    var shapeRadius: CGFloat?

    override init() {
        super.init()
        for gradient in [fill, gloss, edge] {
            gradient.startPoint = CGPoint(x: 0.5, y: 1)
            gradient.endPoint = CGPoint(x: 0.5, y: 0)
            addSublayer(gradient)
        }
        edgeMask.fillRule = .evenOdd
        edge.mask = edgeMask
        fill.masksToBounds = true
        gloss.masksToBounds = true
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("Not supported") }

    func resize(to rect: CGRect) {
        frame = rect
        fill.frame = bounds
        fill.cornerRadius = min(shapeRadius ?? .greatestFiniteMagnitude, bounds.width / 2, bounds.height / 2)
        edge.frame = bounds
        edgeMask.frame = bounds
        updateEdge()
        updateGloss()
        updateShadowPath()
    }

    func insertUnderBorder(_ layer: CALayer) { insertSublayer(layer, below: edge) }

    func setFill(_ top: NSColor, _ bottom: NSColor? = nil) {
        setFill([top, bottom ?? top])
    }

    func setFill(_ colors: [NSColor]) { fill.colors = colors.map(\.cgColor) }

    func setGloss(_ color: NSColor, inset: CGFloat, height: CGFloat) {
        gloss.colors = [color.cgColor, NSColor(white: 1, alpha: 0).cgColor]
        glossInset = inset
        glossHeight = height
        updateGloss()
    }

    func setBorder(_ color: NSColor, width: CGFloat) {
        edge.colors = [color.cgColor, color.cgColor]
        edge.locations = nil
        edgeWidth = width
        updateEdge()
    }

    func setGradientBorder(_ top: NSColor, _ transparentBase: NSColor) {
        let clear = transparentBase.withAlphaComponent(0).cgColor
        edge.colors = [top.cgColor, clear, clear]
        edge.locations = [0, 0.5, 1]
        edgeWidth = 1
        updateEdge()
    }

    func setShadow(_ color: NSColor, radius: CGFloat, down: CGFloat, opacity: Float = 1,
                   followsFill: Bool = false) {
        shadowFollowsFill = followsFill
        updateShadowPath()
        shadowColor = color.cgColor
        shadowRadius = radius
        shadowOffset = CGSize(width: 0, height: -down)
        shadowOpacity = opacity
    }

    private func updateShadowPath() {
        shadowPath = shadowFollowsFill ? nil : settingsCapsulePath(bounds, radius: shapeRadius)
    }

    private func updateEdge() {
        guard edgeWidth > 0, bounds.width > edgeWidth * 2, bounds.height > edgeWidth * 2 else {
            edgeMask.path = nil
            return
        }
        let ring = CGMutablePath()
        ring.addPath(settingsCapsulePath(bounds, radius: shapeRadius))
        ring.addPath(settingsCapsulePath(bounds.insetBy(dx: edgeWidth, dy: edgeWidth),
                                         radius: shapeRadius.map { max(0, $0 - edgeWidth) }))
        edgeMask.path = ring
    }

    private func updateGloss() {
        gloss.frame = CGRect(x: glossInset, y: bounds.maxY - glossHeight - 0.5,
                             width: max(0, bounds.width - 2 * glossInset), height: glossHeight)
        gloss.cornerRadius = min(gloss.bounds.width, glossHeight) / 2
    }
}
