import AppKit

/// SwiftUI's SettingsPaletteButtonStyle around a Phosphor icon: the icon at
/// `iconSize` in Chrome.body, centred in a circle `diameter` across, with a
/// Chrome.well fill of 0.07 under the pointer and 0.12 while pressed.
/// Disabled: 0.32 opacity. VoiceOver reads a button named `label`.
final class SettingsPaletteButton: NSButton {
    var icon: PhosphorIcon { didSet { glyph.icon = icon } }
    var label: String { didSet { toolTip = label } }
    var actionHandler: () -> Void

    private let diameter: CGFloat
    private let glass: Bool
    private let glyph: HostIconView
    private var hoverArea: NSTrackingArea?
    private var isHovered = false

    init(icon: PhosphorIcon, iconSize: CGFloat, diameter: CGFloat, label: String, glass: Bool = false,
         action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.diameter = diameter
        self.glass = glass
        actionHandler = action
        glyph = HostIconView(icon, size: iconSize, color: HostStyle.Chrome.body)
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(activate)) { [weak self] in self?.refreshColors() }
        toolTip = label
        layer?.borderWidth = glass ? HostStyle.Settings.hairline : 0
        addSubview(glyph)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: diameter, height: diameter) }
    override var isEnabled: Bool {
        didSet {
            if !isEnabled { isHovered = false }
            refreshColors()
        }
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
        glyph.frame = NSRect(x: pixelRounded(bounds.midX - glyph.size / 2), y: pixelRounded(bounds.midY - glyph.size / 2),
                             width: glyph.size, height: glyph.size)
    }

    /// Its layout follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: bounds).fill() }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard NSBezierPath(ovalIn: bounds).contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) == nil ? nil : self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        isHovered = true
        refreshColors()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshColors()
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }
    override func accessibilityLabel() -> String? { label }
    override func accessibilityHelp() -> String? { label }
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isEnabled)
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    private func refreshColors() {
        glyph.color = HostStyle.faded(HostStyle.Chrome.body, isEnabled ? 1 : 0.32)
        let opacity = isEnabled ? (isHighlighted ? 0.12 : isHovered ? 0.07 : 0) : 0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let base = HostStyle.Chrome.glass(1)
                let resting = isEnabled ? base : HostStyle.faded(base, 0.45)
                let fill = glass ? resting.blended(withFraction: opacity, of: HostStyle.Chrome.label) ?? resting
                    : HostStyle.Chrome.well(opacity)
                layer?.backgroundColor = fill.cgColor
                if glass { layer?.borderColor = HostStyle.Settings.cardLine.cgColor }
            }
        }
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}
