import Foundation

/// General's language choice: System, English or 简体中文, applied when
/// Spinnet relaunches.
enum InterfaceLanguageRow {
    static func accessibleNames(for language: InterfaceLanguageModel) -> [String] {
        var names = [localized("Language")]
        if language.offersRelaunch {
            names.append(localized("Relaunch"))
        } else if language.needsRelaunch {
            names.append(quitNote)
        }
        return names
    }

    static var quitNote: String {
        localized("Quit and open Spinnet again to use the new language.")
    }

    static func selectedTitle(_ choice: InterfaceLanguage) -> String {
        // System names the language it resolves to.
        guard choice == .system else { return choice.title }
        let resolved = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
            ? InterfaceLanguage.simplifiedChinese : .english
        return localized("System (\(resolved.title))")
    }
}
