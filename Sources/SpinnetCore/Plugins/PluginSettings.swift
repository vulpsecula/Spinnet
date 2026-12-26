import Foundation

public extension PluginManifest {
    var hasSettings: Bool { !settingsFields.isEmpty }

    func resolvedSettings(stored: [String: JSONValue]) -> [String: JSONValue] {
        var values: [String: JSONValue] = [:]
        for field in settingsFields {
            guard let key = field.key else { continue }
            if let value = stored[key], field.acceptsMemberValue(value) {
                values[key] = value
            } else if let value = defaultSettings[key] {
                values[key] = value
            }
        }
        return values
    }

    func listSettingsAsRows(_ stored: [String: JSONValue]) -> [String: JSONValue]? {
        var settings = stored
        for field in settingsFields where field.kind == .list {
            guard let key = field.key, case .string(let text)? = stored[key],
                  let rows = field.listRows(fromText: text) else { continue }
            settings[key] = rows
        }
        return settings == stored ? nil : settings
    }

    func missingSettings(in values: [String: JSONValue], hasSecret: (String) -> Bool) -> [CommandConfigurationField] {
        settingsFields.filter { field in
            guard field.isUsed(by: values) else { return false }
            guard let key = field.key, let value = values[key], field.acceptsMemberValue(value) else { return true }
            switch (field.kind, value) {
            case (.credential, .string(let reference)): return !hasSecret(reference)
            case (_, .string(let text)): return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case (_, .array(let items)): return items.isEmpty
            default: return false
            }
        }
    }

    var overridableSettingsFields: [CommandConfigurationField] { settingsFields.filter(\.overridable) }

    func acceptsActionInput(_ input: JSONValue, for command: CommandDeclaration) -> Bool {
        guard hasSettings else { return command.acceptsConfigurationFieldsInput(input) }
        var members: [String: JSONValue]
        switch input {
        case .object(let values): members = values
        case .null: members = [:]
        default: return false
        }
        for field in overridableSettingsFields {
            guard let key = field.key, let value = members.removeValue(forKey: key) else { continue }
            guard field.acceptsMemberValue(value) else { return false }
        }
        if command.configurationFields.isEmpty {
            return members.isEmpty
        }
        return command.acceptsConfigurationFieldsInput(.object(members))
    }

    func effectiveInput(for command: CommandDeclaration, actionInput: JSONValue, settings: [String: JSONValue]) -> JSONValue {
        guard hasSettings else { return actionInput }
        var combined = settings
        if case .object(let members) = actionInput {
            let settingKeys = Set(settingsFields.compactMap(\.key))
            let overridable = Set(overridableSettingsFields.compactMap(\.key))
            for (key, value) in members where !settingKeys.contains(key) || overridable.contains(key) {
                combined[key] = value
            }
        }
        return .object(combined)
    }
}

public extension HTTPSEndpointConsent {
    init(manifest: PluginManifest, settings: [String: JSONValue], grantStore: PluginCapabilityGrantStore) {
        let inputs = Dictionary(uniqueKeysWithValues: manifest.commands.map {
            ($0.id, manifest.effectiveInput(for: $0, actionInput: .object([:]), settings: settings))
        })
        self.init(manifest: manifest, inputs: inputs, grantStore: grantStore)
    }
}

public final class PluginSettingsStore {
    public let fileURL: URL
    private var values: [String: [String: JSONValue]]
    private let lock = NSLock()

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                values = try JSONDecoder().decode([String: [String: JSONValue]].self, from: Data(contentsOf: fileURL))
            } catch {
                throw ConfigurationError.persistence("Plugin Settings could not be read: \(error.localizedDescription)")
            }
        } else {
            values = [:]
        }
    }

    public func values(for pluginID: PluginID) -> [String: JSONValue] {
        lock.withLock { values[pluginID.rawValue] ?? [:] }
    }

    public func hasValues(for pluginID: PluginID) -> Bool {
        lock.withLock { values[pluginID.rawValue] != nil }
    }

    public func pluginIDsWithValues() -> [PluginID] {
        lock.withLock { values.keys.map { PluginID($0) } }
    }

    public func setValues(_ newValues: [String: JSONValue], for pluginID: PluginID) throws {
        try restoreValues(newValues, for: pluginID)
    }

    public func restoreValues(_ newValues: [String: JSONValue]?, for pluginID: PluginID) throws {
        try lock.withLock {
            var updated = values
            updated[pluginID.rawValue] = newValues
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try encoder.encode(updated).write(to: fileURL, options: .atomic)
            } catch {
                throw ConfigurationError.persistence("Plugin Settings could not be saved: \(error.localizedDescription)")
            }
            values = updated
        }
    }
}

public enum PluginSettingsMigration {
    public struct Result {
        public let settings: [String: JSONValue]?
        public let configuration: HostConfiguration
    }

    public static func migrate(
        _ configuration: HostConfiguration,
        manifest: PluginManifest,
        storedSettings: [String: JSONValue]?
    ) throws -> Result? {
        guard manifest.hasSettings else { return nil }
        let settingKeys = Set(manifest.settingsFields.compactMap(\.key))
        let overridable = Set(manifest.overridableSettingsFields.compactMap(\.key))
        func settingMembers(_ action: ActionConfiguration) -> [String: JSONValue] {
            guard case .object(let members) = action.input else { return [:] }
            return members.filter { settingKeys.contains($0.key) }
        }

        let owned = configuration.actions.filter { $0.pluginID == manifest.id }
        var seeded: [String: JSONValue]?
        if storedSettings == nil {
            let byID = Dictionary(uniqueKeysWithValues: owned.map { ($0.id, $0) })
            let primary = configuration.menu.items.lazy.compactMap { byID[$0.primaryActionID] }.first ?? owned.first
            if let primary, !settingMembers(primary).isEmpty {
                seeded = manifest.resolvedSettings(stored: settingMembers(primary))
            }
        }
        let settings = seeded ?? manifest.resolvedSettings(stored: storedSettings ?? [:])

        var changed = false
        let actions = try configuration.actions.map { action -> ActionConfiguration in
            guard action.pluginID == manifest.id, case .object(let members) = action.input else { return action }
            let kept = members.filter { key, value in
                !settingKeys.contains(key) || (overridable.contains(key) && settings[key] != value)
            }
            guard kept != members else { return action }
            changed = true
            return try action.with(input: .object(kept))
        }
        guard changed || seeded != nil else { return nil }
        return Result(settings: seeded, configuration: try HostConfiguration(actions: actions, menu: configuration.menu))
    }
}

public extension ActionConfiguration {
    func withInput(_ input: JSONValue) throws -> ActionConfiguration {
        try with(input: input)
    }
}
