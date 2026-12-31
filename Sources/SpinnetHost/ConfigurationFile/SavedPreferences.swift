import Foundation
import SpinnetCore

/// The preferences an exported configuration carries. Each key Spinnet saves
/// is in `travelling` or `staysOnThisMac`; `SavedPreferencesTests` fails for
/// one in neither.
struct SavedPreferences {
    enum Kind {
        case bool, number, string, strings
        case json

        func fileValue(of saved: Any) -> Any? {
            switch self {
            case .json:
                return (saved as? Data).flatMap { try? JSONSerialization.jsonObject(with: $0, options: .fragmentsAllowed) }
            default: return accepts(saved) ? saved : nil
            }
        }

        func savedValue(of value: Any) -> Any? {
            switch self {
            case .json:
                guard value is [String: Any] || value is [Any] else { return nil }
                return try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys)
            default: return accepts(value) ? value : nil
            }
        }

        private func accepts(_ value: Any) -> Bool {
            let isBoolean = CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
            switch self {
            case .bool: return isBoolean
            case .number: return value is NSNumber && !isBoolean
            case .string: return value is String
            case .strings: return value is [String]
            case .json: return false
            }
        }
    }

    static let travelling: [String: Kind] = [
        MenuAppearanceConfiguration.themeDefaultsKey: .string,
        MenuAppearanceConfiguration.menuSizeDefaultsKey: .string,
        MenuAppearanceConfiguration.hubSizeDefaultsKey: .number,
        MenuAppearanceConfiguration.menuSizeScaleDefaultsKey: .number,
        MenuAppearanceConfiguration.menuItemNamesDefaultsKey: .string,
        MenuAppearanceConfiguration.fontDefaultsKey: .string,
        MenuAppearanceConfiguration.fontWeightDefaultsKey: .string,
        MenuAppearanceConfiguration.fontSizeDefaultsKey: .string,
        HostStyle.reduceMotionDefaultsKey: .bool,
        HostTextScale.defaultsKey: .number,
        MenuTriggerModel.enabledKey: .bool,
        MenuTriggerConfiguration.Keys.mouseButton: .number,
        MenuTriggerConfiguration.Keys.mouseClickDragEnabled: .bool,
        MenuTriggerConfiguration.Keys.mouseOpeningDelay: .number,
        MenuTriggerConfiguration.Keys.keyboardShortcut: .json,
        MenuTriggerConfiguration.Keys.keyboardOpeningDelay: .number,
        MenuTriggerConfiguration.Keys.alternateActionMode: .string,
        MenuTriggerConfiguration.Keys.trackpadTrigger: .string,
        MenuTriggerConfiguration.Keys.trackpadClickDragEnabled: .bool,
        MenuTriggerConfiguration.Keys.trackpadOpeningDelay: .number,
        MenuTriggerConfiguration.Keys.legacyClickDragEnabled: .bool,
        MenuTriggerConfiguration.Keys.legacyOpeningDelay: .number,
        InterfaceLanguageModel.choiceKey: .string,
        SettingsWindowModel.showsStatusItemKey: .bool,
        SettingsWindowModel.endedTaskRetentionKey: .string,
        ScreenshotSettings.defaultsKey: .json,
        SpinnetUpdatesModel.receivesBetasKey: .bool,
        "SUEnableAutomaticChecks": .bool, // Not localized: Sparkle's saved key
        "SUAutomaticallyUpdate": .bool, // Not localized: Sparkle's saved key
        PluginUpdatesModel.checksAutomaticallyKey: .bool,
        PluginUpdatesModel.showsUpdateSummaryKey: .bool,
        PluginRepositoryModel.repositoriesKey: .strings,
        PluginViewPins.defaultsKey: .json,
        AppCatalog.chosenKey: .strings,
        WelcomeGuideModel.finishedKey: .bool
    ]

    static let clipboardKeys = [
        ClipboardHistorySettingsModel.Keys.collectionEnabled,
        ClipboardHistorySettingsModel.Keys.collectionAsked,
        ClipboardHistorySettingsModel.Keys.retention
    ]

    /// Activation, what macOS was asked, moments and results of checks, and
    /// what a relaunch left to continue. The Clipboard History settings travel
    /// with its file.
    static let staysOnThisMac: Set<String> = Set(clipboardKeys + [
        KeychainActivationStore.trialStartDefaultsKey,
        ActivationModel.lastReminderKey,
        PrivacyPermissionsModel.Keys.screenRecordingRequested,
        PrivacyPermissionsModel.Keys.accessibilityRequested,
        InterfaceLanguageModel.appleLanguagesKey,
        MenuAppearanceConfiguration.retiredAccentDefaultsKey,
        PluginUpdatesModel.historyKey,
        PluginUpdatesModel.unshownUpdatesKey,
        PluginUpdatesModel.lastCheckKey,
        SpinnetUpdatesModel.availableVersionKey,
        SpinnetUpdatesModel.availableBuildKey,
        SettingsWindowModel.relaunchPageKey,
        WelcomeGuideModel.resumeStepKey
    ])

    let defaults: UserDefaults

    func fileContents(homeDirectory: URL) throws -> Data {
        var values: [String: Any] = [:]
        for (key, kind) in Self.travelling {
            values[key] = defaults.object(forKey: key).flatMap(kind.fileValue)
        }
        if values[ScreenshotSettings.defaultsKey] != nil {
            var screenshots = ScreenshotSettings(defaults: defaults)
            screenshots.saveFolder = Self.abbreviated(screenshots.saveFolder, home: homeDirectory.path)
            values[ScreenshotSettings.defaultsKey] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(screenshots))
        }
        return try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private static func abbreviated(_ path: String, home: String) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func values(fromFile data: Data) throws -> [String: Any] {
        guard let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ConfigurationFileError.damaged("The preferences cannot be read") // Not localized: a log line
        }
        return try travelling.reduce(into: [:]) { result, entry in
            guard let value = values[entry.key] else { return }
            guard let saved = entry.value.savedValue(of: value) else {
                throw ConfigurationFileError.damaged("The preference \(entry.key) has the wrong type") // Not localized: a log line
            }
            result[entry.key] = saved
        }
    }

    func snapshot() throws -> Data {
        let keys = Array(Self.travelling.keys) + Self.clipboardKeys
        let values = keys.reduce(into: [String: Any]()) { $0[$1] = defaults.object(forKey: $1) }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }

    func restore(_ snapshot: Data) throws {
        let values = try Self.values(inSnapshot: snapshot)
        replace(Array(Self.travelling.keys) + Self.clipboardKeys, with: values)
    }

    func replaceTravelling(with values: [String: Any]) {
        replace(Array(Self.travelling.keys), with: values)
    }

    private func replace(_ keys: [String], with values: [String: Any]) {
        for key in keys {
            if let value = values[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        tellMacOSLanguage(in: values)
    }

    func tellMacOSLanguage(in values: [String: Any]) {
        let choice = (values[InterfaceLanguageModel.choiceKey] as? String).flatMap(InterfaceLanguage.init(rawValue:)) ?? .system
        InterfaceLanguageModel.tellMacOS(choice, in: defaults)
    }

    func tellMacOSSavedLanguage() {
        tellMacOSLanguage(in: defaults.object(forKey: InterfaceLanguageModel.choiceKey).map { [InterfaceLanguageModel.choiceKey: $0] } ?? [:])
    }

    static func values(inSnapshot snapshot: Data) throws -> [String: Any] {
        try PropertyListSerialization.propertyList(from: snapshot, format: nil) as? [String: Any] ?? [:]
    }
}
