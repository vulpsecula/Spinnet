import Foundation
import SpinnetCore

/// State and dimensions shared by the Library and Marketplace.
enum PluginLibraryPresentation {
    enum Tab: Hashable { case library, marketplace }
    enum LibraryList: Hashable { case installed, updates }
    enum MarketplaceFilter: Hashable, CaseIterable { case all, notInstalled, installed }
    enum MarketplaceSort: Hashable { case newest, name }

    /// The panel's width beside the Menu stage.
    static let width: CGFloat = 452

    static func icon(for filter: LibraryFilter) -> PhosphorIcon? {
        guard case .tag(let tag) = filter else { return nil }
        switch tag {
        case .window: return .appWindow
        case .media: return .musicNotes
        case .apps: return .squaresFour
        case .text: return .textAa
        case .clipboard: return .clipboardText
        case .files: return .folderSimple
        case .browser: return .globe
        case .developer: return .code
        case .system: return .cpu
        @unknown default: return .puzzlePiece
        }
    }
}

extension PluginLibraryPresentation.MarketplaceFilter {
    var title: String {
        switch self {
        case .all: return localized("All")
        case .notInstalled: return localized("Not Installed")
        case .installed: return localized("Installed")
        }
    }

    var icon: PhosphorIcon? {
        switch self {
        case .all: return nil
        case .notInstalled: return .downloadSimple
        case .installed: return .checkCircle
        }
    }
}
