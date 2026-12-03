import AppKit

/// An inverse chip with one line of text and an optional SF Symbol.
/// VoiceOver reads the chip as one static text.
final class HostToastChip: HostView {
    var text: String { didSet { label.text = text; setAccessibilityValue(text); invalidateSize() } }
    var symbolName: String? { didSet { updateSymbol() } }

    private let label = HostLabel(style: HostTextStyle(size: 13, weight: .medium))
    private let symbol = NSImageView()
    private var symbolSize = NSSize.zero
    private let fill = CAShapeLayer()

    init(text: String, symbolName: String? = "checkmark.circle.fill") {
        self.text = text
        self.symbolName = symbolName
        super.init()
        label.text = text
        label.lineLimit = 1
        label.accessibilityKind = .hidden
        symbol.setAccessibilityElement(false)
        symbol.imageScaling = .scaleNone
        layer?.addSublayer(fill)
        addSubview(label)
        addSubview(symbol)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityChildren([])
        setAccessibilityValue(text)
        updateSymbol()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let labelSize = label.intrinsicContentSize
        return NSSize(width: 28 + labelSize.width + symbolWidth,
                      height: 16 + max(labelSize.height, symbolSize.height))
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        updateSymbol()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = bounds
        fill.path = outline
        CATransaction.commit()
        let size = label.intrinsicContentSize
        label.frame = NSRect(x: 14 + symbolWidth, y: (bounds.height - size.height) / 2,
                             width: max(0, bounds.width - 28 - symbolWidth), height: size.height)
        symbol.frame = NSRect(x: 14, y: (bounds.height - symbolSize.height) / 2,
                              width: symbolSize.width, height: symbolSize.height)
    }

    override func updateLayerColors() {
        let dark = effectiveAppearance.isDark
        let fillColor = dark ? NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.9)
                        : NSColor(srgbRed: 0.12, green: 0.13, blue: 0.2, alpha: 0.84)
        fill.fillColor = fillColor.cgColor
        let dropShadow = NSShadow()
        dropShadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.4 : 0.2)
        dropShadow.shadowOffset = NSSize(width: 0, height: -8)
        dropShadow.shadowBlurRadius = 10
        shadow = dropShadow
        label.textColor = dark ? NSColor(srgbRed: 0.06, green: 0.07, blue: 0.12, alpha: 1) : .white
        symbol.contentTintColor = dark ? NSColor(srgbRed: 0.07, green: 0.45, blue: 0.23, alpha: 1)
                                      : NSColor(srgbRed: 0.49, green: 0.89, blue: 0.63, alpha: 1)
    }

    private var outline: CGPath {
        let radius = min(HostStyle.Radius.chip, min(bounds.width, bounds.height) / 2.177)
        guard radius > 0 else { return CGPath(rect: bounds, transform: nil) }
        let horizontal = min(1.5287, bounds.width / (2 * radius))
        let vertical = min(1.5287, bounds.height / (2 * radius))
        let path = CGMutablePath()
        // Three curves let the corners flatten into the straight edges
        // with continuous curvature, as SwiftUI's rounded rectangle does.
        for corner in 0..<4 {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                switch corner {
                case 0: CGPoint(x: bounds.maxX - x * radius, y: bounds.minY + y * radius)
                case 1: CGPoint(x: bounds.maxX - y * radius, y: bounds.maxY - x * radius)
                case 2: CGPoint(x: bounds.minX + x * radius, y: bounds.maxY - y * radius)
                default: CGPoint(x: bounds.minX + y * radius, y: bounds.minY + x * radius)
                }
            }
            let entersHorizontally = corner.isMultiple(of: 2)
            let start = point(entersHorizontally ? horizontal : vertical, 0)
            if corner == 0 { path.move(to: start) } else { path.addLine(to: start) }
            path.addCurve(to: point(0.6699, 0.0655),
                          control1: point(1.0885, 0), control2: point(0.8684, 0))
            path.addCurve(to: point(0.0655, 0.6699),
                          control1: point(0.3728, 0.1691), control2: point(0.1691, 0.3728))
            path.addCurve(to: point(0, entersHorizontally ? vertical : horizontal),
                          control1: point(0, 0.8684), control2: point(0, 1.0885))
        }
        path.closeSubpath()
        return path
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    /// The symbol's size follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateSymbol()
    }

    private var symbolWidth: CGFloat { symbol.image == nil ? 0 : symbolSize.width + HostStyle.Space.s }

    private func updateSymbol() {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14 * hostEnvironment.textScale, weight: .semibold)
        symbol.image = symbolName.flatMap {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        }
        let size = symbol.image?.size ?? .zero
        symbolSize = NSSize(width: pixelRounded(size.width, .up), height: pixelRounded(size.height, .up))
        invalidateSize()
    }

    private func invalidateSize() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}
