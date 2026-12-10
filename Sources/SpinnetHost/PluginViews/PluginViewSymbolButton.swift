import AppKit

/// Borderless SF Symbol button used for setting swaps and detail section copy.
final class PluginViewSymbolButton: NSButton {
    private let onPress: () -> Void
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

    required init?(coder: NSCoder) { fatalError("Not supported") }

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
