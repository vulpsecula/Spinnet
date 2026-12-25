import AppKit
import SpinnetCore

/// Clipboard History: whether what you copy is collected, how long it is
/// kept, and the Apps it never comes from.
final class ClipboardHistoryCardView: PrivacyVerticalLayout {
    private let model: ClipboardHistorySettingsModel
    private let heading = PrivacySectionHeading(localized("Clipboard History"))
    private let rows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
    private(set) lazy var collect = GeneralSettingsToggle(label: localized("Collect what you copy")) { [weak self] in self?.setCollecting($0) }
    private(set) lazy var retention = SettingsCapsulePopUpButton(
        label: localized("Keep entries for"), titles: ClipboardRetention.allCases.map { localized(key: $0.rawValue) },
        selectedIndex: 0) { [weak self] index in self?.model.retention = ClipboardRetention.allCases[index] }
    let picker: NeverCollectPicker
    private(set) lazy var clear = PrivacyFooterLink(localized("Clear History"), destructive: true) { [weak self] in self?.model.clear() }
    private lazy var collectRow = SettingsControlRow(badge: SettingsGlyphBadgeView(.clipboardText),
                                                     title: localized("Collect what you copy"), controls: [collect])
    private lazy var footer = PrivacyFooterStrip([clear])
    private(set) lazy var retentionRow = SettingsControlRow(
        badge: SettingsGlyphBadgeView(.clock), title: localized("Keep entries for"),
        controls: [retention], controlWidth: SettingsControlRow.controlColumn)
    private let retentionDivider = SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)
    private let neverCollectDivider = SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)
    /// Where the Clipboard History window's Never Collect From leads.
    private(set) lazy var neverCollectRow = SettingsControlRow(
        badge: SettingsGlyphBadgeView(.prohibit), title: localized("Never collect from"),
        controls: [picker.icons, picker.popUp], controlWidth: SettingsControlRow.controlColumn)

    init(model: ClipboardHistorySettingsModel) {
        self.model = model
        picker = NeverCollectPicker(model: model)
        super.init(width: HostStyle.Settings.columnWidth)
        append(heading, bottom: HostStyle.Settings.sectionHeadingGap)
        append(PrivacyCardLayout(content: rows))
        rows.spokenRole = .group
        rows.setAccessibilityLabel(localized("Clipboard History"))
        rows.append(collectRow)
        rows.append(retentionDivider)
        rows.append(retentionRow)
        rows.append(neverCollectDivider)
        rows.append(neverCollectRow)
        rows.append(footer)
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The first time, the switch waits for the answer.
    private func setCollecting(_ collects: Bool) {
        model.setCollecting(collects)
        collect.isOn = model.collectionEnabled
    }

    override func applyModelState() {
        let count = model.entryCount
        heading.count = count == 0 ? "" : count == 1 ? localized("1 entry") : localized("\(count) entries")
        collect.isOn = model.collectionEnabled
        collectRow.update(detail: model.error, dot: model.error == nil ? nil : HostStyle.Status.failed)
        let index = ClipboardRetention.allCases.firstIndex(of: model.retention) ?? 0
        if retention.selectedIndex != index { retention.selectedIndex = index }
        picker.update()
        neverCollectRow.invalidatePrivacyLayout()
        // With collection off, only what is still kept has a period.
        for view in [retentionDivider, retentionRow] { view.isHidden = !model.collectionEnabled && count == 0 }
        for view in [neverCollectDivider, neverCollectRow] { view.isHidden = !model.collectionEnabled }
        footer.isHidden = count == 0
        rows.invalidatePrivacyLayout()
    }
}

/// The one question, the first time collection is turned on.
final class ClipboardCollectionSheetViewController: HostViewController {
    private let model: ClipboardHistorySettingsModel
    private let picker: NeverCollectPicker
    private(set) lazy var collect = HostCapsuleButton(title: localized("Collect"), role: .accent) { [model] in model.confirmCollecting() }
    private lazy var row = SettingsControlRow(title: localized("Never collect from"), controls: [picker.icons, picker.popUp], controlWidth: 96)

    init(model: ClipboardHistorySettingsModel) {
        self.model = model
        picker = NeverCollectPicker(model: model)
        super.init(nibName: nil, bundle: nil)
        observe(model)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let title = localized("Collect what you copy?")
        let period = localized(key: model.retention.rawValue)
        let message = HostLabel(localized("Text, images and files you copy stay on this Mac for \(period). Plugins see them only when you let them."),
                                style: HostStyle.Settings.Font.bodyRegular, color: HostStyle.Chrome.label)
        let rows = PrivacyVerticalLayout()
        rows.append(row)
        let content = PrivacyVerticalLayout()
        let paragraph = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s1)
        paragraph.append(message)
        content.append(paragraph, bottom: HostStyle.Settings.Space.s4)
        content.append(PrivacyCardLayout(content: rows))
        let cancel = HostCapsuleButton(title: localized("Cancel")) { [model] in model.cancelCollecting() }
        cancel.shortcut = .cancelAction
        collect.shortcut = .defaultAction
        view = SettingsSheetView(header: SettingsSheetHeaderView(title: title), content: content,
                                 foot: SettingsSheetFootView(buttons: [cancel, collect]))
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel(title)
        applyModelState()
    }

    override func applyModelState() {
        picker.update()
        row.invalidatePrivacyLayout()
    }
}
