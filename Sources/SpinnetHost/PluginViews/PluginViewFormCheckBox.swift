import AppKit

final class PluginViewFormCheckBox: NSButton {
    private let onChange: (Bool) -> Void

    init(title: String, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        cell = PluginViewFormCheckBoxCell(textCell: title)
        setButtonType(.switch)
        controlSize = .regular
        self.title = title
        font = .systemFont(ofSize: 13)
        target = self
        action = #selector(toggled)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityChildren([])
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize {
        var size = intrinsicContentSize
        if let font {
            // Keep the font span fractional until the form places the checkbox and
            // the views below it on the backing pixel grid.
            size.height = max(size.height, font.ascender - font.descender + 1)
        }
        return NSSize(width: min(width, size.width), height: size.height)
    }

    override func accessibilityLabel() -> String? { title }
    override func accessibilityTitle() -> String? { nil }

    override func accessibilityFrame() -> NSRect {
        let size = size(forWidth: bounds.width)
        let rect = NSRect(x: 0, y: 0, width: max(0, size.width - 1), height: size.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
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

private final class PluginViewFormCheckBoxCell: NSButtonCell {
    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        super.drawTitle(title, withFrame: frame.offsetBy(dx: -1, dy: 0), in: controlView)
    }
}
