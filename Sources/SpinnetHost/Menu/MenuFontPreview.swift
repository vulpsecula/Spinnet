import AppKit

/// A Menu Font typeface as the Appearance page's list shows it: its name, set
/// in itself.
enum MenuFontPreview {
    /// Kept for the life of the process, so reopening the list does not create
    /// every font again.
    @MainActor private static var titles: [String: NSAttributedString] = [:]

    private static func isSystem(_ family: String) -> Bool {
        family == MenuAppearanceConfiguration.MenuFont.system.rawValue
    }

    /// The saved System value is shown in the interface language.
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
