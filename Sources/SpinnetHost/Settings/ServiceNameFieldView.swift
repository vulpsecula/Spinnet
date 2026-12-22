import AppKit

final class ServiceNameFieldView: PluginSheetStack {
    private let field: ConfigurationTextFieldView

    init(value: String, accessibilityLabelOverride: String? = nil, onChange: @escaping (String) -> Void) {
        let field: ConfigurationTextFieldView
        if let accessibilityLabelOverride {
            field = OverriddenTextField(
                text: value,
                placeholder: localized("Service name from the active app's Services menu"),
                accessibilityName: accessibilityLabelOverride,
                onChange: onChange
            )
        } else {
            field = ConfigurationTextFieldView(
                text: value,
                placeholder: localized("Service name from the active app's Services menu"),
                onChange: onChange
            )
        }
        self.field = field
        let hint = PluginSheetParagraph(
            localized("Use the exact title shown in the target app's Services menu. Select text in that app first; submenu entries use slash separators."),
            typography: .caption)
        super.init([field, hint], spacing: HostStyle.Settings.subtitleGap, fillsWidth: true)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateValue(_ value: String) {
        field.updateText(value)
    }

    private final class OverriddenTextField: ConfigurationTextFieldView {
        private let spokenLabel: String

        init(text: String, placeholder: String, accessibilityName: String, onChange: @escaping (String) -> Void) {
            spokenLabel = accessibilityName
            super.init(text: text, placeholder: placeholder, onChange: onChange)
            setAccessibilityLabel(accessibilityName)
            cell?.setAccessibilityLabel(accessibilityName)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func accessibilityLabel() -> String? { spokenLabel }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            if attribute == .description { return spokenLabel }
            return super.accessibilityAttributeValue(attribute)
        }
    }
}
