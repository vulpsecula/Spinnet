import AppKit
import SpinnetCore

final class PluginListRowSheetViewController: HostViewController {
    private let edit: ListRowEdit
    private var cells: [String: String]
    private let onSave: ([String: String]) -> Void
    private let onCancel: () -> Void
    private let textScale: CGFloat
    private lazy var saveButton = PluginSheetButton(localized("Save"), shortcut: .defaultAction) { [weak self] in
        guard let self, self.canSave else { return }
        self.onSave(self.cells)
    }

    init(edit: ListRowEdit, textScale: CGFloat = 1, onSave: @escaping ([String: String]) -> Void, onCancel: @escaping () -> Void) {
        self.edit = edit
        cells = edit.cells
        self.textScale = textScale
        self.onSave = onSave
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var canSave: Bool { edit.field.columns.allSatisfy { $0.accepts(cells[$0.key] ?? "") } }

    override func loadView() {
        let heading = edit.isNew ? localized("Add to \(edit.field.displayTitle)") : localized("Edit \(edit.field.displayTitle)")
        var content: [NSView] = [pluginSheetLabel(heading, .headline)]
        for column in edit.field.columns {
            let field = ConfigurationTextFieldView(text: cells[column.key] ?? "",
                                                   placeholder: column.placeholder ?? column.displayTitle) { [weak self] text in
                guard let self else { return }
                self.cells[column.key] = text
                self.saveButton.isEnabled = self.canSave
            }
            field.setAccessibilityLabel(column.displayTitle)
            field.cell?.setAccessibilityLabel(column.displayTitle)
            var columnViews: [NSView] = [HostLabel(column.displayTitle), field]
            if column.kind == .urlTemplate {
                columnViews.append(PluginSheetParagraph(localized("Use https and put {query} once, in the path or query, where the search text goes."),
                                                         typography: .caption2))
            }
            content.append(PluginSheetStack(columnViews, spacing: 4))
        }
        saveButton.isEnabled = canSave
        content.append(PluginSheetRow([
            PluginSheetRow.spacer(),
            PluginSheetButton(localized("Cancel"), shortcut: .cancel, action: onCancel),
            saveButton
        ]))
        let sheet = PluginSheetStack(content, spacing: 12, padding: 20)
        sheet.updateHostEnvironment { $0.textScale = textScale }
        sheet.frame.size = sheet.size(forWidth: 420)
        view = sheet
        preferredContentSize = sheet.frame.size
    }
}
