import AppKit

/// The repository picker's menu: the repositories, and adding or removing one.
enum MarketplaceRepositoryItemsView {
    static func items(repositories: PluginRepositoryModel, addRepository: @escaping () -> Void) -> [NSMenuItem] {
        var items: [NSMenuItem] = repositories.repositories.map { source in
            let item = HostMenuItem(source.github) { repositories.select(source) }
            item.state = repositories.selectedSource.isSame(as: source) ? .on : .off
            item.isEnabled = !repositories.isInstalling
            return item
        }
        let add = HostMenuItem(localized("Add Repository"), icon: .plus, action: addRepository)
        add.isEnabled = !repositories.isInstalling
        let remove = HostMenuItem(localized("Remove Repository"), icon: .trash2, action: repositories.removeSelected)
        remove.isEnabled = repositories.canRemoveSelected
        items += [.separator(), add, remove]
        return items
    }
}
