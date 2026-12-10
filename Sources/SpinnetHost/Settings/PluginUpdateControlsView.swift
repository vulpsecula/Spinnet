import AppKit
import SpinnetCore

final class PluginUpdateControlsView: PluginLibraryLayout {
    private let updates: PluginUpdatesModel
    private let pluginID: PluginID
    private let pluginName: String
    private var line: PluginLibraryLine?

    init(updates: PluginUpdatesModel, pluginID: PluginID, pluginName: String) {
        self.updates = updates
        self.pluginID = pluginID
        self.pluginName = pluginName
        super.init()
        observe(updates)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        line?.removeFromSuperview()
        line = nil
        defer { invalidateIntrinsicContentSize(); needsLayout = true }
        guard updates.offersUpdates(for: pluginID) else { return }
        let status = updates.status(for: pluginID)
        var controls: [NSView]
        switch status {
        case .checking:
            controls = [PluginLibraryProgressIndicator(),
                        HostLabel.librarySystem(localized("Checking for update…"), size: 10, color: .secondaryLabelColor)]
        case .available:
            let version = updates.availableVersion(for: pluginID) ?? ""
            controls = [GeneralSettingsButton(title: localized("Update to \(version)"),
                                              label: localized("Update \(pluginName) to \(version)"), size: .small) { [updates, pluginID] in
                updates.reviewUpdate(for: pluginID)
            }]
        default:
            controls = [GeneralSettingsButton(title: localized("Check for Update"),
                                              label: localized("Check for Update: \(pluginName)"), size: .small) { [updates, pluginID] in
                updates.checkForUpdate(pluginID)
            }]
        }
        if status != .checking, let message = updates.message(for: pluginID) {
            let label = HostLabel.librarySystem(message, size: 10, color: status == .failed || status == .refused ? .systemOrange : .secondaryLabelColor)
            label.lineLimit = 2
            label.toolTip = message
            label.setAccessibilityHelp(message)
            controls.append(label)
        }
        let content = PluginLibraryLine(controls, spacing: 8, flexible: controls.count > 1 ? 1 : nil)
        line = content
        addSubview(content)
    }

    override func measure(width: CGFloat) -> NSSize { line?.measure(width: width) ?? .zero }
    override func placeContent() { line?.frame = bounds }

    static func menuItems(_ updates: PluginUpdatesModel) -> [NSMenuItem] {
        let summary = HostMenuItem(localized("Show a summary after updating Plugins")) { updates.showsUpdateSummary.toggle() }
        summary.state = updates.showsUpdateSummary ? .on : .off
        guard !updates.history.isEmpty else { return [summary] }
        let recent = NSMenuItem(title: localized("Recent Plugin Updates"), action: nil, keyEquivalent: "")
        let history = NSMenu()
        for record in updates.history {
            history.addItem(NSMenuItem(title: PluginUpdateHistoryRow.title(of: record), action: nil, keyEquivalent: ""))
        }
        recent.submenu = history
        return [summary, recent]
    }
}
