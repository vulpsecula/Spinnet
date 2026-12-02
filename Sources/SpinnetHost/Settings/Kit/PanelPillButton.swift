import AppKit
import QuartzCore

/// SwiftUI's PanelPillButtonStyle: a capsule `height` points high (26 by
/// default) with the title in semibold, 12 pt and 12 in from each end, or
/// 11.5 pt and 10 in when the height is under 24. It hugs its title.
/// - Prominent: white on HostStyle.accentGradient, with a 1-point white
///   top highlight (0.22, fading by the middle) and accentShadow at 0.30
///   (radius 1.5, 1 down); SwiftUI's brightness(-0.06) while pressed.
/// - Quiet: Chrome.label on Chrome.well(0.08), 0.14 while pressed.
/// Disabled: 0.45 opacity.
final class PanelPillButton: NSButton, HostEnvironmentReading {
    var prominent: Bool { didSet { refreshColors() } }
    var actionHandler: () -> Void

    private let content: SettingsPillContent

    init(title: String, prominent: Bool, height: CGFloat = 26, action: @escaping () -> Void) {
        self.prominent = prominent
        actionHandler = action
        content = SettingsPillContent(title: title, fontSize: height < 24 ? 11.5 : 12,
                                      padding: height < 24 ? 10 : 12, height: height)
        super.init(frame: .zero)
        installSettingsCell(title: title, action: #selector(activate)) { [weak self] in self?.refreshColors() }
        addSubview(content)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var title: String { didSet { content.label.text = title; hostEnvironmentDidChange() } }
    override var intrinsicContentSize: NSSize { content.intrinsicContentSize }
    override var isEnabled: Bool { didSet { refreshColors() } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); hostEnvironmentDidChange() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hostEnvironmentDidChange() }
    func hostEnvironmentDidChange() {
        content.label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() { super.layout(); content.frame = bounds }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { settingsCapsule(bounds).fill() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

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
        let pressed = isEnabled && isHighlighted
        let opacity = isEnabled ? 1.0 : 0.45
        let faded = { HostStyle.faded($0, opacity) }
        content.label.textColor = faded(prominent ? (pressed ? NSColor(white: 0.94, alpha: 1) : .white) : HostStyle.Chrome.label)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let shape = content.shape
                if prominent {
                    let (top, bottom) = HostStyle.accentGradient
                    shape.setFill(faded(pressed ? Self.dim(top) : top), faded(pressed ? Self.dim(bottom) : bottom))
                    shape.setGradientBorder(faded(NSColor(white: pressed ? 0.94 : 1, alpha: 0.22)), .white)
                    shape.setShadow(faded(pressed ? Self.dim(HostStyle.accentShadow) : HostStyle.accentShadow),
                                    radius: 1.5, down: 1, opacity: 0.30)
                } else {
                    shape.setFill(faded(HostStyle.Chrome.well(pressed ? 0.14 : 0.08)))
                    shape.setBorder(.clear, width: 0)
                    shape.setShadow(.clear, radius: 0, down: 0)
                }
            }
        }
    }

    private static func dim(_ color: NSColor) -> NSColor {
        guard let rgb = color.usingColorSpace(.sRGB) else { return color }
        // SwiftUI brightness adds to each colour channel independently.
        return NSColor(srgbRed: max(0, rgb.redComponent - 0.06), green: max(0, rgb.greenComponent - 0.06),
                       blue: max(0, rgb.blueComponent - 0.06), alpha: rgb.alphaComponent)
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}
