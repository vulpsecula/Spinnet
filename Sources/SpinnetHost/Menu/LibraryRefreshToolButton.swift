import AppKit

final class LibraryRefreshToolButton: PluginLibraryToolButton {
    init(updates: PluginUpdatesModel) {
        super.init(icon: .arrowClockwise, label: localized("Check All for Updates"), size: HostStyle.Settings.Control.sm, action: updates.checkNow)
        update(updates)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ updates: PluginUpdatesModel) {
        spins = updates.isCheckingAll
        isEnabled = !updates.isCheckingAll && updates.canCheckAll
        toolTip = updates.canCheckAll ? title : localized("No installed Plugin declares an Update Source.")
        setAccessibilityHelp(toolTip)
    }
}
