import AppKit
import SpinnetCore

/// One row of a `list` setting, a field per column. The row is stored as a
/// whole, so this sheet has a Save.
final class PluginListRowSheetViewController: HostViewController {
    private let edit: ListRowEdit
    private var cells: [String: String]
    private let onSave: ([String: String]) -> Void
    private let onCancel: () -> Void
    private lazy var saveButton: HostCapsuleButton = {
        let button = HostCapsuleButton(title: localized("Save"), role: .accent) { [weak self] in
            guard let self, self.canSave else { return }
            self.onSave(self.cells)
        }
        button.shortcut = .defaultAction
        return button
    }()

    init(edit: ListRowEdit, onSave: @escaping ([String: String]) -> Void, onCancel: @escaping () -> Void) {
        self.edit = edit
        cells = edit.cells
        self.onSave = onSave
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var canSave: Bool { edit.field.columns.allSatisfy { $0.accepts(cells[$0.key] ?? "") } }

    override func loadView() {
        let rows = PrivacyVerticalLayout()
        for (index, column) in edit.field.columns.enumerated() {
            if index > 0 { rows.append(SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)) }
            rows.append(ColumnRow(column, text: cells[column.key] ?? "") { [weak self] text in
                guard let self else { return }
                self.cells[column.key] = text
                self.saveButton.isEnabled = self.canSave
            })
        }
        let content = PrivacyVerticalLayout()
        content.append(PrivacyCardLayout(content: rows))
        saveButton.isEnabled = canSave
        let cancel = HostCapsuleButton(title: localized("Cancel"), action: onCancel)
        cancel.shortcut = .cancelAction
        let title = edit.isNew ? localized("Add to \(edit.field.displayTitle)") : localized("Edit \(edit.field.displayTitle)")
        view = SettingsSheetView(header: SettingsSheetHeaderView(title: title), content: content,
                                 foot: SettingsSheetFootView(buttons: [cancel, saveButton]))
    }

    /// A column's name and field, and what is wrong once it was left so.
    private final class ColumnRow: PrivacyLayoutView {
        private let title: HostLabel
        private let field: ConfigurationTextFieldView
        private let problem = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refused)

        init(_ column: ListFieldColumn, text: String, onChange: @escaping (String) -> Void) {
            title = HostLabel(column.displayTitle, style: HostStyle.Settings.Font.body)
            field = ConfigurationTextFieldView(text: text, placeholder: column.placeholder ?? "", onChange: { _ in })
            super.init()
            field.setAccessibilityLabel(column.displayTitle)
            field.cell?.setAccessibilityLabel(column.displayTitle)
            field.onChange = { [weak self] text in
                self?.show(nil)
                onChange(text)
            }
            field.onCommit = { [weak self, weak field] in
                guard let text = field?.stringValue, !text.isEmpty, !column.accepts(text), column.kind == .urlTemplate else { return }
                self?.show(localized("Use https, with {query} once where the search text goes."))
            }
            problem.isHidden = true
            for view in [title, field, problem] as [NSView] { addSubview(view) }
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        private func show(_ text: String?) {
            guard problem.text != text ?? "" else { return }
            problem.text = text ?? ""
            problem.isHidden = text == nil
            field.edgeColor = text == nil ? nil : HostStyle.Chrome.refused
            invalidatePrivacyLayout()
        }

        override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
            let inset = HostStyle.Settings.Space.s4
            let x = inset + PluginAccessDetailsView.labelColumn + HostStyle.Settings.Space.s3
            let fieldWidth = max(1, width - x - inset)
            let titleHeight = title.size(forWidth: PluginAccessDetailsView.labelColumn).height
            let fieldHeight = field.size(forWidth: fieldWidth).height
            let line = max(HostStyle.Settings.Control.lg, max(titleHeight, fieldHeight) + 2 * HostStyle.Settings.Space.s2)
            place(title, x: inset, y: (line - titleHeight) / 2, width: PluginAccessDetailsView.labelColumn, height: titleHeight, placing: placing)
            place(field, x: x, y: (line - fieldHeight) / 2, width: fieldWidth, height: fieldHeight, placing: placing)
            guard !problem.isHidden else { return line }
            let height = problem.size(forWidth: fieldWidth).height
            place(problem, x: x, y: line, width: fieldWidth, height: height, placing: placing)
            return line + height + HostStyle.Settings.Space.s2
        }
    }
}
