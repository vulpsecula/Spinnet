import AppKit
import SpinnetCore

/// Plugin Data: what Spinnet keeps for each Plugin, and for the removed ones
/// whose data the user kept. Under a Plugin stand the websites the user let it
/// contact besides its own. Clear, Delete and Remove act at once and offer Undo.
final class PluginDataCardView: PrivacyVerticalLayout {
    private let model: PluginDataManagementModel
    private let heading = PrivacySectionHeading(localized("Plugin Data"))
    private let rows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
    private var dataRows: [PluginID: PluginDataRow] = [:]
    private var hostRows: [PluginID: [String: SettingsControlRow]] = [:]
    private var shown: [NSView] = []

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
        var plugins: [PluginID: PluginDataRow] = [:]
        var hosts: [PluginID: [String: SettingsControlRow]] = [:]
        var sequence: [Row] = []
        var identity: [NSView] = []
        for entry in model.kept {
            let row = dataRows[entry.id].flatMap { $0.status == entry.status ? $0 : nil }
                ?? PluginDataRow(entry) { [weak model] in model?.clear(entry.id) }
            row.update(entry)
            plugins[entry.id] = row
            if !sequence.isEmpty { sequence.append(.init(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))) }
            sequence.append(.init(view: row))
            identity.append(row)
            for host in entry.kept.addedHosts {
                let row = hostRows[entry.id]?[host] ?? hostRow(host, of: entry)
                hosts[entry.id, default: [:]][host] = row
                sequence.append(.init(view: IndentedDividerView()))
                sequence.append(.init(view: row))
                identity.append(row)
            }
        }
        (dataRows, hostRows) = (plugins, hosts)
        // The same rows again keep their place, and the keyboard focus in it.
        if !identity.elementsEqual(shown, by: ===) {
            shown = identity
            rows.setRows(sequence)
        }
        rows.invalidatePrivacyLayout()
    }

    private func hostRow(_ host: String, of entry: PluginDataEntry) -> SettingsControlRow {
        let button = PanelPillButton(title: localized("Remove"), prominent: false) { [weak model] in
            model?.removeHost(host, of: entry.id)
        }
        button.setAccessibilityLabel(localized("Stop \(entry.name) from contacting \(host)"))
        return SettingsControlRow(title: host, leading: SettingsControlRow.textIndent, controls: [button],
                                  controlWidth: SettingsControlRow.controlColumn)
    }

    /// For tests.
    func row(of id: PluginID) -> PluginDataRow? { dataRows[id] }
    func row(ofHost host: String, of id: PluginID) -> SettingsControlRow? { hostRows[id]?[host] }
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

/// The hairline between a Plugin and what stands under it, from where its
/// text starts.
private final class IndentedDividerView: PrivacyLayoutView {
    private let line = SettingsRowDividerView()

    override init() {
        super.init()
        setAccessibilityElement(false)
        addSubview(line)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let x = SettingsControlRow.textIndent
        place(line, x: x, y: 0, width: width - x - HostStyle.Settings.Space.s2_5, height: HostStyle.Settings.hairline, placing: placing)
        return HostStyle.Settings.hairline
    }
}

extension PluginDataEntry {
    /// Nil for a Plugin whose package is gone, or was refused.
    var managementIcon: MenuItemIcon? {
        guard let manifest, status == .installed else { return nil }
        return MenuItemIcon(manifest: manifest, packageRoot: packageRoot)
    }
}
