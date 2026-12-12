import AppKit

/// The accent action of a small Settings surface, such as Turn On in the
/// sidebar foot: AppKit's glass bezel with the primary tint on macOS 26 and
/// later (the accent push bezel before), size.control.sm (28) high, 13 pt
/// semibold. Press, hover and the accessibility display options are the
/// system's.
final class GlassAccentPillButton: NSButton, HostEnvironmentReading {
    var actionHandler: () -> Void
    var spokenLabel: String? { didSet { setAccessibilityLabel(spokenLabel) } }

    init(title: String, action: @escaping () -> Void) {
        actionHandler = action
        super.init(frame: .zero)
        self.title = title
        setButtonType(.momentaryPushIn)
        target = self
        self.action = #selector(activate)
        lineBreakMode = .byTruncatingTail
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        if #available(macOS 26.0, *) {
            bezelStyle = .glass
            borderShape = .roundedRectangle
            tintProminence = .primary
        } else {
            bezelStyle = .push
            bezelColor = .controlAccentColor
        }
        controlSize = .large
        hostEnvironmentDidChange()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); hostEnvironmentDidChange() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hostEnvironmentDidChange() }
    func hostEnvironmentDidChange() {
        let size = 13 * hostEnvironment.textScale
        if font?.pointSize != size { font = .systemFont(ofSize: size, weight: .semibold) }
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width, height: HostStyle.Settings.Control.sm)
    }

    override func accessibilityTitle() -> String? { spokenLabel == nil ? super.accessibilityTitle() : nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    /// VoiceOver reads one button: its label (or title), with no value and
    /// no children from the bezel's internals. The description is left to
    /// NSButton: answering it with accessibilityLabel() recurses, because
    /// NSButton's label falls back to this legacy attribute.
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return nil
        case .enabled: return NSNumber(value: isEnabled)
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { nil }

    @objc private func activate() { if isEnabled { actionHandler() } }
}
