import AppKit
import SpinnetCore

final class PluginSettingsFormView: PluginSheetStack {
    private let model: PluginSettingsModel
    private weak var parent: NSViewController?
    private let heading = HostLabel(localized("Settings"), style: HostStyle.TextStyle.bodyEmphasis)
    private let introduction: HostLabel
    private let keychain = pluginSheetLabel(localized("Spinnet keeps each key in your Keychain and adds it to requests itself; the Plugin never reads it."),
                                            .caption2, color: .secondaryLabelColor)
    private lazy var keychainNote = PluginSheetStack([keychain], spacing: 0, topInset: HostStyle.Settings.subtitleGap)
    private let errorLabel = pluginSheetLabel("", .caption, color: .systemRed)
    private var groupHeadings: [String: NSView] = [:]
    private var fields: [String: FieldRow] = [:]
    private var endpoint: EndpointConsentBoxView?
    private var missing: (titles: [String], view: NSView)?
    private var rowPresenter: HostSheetPresenter?

    init(model: PluginSettingsModel, parent: NSViewController? = nil) {
        self.model = model
        self.parent = parent
        introduction = pluginSheetLabel(localized("Shared by every Menu Item made from \(model.manifest.name)."),
                                        .caption, color: .secondaryLabelColor)
        super.init(spacing: 10, padding: 16, fill: HostStyle.quietFill(0.04), radius: HostStyle.Radius.card)
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        var content: [NSView] = [heading, introduction]
        for group in model.visibleGroups {
            if let name = group.name {
                let title = groupHeadings[name] ?? PluginSheetStack([Self.groupHeading(name)], spacing: 0, topInset: 8)
                groupHeadings[name] = title
                content.append(title)
            }
            for field in group.fields {
                let key = field.key ?? ""
                let row = fields[key] ?? makeRow(for: field, key: key)
                fields[key] = row
                row.update()
                content.append(row)
            }
        }
        if model.showsCredential {
            content.append(keychainNote)
        }
        if let consent = model.endpointConsent {
            let allowed = Set(consent.newHosts).isSubset(of: model.allowedEndpointHosts)
            let box = endpoint ?? EndpointConsentBoxView(consent: consent, allowed: allowed) { [weak self] allowed in
                guard let self, let hosts = self.model.endpointConsent?.newHosts else { return }
                if allowed { self.model.allowedEndpointHosts.formUnion(hosts) }
                else { self.model.allowedEndpointHosts.subtract(hosts) }
            }
            endpoint = box
            box.update(consent: consent, allowed: allowed)
            content.append(box)
        }
        let titles = model.missingTitles
        if !titles.isEmpty {
            if missing?.titles != titles {
                // The Plugin Settings board: one orange line under the
                // fields, with no box of its own.
                let label = PluginSheetSymbolLabel(localized("Still needed: \(titles.joined(separator: localized(", ")))"),
                                                   symbol: "exclamationmark.circle.fill", style: HostStyle.TextStyle.secondary,
                                                   color: Self.missingColor)
                missing = (titles, label)
            }
            if let missing { content.append(missing.view) }
        }
        if let error = model.error {
            errorLabel.attributedText = NSAttributedString(string: error, attributes: [.font: PluginSheetTypography.caption.font])
            content.append(errorLabel)
        }
        replaceItems(content)
    }

    /// The Plugin Settings board names a group as the Plugin wrote it, in
    /// 12-point semibold Secondary, not as an uppercase section label.
    static func groupHeading(_ name: String) -> HostLabel {
        HostLabel(name, style: HostTextStyle(size: 12, weight: .semibold), color: .secondaryLabelColor)
    }

    static let missingColor = PluginUIStyle.namedColor(.orange) ?? .systemOrange

    override func advance(after item: NSView, height: CGFloat) -> CGFloat {
        guard let row = item as? FieldRow, let editor = row.editor as? ConfigurationTextEditorView else { return height }
        // The multiline editor can extend into the row's spacing while the
        // following row keeps its ideal position.
        return height - editor.formHeightAllowance
    }

    private func makeRow(for field: CommandConfigurationField, key: String) -> FieldRow {
        let titleLabel = HostLabel(field.displayTitle)
        var titles: [NSView] = [titleLabel]
        if field.overridable {
            titles.append(pluginSheetLabel(localized("Per Menu Item"), .caption2, color: .secondaryLabelColor))
        }
        let title = PluginSheetStack(titles, spacing: HostStyle.Settings.subtitleGap)
        let (editor, update) = makeEditor(for: field, key: key, title: titleLabel)
        let row = FieldRow(title: title, editor: editor, update: update)
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityLabel("\(model.manifest.name) \(field.displayTitle)")
        return row
    }

    private func makeEditor(for field: CommandConfigurationField, key: String, title: HostLabel) -> (NSView, () -> Void) {
        let model = self.model
        let value = {
            guard case .string(let value)? = model.values[key] else { return "" }
            return value
        }
        let write: (String) -> Void = { model.values[key] = .string($0) }
        switch field.kind {
        case .choice:
            let popUp = PluginSheetPopUp(titles: field.choices.map { field.displayTitle(forChoice: $0) }, label: title)
            popUp.onChange = { index in
                guard field.choices.indices.contains(index) else { return }
                write(field.choices[index])
            }
            return (PluginSheetStack([popUp], spacing: 0), {
                popUp.selectItem(at: field.choices.firstIndex(of: value()) ?? -1)
            })
        case .toggle:
            let control = PluginSettingsSwitch()
            control.onChange = { model.values[key] = .bool($0) }
            return (PluginSheetStack([control], spacing: 0), {
                control.state = model.values[key] == .bool(true) ? .on : .off
            })
        case .folder, .file:
            let resource = ResourcePathFieldView(kind: field.kind, value: value(), onChange: write)
            return (resource, { resource.updateValue(value()) })
        case .multilineText:
            let editor = ConfigurationTextEditorView(text: value(), placeholder: field.placeholder ?? "", onChange: write)
            editor.formLayout = true
            return (editor, { editor.updateText(value()) })
        case .credential:
            let credential = CredentialFieldView(secret: model.secret(for: value()), placeholder: field.placeholder) {
                model.setSecret($0, for: value())
            }
            return (credential, { credential.updateSecret(model.secret(for: value())) })
        case .orderedChoices:
            let choices = OrderedChoices(model: model, field: field, key: key)
            return (choices, choices.update)
        case .list:
            let list = ListRows(model: model, field: field, key: key) { [weak self] edit in self?.editRow(edit) }
            return (list, list.update)
        default:
            let text = ConfigurationTextFieldView(text: value(), placeholder: field.placeholder ?? "", onChange: write)
            return (text, { text.updateText(value()) })
        }
    }

    private func editRow(_ edit: ListRowEdit) {
        guard let parent, parent.view.window != nil, rowPresenter == nil else {
            if edit.isNew { model.removeRow(at: edit.index, from: edit.key) }
            return
        }
        let cancel = { [model] in
            if edit.isNew { model.removeRow(at: edit.index, from: edit.key) }
        }
        let presenter = HostSheetPresenter(onUserDismiss: cancel, onDidDismiss: { [weak self] in
            self?.rowPresenter = nil
        })
        rowPresenter = presenter
        presenter.update(isPresented: true, over: parent) {
            let controller = PluginListRowSheetViewController(edit: edit, textScale: self.hostEnvironment.textScale, onSave: { [weak self, weak parent] cells in
                guard let self, let parent else { return }
                for (column, text) in cells { self.model.setCell(text, column: column, row: edit.index, in: edit.key) }
                self.rowPresenter?.update(isPresented: false, over: parent) {
                    preconditionFailure("Closing the row sheet") // Not localized: an internal invariant
                }
            }, onCancel: { [weak self] in self?.rowPresenter?.dismissFromSheet() })
            return controller
        }
    }

    private final class FieldRow: PluginSheetRow {
        let update: () -> Void
        let editor: NSView

        init(title: NSView, editor: NSView, update: @escaping () -> Void) {
            self.update = update
            self.editor = editor
            super.init([(title, .fixed(118)), (editor, .remaining)], spacing: 12, baselineAligned: true)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }
    }

    private final class OrderedChoices: PluginSheetStack {
        private let model: PluginSettingsModel
        private let field: CommandConfigurationField
        private let key: String
        private let note = pluginSheetLabel(localized("Checked ones are used, in this order."), .caption2, color: .secondaryLabelColor)
        private var rows: [String: ChoiceRow] = [:]

        init(model: PluginSettingsModel, field: CommandConfigurationField, key: String) {
            self.model = model
            self.field = field
            self.key = key
            super.init(spacing: 4)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override func size(forWidth width: CGFloat) -> NSSize { super.size(forWidth: min(250, width)) }

        override func firstBaseline(forWidth width: CGFloat) -> CGFloat {
            super.firstBaseline(forWidth: width) + 0.75 + (hostEnvironment.textScale - 1) * 0.5
        }

        func update() {
            let checked = model.orderedChoices(for: key)
            let choices = checked + field.choices.filter { !checked.contains($0) }
            let content: [NSView] = choices.map { choice in
                let row = rows[choice] ?? ChoiceRow(choice: choice, key: key, model: model)
                rows[choice] = row
                let index = checked.firstIndex(of: choice)
                row.check.state = index == nil ? .off : .on
                row.up.isHidden = index == nil
                row.down.isHidden = index == nil
                row.up.isEnabled = index != 0
                row.down.isEnabled = index != checked.count - 1
                return row
            }
            replaceItems(content + [note])
        }

        private final class ChoiceRow: PluginSheetRow {
            let check: PluginSheetCheckBox
            let up: PluginSheetButton
            let down: PluginSheetButton

            init(choice: String, key: String, model: PluginSettingsModel) {
                check = PluginSheetCheckBox(choice)
                up = PluginSheetButton("", symbol: "chevron.up", borderless: true) { model.moveChoice(choice, by: -1, for: key) }
                down = PluginSheetButton("", symbol: "chevron.down", borderless: true) { model.moveChoice(choice, by: 1, for: key) }
                super.init([(check, .fixed(92)), (up, .ideal), (down, .ideal), (PluginSheetRow.spacer(), .remaining)], spacing: HostStyle.Settings.Space.s2)
                check.onChange = { model.setChoice(choice, enabled: $0, for: key) }
                up.nameForAccessibility(localized("Move \(choice) up"))
                down.nameForAccessibility(localized("Move \(choice) down"))
            }

            required init?(coder: NSCoder) { fatalError("Not supported") }
        }
    }

    private final class AddRowButton: PluginSheetButton {
        private let caption = PluginSheetSymbolLabel(localized("Add Row"), symbol: "plus", color: .secondaryLabelColor)

        init() {
            super.init(localized("Add Row"), borderless: true, action: {})
            addSubview(caption)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var intrinsicContentSize: NSSize { caption.size(forWidth: .infinity) }
        override var isEnabled: Bool {
            didSet { caption.alphaValue = isEnabled ? 1 : 0.5 }
        }

        override func layout() {
            super.layout()
            caption.frame = bounds
        }

        override func draw(_ dirtyRect: NSRect) {}

        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

        override func accessibilityFrame() -> NSRect {
            let start = pixelRounded(1.5 + (hostEnvironment.textScale - 1) * 2, .toNearestOrEven)
            let rect = NSRect(x: start, y: 0, width: bounds.width - start, height: bounds.height)
            return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
        }
    }

    private final class ListRows: PluginSheetStack {
        private let model: PluginSettingsModel
        private let field: CommandConfigurationField
        private let key: String
        private let edit: (ListRowEdit) -> Void
        private let empty: HostLabel
        private let add = AddRowButton()
        private var rowViews: [ListRow] = []

        init(model: PluginSettingsModel, field: CommandConfigurationField, key: String, edit: @escaping (ListRowEdit) -> Void) {
            self.model = model
            self.field = field
            self.key = key
            self.edit = edit
            empty = pluginSheetLabel(field.placeholder ?? localized("No rows yet."), .caption, color: .secondaryLabelColor)
            super.init(spacing: 8)
            add.nameForAccessibility(localized("Add a row to \(field.displayTitle)"))
            add.run = { [weak self] in self?.addRow() }
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func update() {
            let rows = model.rows(for: key)
            while rowViews.count < rows.count {
                let index = rowViews.count
                rowViews.append(ListRow(model: model, key: key, index: index) { [weak self] in self?.openRow(at: index, isNew: false) })
            }
            if rowViews.count > rows.count { rowViews.removeLast(rowViews.count - rows.count) }
            for (index, row) in rowViews.enumerated() {
                let name = rowName(rows[index], field: field, index: index)
                row.update(name: name, summary: rowSummary(rows[index], field: field, name: name),
                           monospaced: summaryIsAddresses, canMoveUp: index > 0, canMoveDown: index + 1 < rows.count)
            }
            add.isEnabled = rows.count < (field.maxRows ?? CommandConfigurationField.listRowLimit)
            replaceItems(rows.isEmpty ? [empty, add] : rowViews.map { $0 as NSView } + [add])
        }

        /// The Plugin Settings board sets a row's addresses in the
        /// monospaced face, as the row sheet edits them.
        private var summaryIsAddresses: Bool {
            let rest = field.columns.dropFirst()
            return !rest.isEmpty && rest.allSatisfy { $0.kind == .urlTemplate }
        }

        private func addRow() {
            let count = model.rows(for: key).count
            guard count < (field.maxRows ?? CommandConfigurationField.listRowLimit) else { return }
            model.addRow(to: key)
            openRow(at: count, isNew: true)
        }

        private func openRow(at index: Int, isNew: Bool) {
            let rows = model.rows(for: key)
            guard rows.indices.contains(index) else { return }
            edit(ListRowEdit(field: field, key: key, index: index, cells: rows[index], isNew: isNew))
        }

        final class ListRow: PluginSheetStack {
            static let height: CGFloat = 48
            static var paddingTuple: (top: CGFloat, leading: CGFloat, trailing: CGFloat) { (8, 10, 4) }
            static let buttonGap = HostStyle.Settings.Space.s1
            private let name = HostLabel()
            private let summary = pluginSheetLabel("", .caption2, color: .secondaryLabelColor)
            private let edit: PluginSheetButton
            private let up: PluginSheetButton
            private let down: PluginSheetButton
            private let remove: PluginSheetButton

            init(model: PluginSettingsModel, key: String, index: Int, open: @escaping () -> Void) {
                edit = PluginSheetButton("", symbol: "pencil", borderless: true, action: open)
                up = PluginSheetButton("", symbol: "chevron.up", borderless: true) { model.moveRow(at: index, by: -1, in: key) }
                down = PluginSheetButton("", symbol: "chevron.down", borderless: true) { model.moveRow(at: index, by: 1, in: key) }
                remove = PluginSheetButton("", symbol: "minus.circle", borderless: true) { model.removeRow(at: index, from: key) }
                let text = PluginSheetStack([name, summary], spacing: 0)
                super.init([PluginSheetRow([(text, .remaining), (edit, .ideal), (up, .ideal), (down, .ideal), (remove, .ideal)],
                                           spacing: Self.buttonGap)],
                           spacing: 0, padding: Self.paddingTuple.top, fill: HostStyle.faded(.quaternaryLabelColor, 0.45),
                           radius: HostStyle.Settings.Radius.sm)
                // The Search Sites board: rows 48 high, padding 8 4 8 10.
                sidePadding = (Self.paddingTuple.leading, Self.paddingTuple.trailing)
                minimumHeight = Self.height
                name.lineLimit = 1
                summary.tracking = 0.16
                summary.lineLimit = 1
                summary.truncationMode = .middle
                edit.toolTip = localized("Edit")
            }

            required init?(coder: NSCoder) { fatalError("Not supported") }

            func update(name: String, summary: String?, monospaced: Bool = false, canMoveUp: Bool, canMoveDown: Bool) {
                self.name.text = name
                let font = PluginSheetTypography.caption2.font
                self.summary.attributedText = NSAttributedString(string: summary ?? "", attributes: [
                    .font: monospaced ? NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular) : font
                ])
                self.summary.isHidden = summary == nil
                edit.nameForAccessibility(localized("Edit \(name)"))
                up.nameForAccessibility(localized("Move \(name) up"))
                down.nameForAccessibility(localized("Move \(name) down"))
                remove.nameForAccessibility(localized("Remove \(name)"))
                up.isEnabled = canMoveUp
                down.isEnabled = canMoveDown
                invalidateSheetLayout()
            }
        }
    }
}

private final class PluginSettingsSwitch: NSSwitch, PluginSheetMeasuring {
    var onChange: (Bool) -> Void = { _ in }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        target = self
        action = #selector(changed)
    }

    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("Not supported") }

    func size(forWidth width: CGFloat) -> NSSize { intrinsicContentSize }
    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        let titleFont = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        return max(firstBaselineOffsetFromTop, PluginSheetTypography.textLayout.defaultBaselineOffset(for: titleFont))
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    override func accessibilityChildren() -> [Any]? { [] }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.checkBox.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func changed() { onChange(state == .on) }
}
