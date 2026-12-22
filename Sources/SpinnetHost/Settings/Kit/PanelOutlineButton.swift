import AppKit

/// SwiftUI's PanelOutlineButtonStyle (Configure): 12 pt semibold
/// Chrome.label, 11 in from each end, 28 high, on Chrome.glass(1) with a
/// shadow (Chrome.shadow at 0.08, radius 2, 1 down) and a 0.5-point
/// hairline of Chrome.line(0.08), 0.16 while pressed. Disabled: 0.45.
final class PanelOutlineButton: NSButton, HostEnvironmentReading {
    var actionHandler: () -> Void
    private let content: SettingsPillContent

    init(title: String, action: @escaping () -> Void) {
        actionHandler = action
        content = SettingsPillContent(title: title, fontSize: 12, padding: HostStyle.Settings.Space.s3, height: HostStyle.Settings.Control.sm)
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
        let opacity = isEnabled ? 1.0 : 0.45
        let faded = { HostStyle.faded($0, opacity) }
        content.label.textColor = faded(HostStyle.Chrome.label)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                content.shape.setFill(faded(HostStyle.Chrome.glass(1)))
                content.shape.setBorder(faded(HostStyle.Chrome.line(isEnabled && isHighlighted ? 0.16 : 0.08)), width: 0.5)
                content.shape.setShadow(faded(HostStyle.Chrome.shadow), radius: 2, down: 1, opacity: 0.08)
            }
        }
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}
