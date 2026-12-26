import SpinnetCore

enum LibraryFilter: Hashable {
    case all
    case tag(PluginTag)

    func includes(_ preset: MenuItemPreset) -> Bool {
        switch self {
        case .all: return true
        case .tag(let tag): return preset.tags.contains(tag)
        }
    }

    var englishTitle: String {
        switch self {
        case .all: return "All" // Not localized: the catalog key `title` looks up
        case .tag(let tag): return tag.title
        }
    }

    var title: String { localized(key: englishTitle) }
}
