import AppKit
import SpinnetCore

/// The fields of the chosen Actions. An Action without any has no place here,
/// and while none has any the sheet leaves this section out.
final class SlotActionParametersView: PluginSheetStack {
    private let draft: MenuItemConfigurationDraft
    private let plugin: PluginManifest
    private var pluginSettings: [String: JSONValue]
    private let storedSecret: (String) -> String
    private let onSecretChange: (String, String) -> Void
    private let group = SlotConfigurationSectionView(title: localized("Action Parameters"))
    private var sections: [CommandID: CommandSection] = [:]

    init(draft: MenuItemConfigurationDraft, plugin: PluginManifest, pluginSettings: [String: JSONValue],
         storedSecret: @escaping (String) -> String, onSecretChange: @escaping (String, String) -> Void) {
        self.draft = draft
        self.plugin = plugin
        self.pluginSettings = pluginSettings
        self.storedSecret = storedSecret
        self.onSecretChange = onSecretChange
        super.init([group], spacing: 0, fillsWidth: true)
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(pluginSettings: [String: JSONValue]? = nil) {
        let settingsChanged = pluginSettings.map { $0 != self.pluginSettings } ?? false
        if let pluginSettings { self.pluginSettings = pluginSettings }
        if settingsChanged { sections.removeAll() }

        var items: [NSView] = []
        for command in configurableCommands {
            let section = sections[command.id] ?? CommandSection(
                command: command, draft: draft, plugin: plugin, pluginSettings: self.pluginSettings,
                storedSecret: storedSecret, onSecretChange: onSecretChange
            )
            sections[command.id] = section
            section.update()
            items.append(section)
        }
        group.setRows(items)
        invalidateSheetLayout()
    }

    var isEmpty: Bool { configurableCommands.isEmpty }

    /// The chosen Actions with a field of their own, or a Plugin Setting they
    /// may set differently.
    private var configurableCommands: [CommandDeclaration] {
        draft.configurableCommands.filter { command in
            !plugin.hasSettings || !command.configurationFields.isEmpty || !overridableFields.isEmpty
        }
    }

    private var overridableFields: [CommandConfigurationField] {
        plugin.overridableSettingsFields.filter { $0.isUsed(by: pluginSettings) }
    }

    private static func displayText(_ value: JSONValue?) -> String {
        switch value {
        case .string(let text)?: return text.isEmpty ? localized("not set") : text
        case .bool(let on)?: return on ? localized("On") : localized("Off")
        default: return localized("not set")
        }
    }

    private static func parameterPlaceholder(for command: CommandDeclaration) -> String {
        command.configurationField?.placeholder
            ?? command.hostCommand?.configurationField?.placeholder
            ?? command.hostCommand?.inputPlaceholder
            ?? localized("Configuration value (JSON or text)")
    }

    private final class CommandSection: PluginSheetStack {
        private let updaters: [() -> Void]

        init(command: CommandDeclaration, draft: MenuItemConfigurationDraft, plugin: PluginManifest,
             pluginSettings: [String: JSONValue], storedSecret: @escaping (String) -> String,
             onSecretChange: @escaping (String, String) -> Void) {
            var content: [NSView] = [pluginSheetLabel(command.title, .subheadlineEmphasis)]
            content.first?.toolTip = command.explanation
            var updates: [() -> Void] = []

            if plugin.hasSettings {
                var rows: [NSView] = []
                if !command.configurationFields.isEmpty {
                    let (fieldSet, updateFields) = Self.makeFieldSet(
                        for: command, draft: draft, storedSecret: storedSecret, onSecretChange: onSecretChange
                    )
                    rows.append(fieldSet)
                    updates.append(updateFields)
                }
                let overridable = plugin.overridableSettingsFields.filter { $0.isUsed(by: pluginSettings) }
                for field in overridable {
                    let (row, updateRow) = Self.makeSettingOverrideRow(
                        field, for: command, draft: draft, pluginSettings: pluginSettings
                    )
                    rows.append(row)
                    updates.append(updateRow)
                }
                content.append(PluginSheetStack(rows, spacing: 8, fillsWidth: true))
            } else if command.configurationFields.isEmpty {
                let (field, updateField) = Self.makeSingleField(for: command, draft: draft)
                content.append(field)
                updates.append(updateField)
            } else {
                let (fieldSet, updateFields) = Self.makeFieldSet(
                    for: command, draft: draft, storedSecret: storedSecret, onSecretChange: onSecretChange
                )
                content.append(fieldSet)
                updates.append(updateFields)
            }

            updaters = updates
            super.init(content, spacing: HostStyle.Settings.Space.s2, fillsWidth: true)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func update() {
            for updater in updaters { updater() }
        }

        private static func makeSettingOverrideRow(
            _ field: CommandConfigurationField,
            for command: CommandDeclaration,
            draft: MenuItemConfigurationDraft,
            pluginSettings: [String: JSONValue]
        ) -> (NSView, () -> Void) {
            let key = field.key ?? ""
            let shared = SlotActionParametersView.displayText(pluginSettings[key])
            let titleLabel = HostLabel(field.displayTitle)
            let editor: NSView
            let update: () -> Void

            switch field.kind {
            case .choice:
                let popUp = PluginSheetPopUp(titles: [], label: titleLabel)
                popUp.addItem(withTitle: localized("Plugin Setting (\(shared))"))
                popUp.menu?.addItem(.separator())
                for choice in field.choices {
                    popUp.addItem(withTitle: field.displayTitle(forChoice: choice))
                }
                popUp.onChange = { index in
                    if index == 0 {
                        draft.setFieldValue(nil, key, for: command.id)
                    } else if index >= 2, field.choices.indices.contains(index - 2) {
                        draft.setFieldValue(.string(field.choices[index - 2]), key, for: command.id)
                    }
                }
                editor = PluginSheetStack([popUp], spacing: 0)
                update = {
                    if case .string(let value)? = draft.fieldValue(key, for: command.id),
                       let choiceIndex = field.choices.firstIndex(of: value) {
                        popUp.selectItem(at: choiceIndex + 2)
                    } else {
                        popUp.selectItem(at: 0)
                    }
                }
            case .toggle:
                let popUp = PluginSheetPopUp(
                    titles: [localized("Plugin Setting (\(shared))"), localized("On"), localized("Off")],
                    label: titleLabel
                )
                popUp.onChange = { index in
                    switch index {
                    case 0: draft.setFieldValue(nil, key, for: command.id)
                    case 1: draft.setFieldValue(.bool(true), key, for: command.id)
                    case 2: draft.setFieldValue(.bool(false), key, for: command.id)
                    default: break
                    }
                }
                editor = PluginSheetStack([popUp], spacing: 0)
                update = {
                    if case .bool(let value)? = draft.fieldValue(key, for: command.id) {
                        popUp.selectItem(at: value ? 1 : 2)
                    } else {
                        popUp.selectItem(at: 0)
                    }
                }
            default:
                let check = PluginSheetCheckBox(localized("Use Plugin Setting (\(shared))"))
                check.baselineFollowsTitle = true
                let textField = ConfigurationTextFieldView(
                    text: Self.stringFieldValue(draft, key: key, commandID: command.id),
                    placeholder: field.placeholder ?? ""
                ) { draft.setFieldValue(.string($0), key, for: command.id) }
                let stack = PluginSheetStack([check, textField], spacing: 4, fillsWidth: true)
                check.onChange = { usePlugin in
                    draft.setFieldValue(usePlugin ? nil : pluginSettings[key] ?? .string(""), key, for: command.id)
                }
                editor = stack
                update = {
                    let own = draft.fieldValue(key, for: command.id)
                    check.state = own == nil ? .on : .off
                    textField.isHidden = own == nil
                    if own != nil, textField.currentEditor() == nil {
                        textField.updateText(Self.stringFieldValue(draft, key: key, commandID: command.id))
                    }
                    stack.invalidateSheetLayout()
                }
            }

            let row = PluginSheetRow([(titleLabel, .fixed(118)), (editor, .remaining)], spacing: 12, baselineAligned: true)
            row.setAccessibilityElement(true)
            row.setAccessibilityRole(.group)
            row.setAccessibilityLabel("\(command.title) \(field.displayTitle)")
            return (row, update)
        }

        private static func makeFieldSet(
            for command: CommandDeclaration,
            draft: MenuItemConfigurationDraft,
            storedSecret: @escaping (String) -> String,
            onSecretChange: @escaping (String, String) -> Void
        ) -> (NSView, () -> Void) {
            var rows: [FieldRow] = []
            var updates: [() -> Void] = []

            for field in command.configurationFields {
                let key = field.key ?? ""
                let titleLabel = HostLabel(field.displayTitle)
                let readString = { Self.stringFieldValue(draft, key: key, commandID: command.id) }
                let writeString: (String) -> Void = { draft.setFieldValue(.string($0), key, for: command.id) }
                let editor: NSView
                let update: () -> Void

                switch field.kind {
                case .application:
                    let app = AppParameterView(value: readString(), label: "\(command.title) \(field.displayTitle)",
                                               onChange: writeString)
                    editor = app
                    update = { app.updateValue(readString()) }
                case .folder, .file:
                    let path = ResourcePathFieldView(kind: field.kind, value: readString(), onChange: writeString)
                    editor = path
                    update = {
                        if !Self.isEditingText(in: path) { path.updateValue(readString()) }
                    }
                case .choice:
                    let popUp = PluginSheetPopUp(
                        titles: field.choices.map { field.displayTitle(forChoice: $0) },
                        label: titleLabel
                    )
                    popUp.onChange = { index in
                        guard field.choices.indices.contains(index) else { return }
                        writeString(field.choices[index])
                    }
                    editor = PluginSheetStack([popUp], spacing: 0)
                    update = {
                        popUp.selectItem(at: field.choices.firstIndex(of: readString()) ?? -1)
                    }
                case .toggle:
                    let toggle = LabeledSwitchView(title: localized("Enabled")) {
                        draft.setFieldValue(.bool($0), key, for: command.id)
                    }
                    editor = toggle
                    update = {
                        toggle.isOn = draft.fieldValue(key, for: command.id) == .bool(true)
                    }
                case .multilineText:
                    let textEditor = ConfigurationTextEditorView(
                        text: readString(),
                        placeholder: field.placeholder ?? "",
                        onChange: writeString
                    )
                    textEditor.formLayout = true
                    let focus = TextEditorFocus(editor: textEditor)
                    editor = textEditor
                    update = { focus.updateText(readString()) }
                case .credential:
                    let credential = CredentialFieldView(
                        secret: storedSecret(readString()),
                        placeholder: field.placeholder
                    ) { onSecretChange(readString(), $0) }
                    editor = credential
                    update = {
                        if !Self.isEditingText(in: credential) { credential.updateSecret(storedSecret(readString())) }
                    }
                default:
                    let textField = ConfigurationTextFieldView(
                        text: readString(),
                        placeholder: field.placeholder ?? "",
                        onChange: writeString
                    )
                    editor = textField
                    update = {
                        if textField.currentEditor() == nil { textField.updateText(readString()) }
                    }
                }

                let row = FieldRow(title: titleLabel, editor: editor)
                row.setAccessibilityElement(true)
                row.setAccessibilityRole(.group)
                row.setAccessibilityLabel("\(command.title) \(field.displayTitle)")
                rows.append(row)
                updates.append(update)
            }

            let stack = FieldSetStack(rows, spacing: 8, fillsWidth: true)
            return (stack, { for u in updates { u() } })
        }

        private static func makeSingleField(
            for command: CommandDeclaration,
            draft: MenuItemConfigurationDraft
        ) -> (NSView, () -> Void) {
            let metadata = command.configurationField ?? command.hostCommand?.configurationField
            let axLabel = localized("\(command.title) configuration input")
            let readInput = { draft.inputText(for: command.id) }
            let writeInput: (String) -> Void = { draft.setInputText($0, for: command.id) }

            switch metadata?.kind ?? .text {
            case .application:
                let app = AppParameterView(value: readInput(), label: axLabel, onChange: writeInput)
                return (PluginSheetRow([(HostLabel(localized("Opens"), style: HostStyle.Settings.Font.body), .ideal),
                                        (app, .remaining)], spacing: HostStyle.Settings.Space.s3),
                        { app.updateValue(readInput()) })
            case .file, .folder:
                let path = ResourcePathFieldView(kind: metadata?.kind ?? .file, value: readInput(), onChange: writeInput)
                path.setAccessibilityLabel(axLabel)
                return (path, {
                    if !Self.isEditingText(in: path) { path.updateValue(readInput()) }
                })
            case .shortcut:
                let field = ShortcutNameFieldView(value: readInput(), accessibilityLabelOverride: axLabel,
                                                  onChange: writeInput)
                return (field, {
                    if !Self.isEditingText(in: field) { field.updateValue(readInput()) }
                })
            case .keyboardShortcut:
                let editor = KeyboardShortcutEditorView(shortcut: draft.keyboardShortcut(for: command.id),
                                                        accessibilityLabelOverride: axLabel) {
                    draft.setKeyboardShortcut($0, for: command.id)
                }
                return (editor, {
                    editor.update(shortcut: draft.keyboardShortcut(for: command.id))
                })
            case .multilineText:
                let textEditor = ConfigurationTextEditorView(
                    text: readInput(),
                    placeholder: SlotActionParametersView.parameterPlaceholder(for: command),
                    onChange: writeInput
                )
                textEditor.textView.setAccessibilityLabel(axLabel)
                let focus = TextEditorFocus(editor: textEditor)
                return (textEditor, { focus.updateText(readInput()) })
            case .toggle:
                let toggle = LabeledSwitchView(title: localized("Enabled"), accessibilityName: axLabel) {
                    draft.setOn($0, for: command.id)
                }
                return (toggle, {
                    toggle.isOn = draft.isOn(command.id)
                })
            case .choice:
                if let choices = metadata?.choices, !choices.isEmpty {
                    let hiddenLabel = HostLabel(axLabel)
                    let popUp = PluginSheetPopUp(titles: choices, label: hiddenLabel)
                    hiddenLabel.isHidden = true
                    hiddenLabel.accessibilityKind = .hidden
                    popUp.onChange = { index in
                        guard choices.indices.contains(index) else { return }
                        writeInput(choices[index])
                    }
                    let wrapper = PluginSheetStack([hiddenLabel, popUp], spacing: 0, fillsWidth: true)
                    return (wrapper, {
                        popUp.selectItem(at: choices.firstIndex(of: readInput()) ?? -1)
                    })
                } else {
                    let textField = NamedTextField(
                        text: readInput(),
                        placeholder: SlotActionParametersView.parameterPlaceholder(for: command),
                        accessibilityName: axLabel,
                        onChange: writeInput
                    )
                    return (textField, {
                        if textField.currentEditor() == nil { textField.updateText(readInput()) }
                    })
                }
            case .text:
                if command.hostCommand == .invokeService {
                    let service = ServiceNameFieldView(value: readInput(), accessibilityLabelOverride: axLabel,
                                                       onChange: writeInput)
                    return (service, {
                        if !Self.isEditingText(in: service) { service.updateValue(readInput()) }
                    })
                } else {
                    let textField = NamedTextField(
                        text: readInput(),
                        placeholder: SlotActionParametersView.parameterPlaceholder(for: command),
                        accessibilityName: axLabel,
                        onChange: writeInput
                    )
                    return (textField, {
                        if textField.currentEditor() == nil { textField.updateText(readInput()) }
                    })
                }
            case .url, .size, .position, .credential, .httpsEndpoint, .orderedChoices, .list:
                let textField = NamedTextField(
                    text: readInput(),
                    placeholder: SlotActionParametersView.parameterPlaceholder(for: command),
                    accessibilityName: axLabel,
                    onChange: writeInput
                )
                return (textField, {
                    if textField.currentEditor() == nil { textField.updateText(readInput()) }
                })
            }
        }

        private static func stringFieldValue(_ draft: MenuItemConfigurationDraft, key: String, commandID: CommandID) -> String {
            guard case .string(let value)? = draft.fieldValue(key, for: commandID) else { return "" }
            return value
        }

        private static func isEditingText(in view: NSView) -> Bool {
            if let field = view as? NSTextField, field.currentEditor() != nil { return true }
            return view.subviews.contains { isEditingText(in: $0) }
        }

    }

    /// Keep the regular multiline editor's appearance and Return behavior.
    private final class TextEditorFocus: NSObject, NSTextViewDelegate {
        private let editor: ConfigurationTextEditorView

        init(editor: ConfigurationTextEditorView) {
            self.editor = editor
            super.init()
            editor.textView.delegate = self
        }

        func updateText(_ text: String) {
            let textView = editor.textView
            guard !textView.hasMarkedText(), textView.window?.firstResponder !== textView else { return }
            editor.updateText(text)
        }

        func textDidChange(_ notification: Notification) {
            editor.textDidChange(notification)
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let window = textView.window, !textView.hasMarkedText() else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertTab(_:)): window.selectKeyView(following: textView)
            case #selector(NSResponder.insertBacktab(_:)): window.selectKeyView(preceding: textView)
            default: return false
            }
            return true
        }
    }

    private final class FieldSetStack: PluginSheetStack {
        override func advance(after item: NSView, height: CGFloat) -> CGFloat {
            guard let row = item as? FieldRow, let editor = row.editor as? ConfigurationTextEditorView else {
                return height
            }
            return height - editor.formHeightAllowance
        }
    }

    private final class FieldRow: PluginSheetRow {
        let editor: NSView

        init(title: NSView, editor: NSView) {
            self.editor = editor
            super.init([(title, .fixed(118)), (editor, .remaining)], spacing: 12, baselineAligned: true)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }
    }

    private final class LabeledSwitchView: PluginSheetRow {
        private let label: HostLabel
        private let control: SheetSwitch

        var isOn: Bool {
            get { control.state == .on }
            set { control.state = newValue ? .on : .off }
        }

        init(title: String, accessibilityName: String? = nil, onChange: @escaping (Bool) -> Void) {
            label = HostLabel(title)
            control = SheetSwitch(label: accessibilityName, onChange: onChange)
            super.init([(label, .ideal), (control, .ideal)], spacing: 8)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func firstBaseline(forWidth width: CGFloat) -> CGFloat {
            let height = size(forWidth: width).height
            let labelHeight = label.size(forWidth: width).height
            return label.firstBaseline(forWidth: width) + (height - labelHeight) / 2
        }
    }

    private final class SheetSwitch: NSSwitch, PluginSheetMeasuring {
        private let onChange: (Bool) -> Void
        private let spokenLabel: String?

        init(label: String?, onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            spokenLabel = label
            super.init(frame: .zero)
            target = self
            action = #selector(changed)
            setAccessibilityLabel(label)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func size(forWidth width: CGFloat) -> NSSize { intrinsicContentSize }

        override func accessibilityRole() -> NSAccessibility.Role? { .button }
        override func accessibilitySubrole() -> NSAccessibility.Subrole? { .switch }
        override func accessibilityLabel() -> String? { spokenLabel }
        override func accessibilityFrame() -> NSRect {
            let rect = bounds.insetBy(dx: -1, dy: -1)
            return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
        }
        override func accessibilityChildren() -> [Any]? { [] }

        override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
            [NSAccessibilityCustomAction(name: "press", handler: { [weak self] in
                guard let self else { return false }
                self.performClick(nil)
                return true
            })]
        }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            switch attribute {
            case .role: return NSAccessibility.Role.button.rawValue
            case .subrole: return NSAccessibility.Subrole.switch.rawValue
            case .description: return spokenLabel
            case .children: return []
            default: return super.accessibilityAttributeValue(attribute)
            }
        }

        @objc private func changed() { onChange(state == .on) }
    }

    private final class NamedTextField: ConfigurationTextFieldView {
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
