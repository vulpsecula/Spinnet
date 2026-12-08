import AppKit
import QuartzCore

/// SwiftUI's GlassAccentPillStyle: 12 pt semibold in the accent, 12 in from
/// each end, 24 high, on the accent faintly (0.12 over 0.24, 0.20 over
/// 0.32 while pressed), with a gloss along the top, a 0.5-point accent
/// hairline at 0.35 and an accent shadow at 0.2 (radius 5, 2 down).
/// Pressed: 0.96 scale (none under Reduce Motion), with HostMotion.raise.
final class GlassAccentPillButton: NSButton, HostEnvironmentReading {
    var actionHandler: () -> Void
    var spokenLabel: String? { didSet { setAccessibilityLabel(spokenLabel) } }
    private let content: SettingsPillContent

    init(title: String, action: @escaping () -> Void) {
        actionHandler = action
        content = SettingsPillContent(title: title, fontSize: 12, padding: 12, height: 24)
        super.init(frame: .zero)
        installSettingsCell(title: title, action: #selector(activate)) { [weak self] in self?.updatePress(animated: true) }
        content.label.textColor = HostStyle.accent
        addSubview(content)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var title: String { didSet { content.label.text = title; hostEnvironmentDidChange() } }
    override var intrinsicContentSize: NSSize { content.intrinsicContentSize }
    override var isEnabled: Bool { didSet { updatePress(animated: false) } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); hostEnvironmentDidChange() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hostEnvironmentDidChange() }
    func hostEnvironmentDidChange() {
        content.label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        content.frame = bounds
        withoutLayerActions { content.layer?.transform = pressTransform }
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { settingsCapsule(bounds).fill() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .title where spokenLabel != nil: return nil
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isEnabled)
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityTitle() -> String? { spokenLabel == nil ? super.accessibilityTitle() : nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    private var pressed: Bool { isEnabled && isHighlighted }

    private var pressTransform: CATransform3D {
        .scale(pressed && !HostStyle.reduceMotion ? 0.96 : 1, about: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    private func refreshColors() {
        let dark = effectiveAppearance.isDark
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let accent = HostStyle.accent
                content.shape.setFill(HostStyle.faded(accent, pressed ? 0.20 : 0.12),
                                      HostStyle.faded(accent, pressed ? 0.32 : 0.24))
                content.shape.setGloss(NSColor(white: 1, alpha: (dark ? 0.12 : 0.90) * 0.55), inset: 6, height: 8)
                content.shape.setBorder(HostStyle.faded(accent, 0.35), width: 0.5)
                content.shape.setShadow(accent, radius: 5, down: 2, opacity: 0.2, followsFill: true)
            }
        }
    }

    private func updatePress(animated: Bool) {
        guard let layer = content.layer else { return }
        let previous = layer.presentation()?.transform ?? layer.transform
        refreshColors()
        withoutLayerActions {
            layer.transform = pressTransform
            if animated, window != nil, !HostStyle.reduceMotion,
               let animation = HostMotion.raise.animation(keyPath: "transform") as? CABasicAnimation {
                animation.fromValue = NSValue(caTransform3D: previous)
                layer.add(animation, forKey: "transform")
            } else {
                layer.removeAnimation(forKey: "transform")
            }
        }
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}
