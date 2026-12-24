import AppKit
import SpinnetCore

/// What happens to a screenshot once it is taken, as rows of the Plugin's
/// sheet. File format and folder show only while screenshots are saved.
final class ScreenshotSettingsRowsView: PrivacyVerticalLayout {
    private let model: ScreenshotSettingsModel
    private let afterCapture: SettingsCapsulePopUpButton
    private let format: SettingsCapsulePopUpButton
    private let folder: SettingsControlRow
    private let rows = PrivacyVerticalLayout()
    private let afterCaptureRow: SettingsControlRow
    private let formatRow: SettingsControlRow

    init(model: ScreenshotSettingsModel) {
        self.model = model
        afterCapture = SettingsCapsulePopUpButton(label: localized("After Capture"),
                                                  titles: ScreenshotSettings.AfterCapture.allCases.map(\.localizedTitle), selectedIndex: -1) {
            model.afterCapture = ScreenshotSettings.AfterCapture.allCases[$0]
        }
        format = SettingsCapsulePopUpButton(label: localized("Format"),
                                            titles: ScreenshotSettings.FileFormat.allCases.map(\.localizedTitle), selectedIndex: -1) {
            model.format = ScreenshotSettings.FileFormat.allCases[$0]
        }
        let choose = HostCapsuleButton(title: localized("Choose"), height: HostStyle.Settings.Control.sm, action: model.chooseFolder)
        choose.accessibleName = localized("Choose Save Folder")
        let width: CGFloat = 176
        afterCaptureRow = SettingsControlRow(title: localized("After Capture"), controls: [afterCapture], controlWidth: width)
        formatRow = SettingsControlRow(title: localized("Format"), controls: [format], controlWidth: width)
        folder = SettingsControlRow(title: localized("Save Folder"), controls: [choose])
        super.init()
        spokenRole = .group
        setAccessibilityLabel(localized("Screenshot Settings"))
        append(PrivacyCardLayout(content: rows))
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        afterCapture.selectedIndex = ScreenshotSettings.AfterCapture.allCases.firstIndex(of: model.afterCapture) ?? 0
        format.selectedIndex = ScreenshotSettings.FileFormat.allCases.firstIndex(of: model.format) ?? 0
        if let problem = model.folderProblem { folder.text.update(warning: problem) }
        else { folder.text.update(detail: (model.saveFolder as NSString).abbreviatingWithTildeInPath) }
        func divider() -> Row { Row(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)) }
        rows.setRows([Row(view: afterCaptureRow)] + (model.afterCapture.saves
            ? [divider(), Row(view: formatRow), divider(), Row(view: folder)] : []))
    }
}
