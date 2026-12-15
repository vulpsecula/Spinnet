import Foundation

enum PluginLibraryPresentation {
    enum Tab: Hashable { case library, marketplace }
    enum MarketplaceFilter: Hashable, CaseIterable { case all, notInstalled, installed }
    enum MarketplaceSort: Hashable { case newest, name }
}

extension PluginLibraryPresentation.MarketplaceFilter {
    var title: String {
        switch self {
        case .all: return localized("All Plugins")
        case .notInstalled: return localized("Not Installed")
        case .installed: return localized("Installed")
        }
    }
}
