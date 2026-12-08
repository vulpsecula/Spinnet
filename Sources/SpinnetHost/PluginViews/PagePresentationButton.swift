import AppKit

/// A native bordered button with the fitting size of SwiftUI's default
/// button at the given control size. Presentation controls stay out of Tab.
final class PagePresentationButton: NSButton {
    var onPress: () -> Void = {}
    private var label: String?
    private var help: String?

    init(size: NSControl.ControlSize = .regular) {
        super.init(frame: .zero)
        bezelStyle = .rounded
        controlSize = size
        font = .systemFont(ofSize: NSFont.systemFontSize(for: size))
        refusesFirstResponder = true
        target = self
        action = #selector(pressed)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityLabel() -> String? { label ?? title }
    override func setAccessibilityLabel(_ label: String?) { self.label = label }
    override func accessibilityHelp() -> String? { help }
    override func setAccessibilityHelp(_ help: String?) { self.help = help }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .children: return []
        case .title, .value: return nil
        case .description: return accessibilityLabel()
        case .help: return accessibilityHelp()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? .zero
    }

    @objc private func pressed() { onPress() }
}
