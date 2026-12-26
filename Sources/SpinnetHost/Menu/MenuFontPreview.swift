import AppKit

enum MenuFontPreview {
    @MainActor private static var titles: [String: NSAttributedString] = [:]

    private static func isSystem(_ family: String) -> Bool {
        family == MenuAppearanceConfiguration.MenuFont.system.rawValue
    }

    static func name(_ family: String) -> String { isSystem(family) ? localized(key: family) : family }

    @MainActor static func title(_ family: String) -> NSAttributedString {
        let name = name(family)
        if let title = titles[name] { return title }
        let font = isSystem(family)
            ? NSFont.systemFont(ofSize: 13)
            : NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 13) ?? .systemFont(ofSize: 13)
        let title = NSAttributedString(string: name, attributes: [.font: font])
        titles[name] = title
        return title
    }
}
