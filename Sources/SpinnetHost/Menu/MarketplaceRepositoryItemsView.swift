import AppKit

/// Populates the Marketplace options menu with the inline repository picker.
enum MarketplaceRepositoryItemsView {
    static func items(repositories: PluginRepositoryModel, addRepository: @escaping () -> Void) -> [NSMenuItem] {
        var items: [NSMenuItem] = repositories.repositories.map { source in
            let item = HostMenuItem(source.github) { repositories.select(source) }
            item.state = repositories.selectedSource.isSame(as: source) ? .on : .off
            item.isEnabled = !repositories.isInstalling
            return item
        }
        let add = HostMenuItem(localized("Add Repository…"), action: addRepository)
        add.isEnabled = !repositories.isInstalling
        let remove = HostMenuItem(localized("Remove Repository"), action: repositories.removeSelected)
        remove.isEnabled = repositories.canRemoveSelected
        items += [.separator(), add, remove]
        return items
    }
}
