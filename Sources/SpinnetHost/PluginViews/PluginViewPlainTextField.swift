import AppKit

final class PluginViewPlainTextField: NSTextField {
    var onFocusChange: ((Bool) -> Void)?
    var spokenTitle: String = "" { didSet { setAccessibilityLabel(spokenTitle) } }
    var spokenHelp: String? { didSet { setAccessibilityHelp(spokenHelp) } }

    init(text: String) {
        super.init(frame: .zero)
        isEditable = true
        isSelectable = true
        isBezeled = false
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        cell?.isScrollable = true
        cell?.wraps = false
        lineBreakMode = .byClipping
        font = .systemFont(ofSize: 13)
        stringValue = text
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if let editor = currentEditor(), editor.selectedRange.length == stringValue.utf16.count {
            // SwiftUI enters the field with an insertion caret. AppKit
            // selects the entire value on keyboard focus by default.
            editor.selectedRange = NSRange(location: stringValue.utf16.count, length: 0)
        }
        onFocusChange?(true)
        return true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onFocusChange?(false)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityLabel() -> String? { spokenTitle }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityHelp() -> String? { spokenHelp }

    override func accessibilityFrame() -> NSRect {
        guard let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(bounds.insetBy(dx: 2, dy: 0), to: nil))
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.textField.rawValue
        case .description: return spokenTitle
        case .title: return nil
        case .help: return spokenHelp
        case .value: return stringValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
