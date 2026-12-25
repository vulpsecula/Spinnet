import Foundation
import SpinnetCore

/// A language the Host's own interface text can appear in. Plugin-supplied
/// text uses the translations supplied in its package.
enum InterfaceLanguage: String, CaseIterable, Identifiable {
    /// Follows the macOS language order.
    case system
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var id: String { rawValue }

    /// The localizations the String Catalog provides, development language
    /// first.
    static let localizations = [english.rawValue, simplifiedChinese.rawValue]

    /// Each language is named in itself, so it can be found whichever
    /// language the interface is in.
    var title: String {
        switch self {
        case .system: return localized("System")
        case .english: return "English" // Not localized: named in itself.
        case .simplifiedChinese: return "简体中文" // Not localized: named in itself.
        }
    }
}

/// Where Host-owned interface text comes from: `Localizable.xcstrings`,
/// looked up in the language this launch runs in.
enum HostLocalization {
    /// The language of this launch. It stays the development language until
    /// the Host applies the user's choice at launch, so tests read English
    /// unless they ask for another language.
    static var locale = Locale(identifier: InterfaceLanguage.english.rawValue)

    /// The packaged app carries the compiled catalog in its own resources,
    /// so AppKit also runs in the chosen language; `swift run` and tests use
    /// SwiftPM's resource bundle.
    static let bundleURL: URL = {
        if Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, // Not localized: a file name
                           localization: InterfaceLanguage.simplifiedChinese.rawValue) != nil {
            return Bundle.main.bundleURL
        }
        return Bundle.module.bundleURL
    }()

    /// Each language's own folder as a bundle. Foundation keeps the table of
    /// a bundle it is asked for by itself; asked for a locale of the whole
    /// bundle, it reads and parses the entire table again for every text.
    private static let languageBundles: [String: Bundle] = {
        guard let whole = Bundle(url: bundleURL) else { return [:] }
        return InterfaceLanguage.localizations.reduce(into: [:]) { bundles, language in
            bundles[language] = whole.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)) ?? whole
        }
    }()

    /// Runs this launch in the localization macOS resolves from the app's
    /// preferred languages, which General's language choice saves; without a
    /// choice they are the macOS language order.
    static func applyPreferredLanguage(from defaults: UserDefaults = .standard) {
        let preferences = defaults.stringArray(forKey: InterfaceLanguageModel.appleLanguagesKey)
        let preferred = Bundle.preferredLocalizations(from: InterfaceLanguage.localizations,
                                                      forPreferences: preferences).first
        locale = Locale(identifier: preferred ?? InterfaceLanguage.english.rawValue)
        PluginLanguage.preferences = preferences ?? [preferred ?? InterfaceLanguage.english.rawValue]
    }

    /// Runs `body` with Host text in `language`, then restores this launch's.
    static func withLanguage<T>(_ language: InterfaceLanguage, _ body: () throws -> T) rethrows -> T {
        let previous = locale
        locale = Locale(identifier: language == .system ? InterfaceLanguage.english.rawValue : language.rawValue)
        defer { locale = previous }
        return try body()
    }

    /// Joins whole sentences, each localized on its own: English separates
    /// them with a space, Chinese punctuation needs none.
    static func joiningSentences(_ sentences: [String]) -> String {
        sentences.joined(separator: locale.language.languageCode == .chinese ? "" : " ")
    }

    static func string(_ key: String.LocalizationValue) -> String {
        guard let bundle = languageBundles[locale.identifier] else {
            return String(localized: LocalizedStringResource(key, locale: locale, bundle: .atURL(bundleURL)))
        }
        let text = String(localized: key, bundle: bundle, locale: locale)
        guard isChinese, hasSpacedHan(text) else { return text }
        // Only the spaces beside a value are the catalog's; one inside a
        // value, such as a file name, stays.
        var options = AttributedString.LocalizationOptions()
        options.applyReplacementIndexAttribute = true
        let marked = AttributedString(localized: key, options: options, bundle: bundle, locale: locale)
        guard String(marked.characters) == text else { return text }
        let values = marked.runs[\.replacementIndex].compactMap { index, range in
            index.map { _ in NSRange(range, in: marked) }
        }
        return closingSpaces(in: text, beside: values)
    }

    /// The same for a format whose values are at hand.
    static func closingSpaces(in text: String, around values: [String]) -> String {
        guard isChinese, hasSpacedHan(text) else { return text }
        let characters = text as NSString
        var found: [NSRange] = []
        for value in values where !value.isEmpty {
            var rest = NSRange(location: 0, length: characters.length)
            while case let match = characters.range(of: value, range: rest), match.location != NSNotFound {
                found.append(match)
                rest = NSRange(location: NSMaxRange(match), length: characters.length - NSMaxRange(match))
            }
        }
        return closingSpaces(in: text, beside: found)
    }

    private static var isChinese: Bool { locale.language.languageCode == .chinese }

    private static func hasSpacedHan(_ text: String) -> Bool {
        let units = Array(text.utf16)
        return units.indices.dropFirst().dropLast().contains { index in
            units[index] == 0x20 && isHan(units[index - 1]) && isHan(units[index + 1])
        }
    }

    private static func isHan(_ unit: UInt16) -> Bool { UnicodeScalar(unit).map { Character($0).isHan } ?? false }

    /// The Chinese catalog writes a space on each side of a value, as
    /// Chinese is set apart from Latin letters and digits. Beside a value
    /// that is itself Chinese there is none.
    static func closingSpaces(in text: String, beside values: [NSRange]) -> String {
        let units = Array(text.utf16)
        var spaces: Set<Int> = []
        for value in values {
            for index in [value.location - 1, NSMaxRange(value)] where index > 0 && index < units.count - 1 {
                if units[index] == 0x20, isHan(units[index - 1]), isHan(units[index + 1]) { spaces.insert(index) }
            }
        }
        let result = NSMutableString(string: text)
        for space in spaces.sorted(by: >) { result.deleteCharacters(in: NSRange(location: space, length: 1)) }
        return result as String
    }
}

/// Host-owned interface text from the String Catalog. Never pass
/// Plugin-supplied text: a Plugin brings its own translations.
func localized(_ key: String.LocalizationValue) -> String {
    HostLocalization.string(key)
}

/// Host-owned text built outside the Host, such as a Host Confirmation: its
/// key from the String Catalog with each argument in place; verbatim text
/// is shown as it is.
func localized(_ text: HostText) -> String {
    guard !text.isVerbatim else { return text.key }
    let format = localized(key: text.key)
    guard !text.arguments.isEmpty else { return format }
    let arguments = text.arguments.map { localized($0) }
    let result = String(format: format, locale: HostLocalization.locale, arguments: arguments.map { $0 as NSString as CVarArg })
    return HostLocalization.closingSpaces(in: result, around: arguments)
}

/// Whole sentences built outside the Host, each localized on its own.
func localized(sentences: [HostText]) -> String {
    HostLocalization.joiningSentences(sentences.map { localized($0) })
}

/// Host-owned English text held in a value, such as a saved option or a
/// SpinnetCore title, looked up as its catalog key. Never pass
/// Plugin-supplied text.
func localized(key english: String) -> String {
    HostLocalization.string(String.LocalizationValue(english))
}
