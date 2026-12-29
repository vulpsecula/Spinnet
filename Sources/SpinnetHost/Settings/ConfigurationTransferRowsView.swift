import AppKit

/// General's rows for exporting and importing the configuration.
final class ConfigurationTransferRowsView: PrivacyVerticalLayout {
    private let transfer: ConfigurationTransferModel
    private let exportRow: SettingsControlRow
    private let importRow: SettingsControlRow
    let export: PanelPillButton
    let importFile: PanelPillButton
    let undoImport: PanelPillButton
    let checkForUpdates: PanelPillButton

    init(transfer: ConfigurationTransferModel, checkForUpdates check: @escaping () -> Void) {
        self.transfer = transfer
        func button(_ title: String, _ name: String, _ action: @escaping () -> Void) -> PanelPillButton {
            let button = PanelPillButton(title: title, prominent: false, action: action)
            button.setAccessibilityLabel(name)
            button.setAccessibilityTitle("")
            button.cell?.setAccessibilityTitle("")
            return button
        }
        export = button(localized("Export"), localized("Export Configuration")) { [weak transfer] in transfer?.export() }
        importFile = button(localized("Import"), localized("Import Configuration")) { [weak transfer] in transfer?.chooseFile() }
        undoImport = button(localized("Undo"), localized("Undo Import")) { [weak transfer] in transfer?.undoImport() }
        checkForUpdates = button(localized("Check for Updates"), localized("Check for Updates"), check)
        exportRow = SettingsControlRow(title: localized("Export to File"), controls: [export])
        importRow = SettingsControlRow(title: localized("Import from File"), controls: [undoImport, checkForUpdates, importFile])
        super.init()
        append(exportRow)
        append(SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))
        append(importRow)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        export.isEnabled = !transfer.isBusy
        importFile.isEnabled = !transfer.isBusy
        undoImport.isEnabled = !transfer.isBusy
        undoImport.isHidden = transfer.importedAt == nil
        checkForUpdates.isHidden = transfer.problem != .needsNewerSpinnet
        let red = HostStyle.Status.needsAttention
        if transfer.problem == .notExported {
            exportRow.update(detail: localized("The file could not be saved."), dot: red)
        } else {
            exportRow.update(detail: nil)
        }
        switch transfer.problem {
        case .damaged: importRow.update(detail: localized("The file is damaged. Nothing was changed."), dot: red)
        case .needsNewerSpinnet: importRow.update(detail: localized("It needs a newer Spinnet. Nothing was changed."), dot: red)
        case .notImported: importRow.update(detail: localized("The import did not start. Nothing was changed."), dot: red)
        case .notExported, nil: importRow.update(detail: transfer.importedAt.map(Self.importedText))
        }
        importRow.invalidatePrivacyLayout()
    }

    static func importedText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = HostLocalization.locale
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        formatter.formattingContext = .middleOfSentence
        return localized("Imported \(formatter.string(from: date))")
    }
}
