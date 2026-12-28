import AppKit

final class ShortcutNameFieldView: PluginSheetRow, NSMenuDelegate {
    private let field: ConfigurationTextFieldView
    private let chooser: ShortcutChooserButton
    private let onChange: (String) -> Void
    private var shortcutNames: [String]?
    private var hasStartedLoading = false

    init(value: String, accessibilityLabelOverride: String? = nil, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        if let accessibilityLabelOverride {
            field = OverriddenTextField(
                text: value,
                placeholder: localized("Shortcut name"),
                accessibilityName: accessibilityLabelOverride,
                onChange: onChange
            )
        } else {
            field = ConfigurationTextFieldView(text: value, placeholder: localized("Shortcut name"), onChange: onChange)
        }
        chooser = ShortcutChooserButton(
            title: localized("Choose"),
            spokenTitle: accessibilityLabelOverride ?? localized("Choose Shortcut")
        )
        super.init([(field, .remaining), (chooser, .ideal)])
        chooser.menu?.delegate = self
        chooser.menu?.autoenablesItems = false
        updateMenu()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateValue(_ value: String) {
        field.updateText(value)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !hasStartedLoading else { return }
        hasStartedLoading = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let names = ShortcutNameField.loadShortcutNames()
            DispatchQueue.main.async {
                self?.shortcutNames = names
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) { updateMenu() }

    private func updateMenu() {
        guard let menu = chooser.menu else { return }
        for item in menu.items.dropFirst() { menu.removeItem(item) }
        if let shortcutNames, !shortcutNames.isEmpty {
            for name in shortcutNames {
                menu.addItem(HostMenuItem(name) { [weak self] in
                    guard let self else { return }
                    self.field.updateText(name)
                    self.onChange(name)
                })
            }
        } else {
            let title = shortcutNames == nil ? localized("Loading Shortcuts…") : localized("No Shortcuts found")
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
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

    private final class ShortcutChooserButton: NSPopUpButton {
        private let spokenTitle: String

        init(title: String, spokenTitle: String) {
            self.spokenTitle = spokenTitle
            super.init(frame: .zero, pullsDown: true)
            let popUpCell = ShortcutChooserCell(textCell: "", pullsDown: true)
            popUpCell.spokenTitle = spokenTitle
            cell = popUpCell
            addItem(withTitle: title)
            isBordered = false
            answerPointer(.row())
            setAccessibilityLabel(spokenTitle)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() {
            NSBezierPath(roundedRect: bounds, xRadius: HostStyle.Settings.Radius.sm, yRadius: HostStyle.Settings.Radius.sm).fill()
        }

        override func accessibilityLabel() -> String? { spokenTitle }
        override func accessibilityTitle() -> String? { nil }
        override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .description: return spokenTitle
            case .title: return nil
            default: return super.accessibilityAttributeValue(attribute)
            }
        }
    }

    private final class ShortcutChooserCell: NSPopUpButtonCell {
        var spokenTitle = ""

        override func accessibilityLabel() -> String? { spokenTitle }
        override func accessibilityTitle() -> String? { nil }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .description: return spokenTitle
            case .title: return nil
            default: return super.accessibilityAttributeValue(attribute)
            }
        }
    }
}
