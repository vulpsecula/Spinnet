import AppKit

/// An inverse chip with one line of text and an optional SF Symbol.
/// VoiceOver reads the chip as one static text.
final class HostToastChip: HostView {
    var text: String { didSet { label.text = text; setAccessibilityValue(text); invalidateSize() } }
    var symbolName: String? { didSet { updateSymbol(); refreshLayerColors() } }

    private let label = HostLabel(style: HostTextStyle(size: 13, weight: .medium))
    private let symbol = NSImageView()
    private var symbolSize = NSSize.zero
    static func symbol(for text: String) -> String? {
        switch text {
        case localized("Copied"), localized("Copied to the clipboard"):
            return "checkmark.circle.fill"
        case localized("No target was shown"), localized("The clipboard could not be updated"):
            return "exclamationmark.triangle"
        default:
            return nil
        }
    }

    private var isWarning: Bool { symbolName == "exclamationmark.triangle" }

    init(text: String, symbolName: String? = "checkmark.circle.fill") {
        self.text = text
        self.symbolName = symbolName
        super.init()
        label.text = text
        label.lineLimit = 1
        label.accessibilityKind = .hidden
        symbol.setAccessibilityElement(false)
        symbol.imageScaling = .scaleNone
        layer?.cornerRadius = HostStyle.Radius.chip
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
                      height: max(34, 16 + max(labelSize.height, symbolSize.height)))
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        updateSymbol()
    }

    override func layout() {
        super.layout()
        let size = label.intrinsicContentSize
        label.frame = NSRect(x: 14 + symbolWidth, y: (bounds.height - size.height) / 2,
                             width: max(0, bounds.width - 28 - symbolWidth), height: size.height)
        symbol.frame = NSRect(x: 14, y: (bounds.height - symbolSize.height) / 2,
                              width: symbolSize.width, height: symbolSize.height)
    }

    override func updateLayerColors() {
        let dark = effectiveAppearance.isDark
        layer?.backgroundColor = HostStyle.rgb(dark ? 0xF5F7FC : 0x1E2232, alpha: dark ? 0.90 : 0.84).cgColor
        let dropShadow = NSShadow()
        dropShadow.shadowColor = HostStyle.rgb(dark ? 0x00000A : 0x142450, alpha: dark ? 0.4 : 0.28)
        dropShadow.shadowOffset = NSSize(width: 0, height: -8)
        dropShadow.shadowBlurRadius = 10
        shadow = dropShadow
        label.textColor = dark ? HostStyle.rgb(0x10131F) : .white
        symbol.contentTintColor = isWarning
            ? HostStyle.rgb(dark ? 0x9A4A00 : 0xFFB454)
            : HostStyle.rgb(dark ? 0x12733A : 0x7EE2A0)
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
        let pointSize = 15 * hostEnvironment.textScale
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        symbol.image = symbolName.flatMap { name in
            switch name {
            case "checkmark.circle.fill": PhosphorIcon.checkCircle.image(size: pointSize)
            case "exclamationmark.triangle": PhosphorIcon.warning.weight(.fill).image(size: pointSize)
            default: NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
            }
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
