import AppKit
import SpinnetCore

/// What Plugins Can Reach: one row for each kind of thing that is the user's,
/// which opens to its Plugins and one switch each. Searching leaves only
/// what the Plugins found can reach.
final class PluginReachCardView: PrivacyVerticalLayout, NSTextFieldDelegate {
    private struct PluginKey: Hashable { let group: PluginReachGroup, plugin: PluginID }

    private let model: PluginDataManagementModel
    private let privacy: PrivacyPermissionsModel
    private let removePlugin: (PluginID) -> Void
    private let searchRow = SettingsSearchRow(prompt: localized("Search Plugins"))
    private let heading: PrivacySectionHeading
    private let rows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
    private let empty = SettingsControlRow(title: "")
    private var groupRows: [PluginReachGroup: SettingsDisclosureRowButton] = [:]
    private var pluginRows: [PluginKey: PluginReachRow] = [:]
    private var footer: (id: PluginID, strip: PrivacyFooterStrip)?
    private(set) var openGroups: Set<PluginReachGroup> = []
    private var shown: [AnyHashable] = []

    init(model: PluginDataManagementModel, privacy: PrivacyPermissionsModel, removePlugin: @escaping (PluginID) -> Void) {
        self.model = model
        self.privacy = privacy
        self.removePlugin = removePlugin
        heading = PrivacySectionHeading(localized("What Plugins Can Reach"), trailing: searchRow)
        super.init(width: HostStyle.Settings.columnWidth)
        append(heading, bottom: HostStyle.Settings.sectionHeadingGap)
        append(PrivacyCardLayout(content: rows))
        rows.spokenRole = .group
        rows.setAccessibilityLabel(localized("What Plugins Can Reach"))
        searchRow.field.delegate = self
        observe(model)
        observe(privacy)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func controlTextDidChange(_ notification: Notification) { model.search = searchRow.field.stringValue }

    /// Esc empties a search before it does anything else.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)), !model.search.isEmpty else { return false }
        textView.string = ""
        searchRow.field.stringValue = ""
        model.search = ""
        return true
    }

    func toggle(_ group: PluginReachGroup) {
        // A switch that is about to go must not keep the keyboard.
        if openGroups.remove(group) != nil {
            if let responder = window?.firstResponder as? NSView,
               pluginRows.contains(where: { $0.key.group == group && responder.isDescendant(of: $0.value) }) {
                window?.makeFirstResponder(groupRows[group])
            }
        } else {
            openGroups.insert(group)
        }
        applyModelState()
    }

    override func applyModelState() {
        if searchRow.field.stringValue != model.search { searchRow.field.stringValue = model.search }
        let found = model.matching.filter { $0.status == .installed }
        heading.count = !model.isSearching ? "" : found.count == 1 ? localized("1 Plugin") : localized("\(found.count) Plugins")
        let versions = Dictionary(found.compactMap { entry in entry.manifest.map { (entry.id, $0.version) } },
                                  uniquingKeysWith: { first, _ in first })
        let icons = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var sequence: [Row] = []
        var identity: [AnyHashable] = []
        var keptPlugins: [PluginKey: PluginReachRow] = [:]
        for (group, plugins) in privacy.pluginReach(of: found.compactMap(\.manifest)) {
            if !sequence.isEmpty { sequence.append(.init(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))) }
            let isOpen = model.isSearching || openGroups.contains(group)
            let row = groupRow(group)
            let line = PluginReach.line(plugins)
            row.update(detail: model.isSearching ? nil : line.text, dot: line.asks ? HostStyle.Status.needsAttention : nil)
            row.isCollapsible = !model.isSearching
            row.setExpanded(isOpen, animated: true)
            sequence.append(.init(view: row))
            identity.append(group)
            guard isOpen else { continue }
            for plugin in plugins {
                let key = PluginKey(group: group, plugin: plugin.pluginID)
                let row = pluginRows[key] ?? PluginReachRow(name: plugin.name)
                row.update(plugin, icon: icons[plugin.pluginID]?.managementIcon) { [weak self] on in
                    guard let version = versions[plugin.pluginID] else { return }
                    self?.privacy.setReach(plugin, on: on, version: version)
                }
                keptPlugins[key] = row
                sequence.append(.init(view: IndentedDividerView()))
                sequence.append(.init(view: row))
                identity.append(key)
            }
        }
        pluginRows = keptPlugins

        if model.isSearching, found.count == 1, let entry = found.first {
            if footer?.id != entry.id { footer = (entry.id, makeFooter(entry.id)) }
            footer.map { sequence.append(.init(view: $0.strip)) }
            identity.append(entry.id)
        } else {
            footer = nil
        }
        if found.isEmpty || sequence.isEmpty {
            empty.text.title.text = model.isSearching ? localized("No matching Plugins") : localized("No Plugin")
            sequence = [.init(view: empty)]
            identity = [empty.text.title.text]
        }
        // The same rows again keep their place, and the keyboard focus in it.
        if identity != shown {
            shown = identity
            rows.setRows(sequence)
        }
        rows.invalidatePrivacyLayout()
    }

    private func groupRow(_ group: PluginReachGroup) -> SettingsDisclosureRowButton {
        if let row = groupRows[group] { return row }
        let row = SettingsDisclosureRowButton(badge: SettingsGlyphBadgeView(group.icon), title: group.title)
        row.onPress = { [weak self] in self?.toggle(group) }
        groupRows[group] = row
        return row
    }

    private func makeFooter(_ id: PluginID) -> PrivacyFooterStrip {
        PrivacyFooterStrip([
            PrivacyFooterLink(localized("Plugin Settings")) { [weak self] in self?.privacy.showPluginSettings(id) },
            PrivacyFooterLink(localized("Remove Plugin"), destructive: true) { [weak self] in self?.removePlugin(id) }
        ])
    }

    /// For tests: a Plugin's row in an open group.
    func row(of plugin: PluginID, in group: PluginReachGroup) -> PluginReachRow? { pluginRows[.init(group: group, plugin: plugin)] }
    func row(of group: PluginReachGroup) -> SettingsDisclosureRowButton? { groupRows[group] }
}

/// One Plugin under a group: its icon, what it reaches and the switch.
final class PluginReachRow: SettingsControlRow {
    private let badge = PluginBadgeView(side: HostStyle.Settings.badgeSize)
    let toggle: GeneralSettingsToggle
    private let handler: Handler

    /// The switch is made before the row it reports to.
    private final class Handler { var onChange: (Bool) -> Void = { _ in } }

    init(name: String) {
        let handler = Handler()
        self.handler = handler
        toggle = GeneralSettingsToggle(label: name) { handler.onChange($0) }
        super.init(badge: badge, title: name, leading: SettingsControlRow.textIndent, controls: [toggle])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ reach: PluginReach, icon: MenuItemIcon?, onChange: @escaping (Bool) -> Void) {
        badge.update(icon)
        let detail = reach.detail()
        update(detail: detail, dot: reach.isPending ? HostStyle.Status.needsAttention : nil)
        toggle.isOn = reach.isOn
        toggle.setAccessibilityHelp(detail)
        handler.onChange = onChange
    }
}

/// The hairline between a group and its Plugins, from where its text starts.
final class IndentedDividerView: PrivacyLayoutView {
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
