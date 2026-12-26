import Foundation

enum InterfaceLanguageRow {

    static var quitNote: String {
        localized("Quit and open Spinnet again to use the new language.")
    }

    static func selectedTitle(_ choice: InterfaceLanguage) -> String {
        guard choice == .system else { return choice.title }
        let resolved = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
            ? InterfaceLanguage.simplifiedChinese : .english
        return localized("System (\(resolved.title))")
    }
}
