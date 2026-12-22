import AppKit

final class MarketplaceRefreshToolButton: PluginLibraryToolButton {
    init(repositories: PluginRepositoryModel) {
        super.init(icon: .arrowClockwise, label: localized("Refresh Marketplace"), size: HostStyle.Settings.Control.sm, action: repositories.refresh)
        toolTip = title
        setAccessibilityHelp(toolTip)
        update(repositories)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ repositories: PluginRepositoryModel) {
        spins = repositories.listing == .loading
        isEnabled = !repositories.isInstalling && repositories.listing != .loading
    }
}
