import AppKit

final class PluginViewSettingCheckBox: NSButton {
    private let onChange: (Bool) -> Void

    init(title: String, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        setButtonType(.switch)
        controlSize = .small
        self.title = title
        font = .systemFont(ofSize: 10)
        target = self
        action = #selector(toggled)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityChildren([])
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityLabel() -> String? { title }
    override func accessibilityTitle() -> String? { nil }

    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(alignmentRect(forFrame: bounds), to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.checkBox.rawValue
        case .description: return title
        case .title: return nil
        case .value: return state.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func toggled() { onChange(state == .on) }
}
