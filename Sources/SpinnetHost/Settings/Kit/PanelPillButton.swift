import AppKit

/// A Settings button in system Liquid Glass (Liquid Glass Design Spec,
/// "Native Settings Glass Button"): AppKit's own glass bezel on macOS 26
/// and later, so press, hover, Reduce Transparency and Increase Contrast
/// are the system's; the push bezel before. Prominent buttons take the
/// primary tint (the accent). Heights come only from the spec's control
/// sizes: 28 (size.control.sm), 20 for compact buttons asked for under 24,
/// and 36 (size.control.md) once Text Size reaches 125% so the larger title
/// keeps its margins. It hugs its title.
final class PanelPillButton: NSButton, HostEnvironmentReading {
    var prominent: Bool { didSet { if prominent != oldValue { applyStyle() } } }
    /// Return presses it.
    var isDefault = false { didSet { if isDefault != oldValue { applyStyle() } } }
    var actionHandler: () -> Void

    private let requestedHeight: CGFloat

    init(title: String, prominent: Bool, height: CGFloat = HostStyle.Settings.Control.sm, action: @escaping () -> Void) {
        self.prominent = prominent
        actionHandler = action
        requestedHeight = height
        super.init(frame: .zero)
        self.title = title
        focusRingType = .none
        setButtonType(.momentaryPushIn)
        target = self
        self.action = #selector(activate)
        lineBreakMode = .byTruncatingTail
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        applyStyle()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var title: String { didSet { if title != oldValue { invalidateIntrinsicContentSize() } } }

    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); hostEnvironmentDidChange() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hostEnvironmentDidChange() }
    func hostEnvironmentDidChange() { applyStyle() }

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

    private var compact: Bool { requestedHeight < 24 }

    /// The spec's control height, whatever the Text Size does to the title.
    private var specHeight: CGFloat {
        compact ? HostStyle.Settings.Control.xs
            : hostEnvironment.textScale >= 1.25 ? HostStyle.Settings.Control.md : HostStyle.Settings.Control.sm
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width, height: specHeight)
    }

    private func applyStyle() {
        let scale = hostEnvironment.textScale
        if #available(macOS 26.0, *) {
            bezelStyle = .glass
            borderShape = .roundedRectangle
            tintProminence = prominent ? .primary : .automatic
            controlSize = compact ? .small : scale >= 1.25 ? .extraLarge : .large
        } else {
            bezelStyle = .push
            bezelColor = prominent ? .controlAccentColor : nil
            controlSize = compact ? .small : .large
        }
        keyEquivalent = isDefault ? "\r" : ""
        let base: CGFloat = compact ? 11 : 13
        let size = base * scale
        if font?.pointSize != size { font = .systemFont(ofSize: size, weight: .medium) }
        invalidateIntrinsicContentSize()
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}
