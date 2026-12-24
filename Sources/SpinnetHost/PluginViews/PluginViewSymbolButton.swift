import AppKit

/// A small icon button in a Plugin View: a borderless SF Symbol, or a
/// Phosphor glyph in a circle, on glass beside other glass controls (the
/// Fields board's setting swap) and on a quiet fill inside a card (the
/// Detail board's section Copy).
final class PluginViewSymbolButton: NSButton {
    private let onPress: () -> Void
    /// The round form's glyph, centred; nil for an SF Symbol.
    private(set) var glyph: HostIconView?
    private var glass: HostControlGlass?
    private let layoutSize: NSSize
    private let accessibilitySize: NSSize
    private var spokenLabel: String
    private var spokenHelp: String?

    init(symbolName: String, pointSize: CGFloat, controlSize: NSControl.ControlSize,
         layoutSize: NSSize, accessibilitySize: NSSize,
         tint: NSColor?, help: String?, accessibilityLabel: String, onPress: @escaping () -> Void) {
        self.onPress = onPress
        self.layoutSize = layoutSize
        self.accessibilitySize = accessibilitySize
        spokenLabel = accessibilityLabel
        spokenHelp = help
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .rounded
        self.controlSize = controlSize
        title = ""
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular))
        contentTintColor = tint
        toolTip = help
        target = self
        action = #selector(pressed)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        setAccessibilityLabel(accessibilityLabel)
        setAccessibilityHelp(help)
    }

    /// A Phosphor glyph centred in a `side`-point circle.
    convenience init(icon: PhosphorIcon, side: CGFloat, glyphSize: CGFloat, onGlass: Bool = false, help: String?,
                     accessibilityLabel: String, onPress: @escaping () -> Void) {
        let size = NSSize(width: side, height: side)
        self.init(symbolName: "", pointSize: glyphSize, controlSize: .regular, layoutSize: size,
                  accessibilitySize: size, tint: nil, help: help, accessibilityLabel: accessibilityLabel,
                  onPress: onPress)
        image = nil
        if onGlass {
            let glass = HostControlGlass(cornerRadius: side / 2)
            addSubview(glass)
            self.glass = glass
        }
        let glyph = HostIconView(icon, size: glyphSize, color: HostStyle.Chrome.label)
        addSubview(glyph)
        self.glyph = glyph
        wantsLayer = true
        layer?.cornerRadius = side / 2
        focusRingType = .default
        updateRoundFill()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        guard let glyph else { return }
        glass?.frame = bounds
        let size = glyph.intrinsicContentSize
        glyph.frame = NSRect(x: pixelRounded(bounds.midX - size.width / 2), y: pixelRounded(bounds.midY - size.height / 2),
                             width: size.width, height: size.height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateRoundFill()
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: bounds).fill() }

    private func updateRoundFill() {
        guard glyph != nil, glass == nil else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = PluginUIStyle.quietFill(dark: effectiveAppearance.isDark).cgColor
        }
    }

    func update(help: String?, accessibilityLabel: String) {
        spokenLabel = accessibilityLabel
        spokenHelp = help
        toolTip = help
        setAccessibilityLabel(accessibilityLabel)
        setAccessibilityHelp(help)
    }

    override var intrinsicContentSize: NSSize { layoutSize }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityLabel() -> String? { spokenLabel }
    override func accessibilityHelp() -> String? { spokenHelp }
    override func accessibilityFrame() -> NSRect {
        let x = pixelRounded((bounds.width - accessibilitySize.width) / 2)
        let y = pixelRounded((bounds.height - accessibilitySize.height) / 2)
        let rect = NSRect(x: x, y: y, width: accessibilitySize.width, height: accessibilitySize.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .description: return spokenLabel
        case .help: return spokenHelp
        case .title, .value: return nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func pressed() { onPress() }
}
