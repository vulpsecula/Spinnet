import AppKit
import SpinnetCore

/// Plugin Data: what Spinnet keeps for each Plugin, and for the removed ones
/// whose data the user kept. Clear and Delete act at once and offer Undo.
final class PluginDataCardView: PrivacyVerticalLayout {
    private let model: PluginDataManagementModel
    private let heading = PrivacySectionHeading(localized("Plugin Data"))
    private let rows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
    private var dataRows: [PluginID: PluginDataRow] = [:]
    private var shown: [PluginID] = []

    init(model: PluginDataManagementModel) {
        self.model = model
        super.init(width: HostStyle.Settings.columnWidth)
        append(heading, bottom: HostStyle.Settings.sectionHeadingGap)
        append(PrivacyCardLayout(content: rows))
        rows.spokenRole = .group
        rows.setAccessibilityLabel(localized("Plugin Data"))
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        // With nothing kept there is nothing to say.
        isHidden = model.kept.isEmpty
        heading.count = model.keptBytes == 0 ? "" : PluginKeptData.size(model.keptBytes)
        var retained: [PluginID: PluginDataRow] = [:]
        for entry in model.kept {
            let row = dataRows[entry.id].flatMap { $0.status == entry.status ? $0 : nil }
                ?? PluginDataRow(entry) { [weak model] in model?.clear(entry.id) }
            row.update(entry)
            retained[entry.id] = row
        }
        let isSame = model.kept.map(\.id) == shown && model.kept.allSatisfy { retained[$0.id] === dataRows[$0.id] }
        dataRows = retained
        if !isSame {
            shown = model.kept.map(\.id)
            var sequence: [Row] = []
            for id in shown {
                if !sequence.isEmpty { sequence.append(.init(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))) }
                retained[id].map { sequence.append(.init(view: $0)) }
            }
            rows.setRows(sequence)
        }
        rows.invalidatePrivacyLayout()
    }

    /// For tests.
    func row(of id: PluginID) -> PluginDataRow? { dataRows[id] }
}

final class PluginDataRow: SettingsControlRow {
    let status: PluginDataEntry.Status
    let button: PanelPillButton
    private let badge = PluginBadgeView(side: HostStyle.Settings.badgeSize)

    init(_ entry: PluginDataEntry, clear: @escaping () -> Void) {
        status = entry.status
        let title = entry.status == .removed ? localized("Delete") : localized("Clear")
        button = PanelPillButton(title: title, prominent: false, action: clear)
        button.setAccessibilityLabel(localized("\(title): \(entry.name)"))
        super.init(badge: badge, title: entry.name, controls: [button], controlWidth: SettingsControlRow.controlColumn)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ entry: PluginDataEntry) {
        badge.update(entry.managementIcon)
        let amount = entry.kept.amount
        update(detail: entry.status == .removed ? localized("Plugin removed, \(amount) kept") : amount)
    }
}

extension PluginDataEntry {
    /// Nil for a Plugin whose package is gone, or was refused.
    var managementIcon: MenuItemIcon? {
        guard let manifest, status == .installed else { return nil }
        return MenuItemIcon(manifest: manifest, packageRoot: packageRoot)
    }
}
