import Foundation

public enum PluginLanguage {
    /// The Host sets this once at launch. Tests and other clients default to English.
    public static var preferences: [String] = ["en"]

    public static func best(among tags: [String], for preferences: [String]) -> String {
        Bundle.preferredLocalizations(from: ["en"] + tags.sorted(), forPreferences: preferences).first ?? "en"
    }
}

enum PluginLocalization {
    static func load(in root: URL, manifest: PluginManifest) throws -> [String: [String: String]] {
        let manager = FileManager.default
        let directory = root.appendingPathComponent("localizations")
        do {
            // Listing the package also detects a dangling symbolic link.
            guard try manager.contentsOfDirectory(atPath: root.path).contains("localizations") else { return [:] }
            guard try manager.attributesOfItem(atPath: directory.path)[.type] as? FileAttributeType == .typeDirectory else {
                throw ConfigurationError.invalidManifest("localizations must be a real directory")
            }
            let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent != ".DS_Store" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard files.count <= 32 else {
                throw ConfigurationError.invalidManifest("localizations contains more than 32 files")
            }
            var tables: [String: [String: String]] = [:]
            for file in files {
                let name = "localizations/" + file.lastPathComponent
                do {
                    let tag = file.deletingPathExtension().lastPathComponent
                    guard file.pathExtension == "json", isCanonicalTag(tag) else {
                        throw ConfigurationError.invalidManifest("Expected a canonical BCP 47 language tag with .json extension")
                    }
                    let language = Locale(identifier: tag).language
                    guard language.languageCode != .english || language.region != nil else {
                        throw ConfigurationError.invalidManifest("English without a region is the source language")
                    }
                    let attributes = try manager.attributesOfItem(atPath: file.path)
                    guard attributes[.type] as? FileAttributeType == .typeRegular else {
                        throw ConfigurationError.invalidManifest("Expected a regular file")
                    }
                    guard let size = attributes[.size] as? NSNumber, size.intValue <= 256 * 1024 else {
                        throw ConfigurationError.invalidManifest("File exceeds 256 KiB")
                    }
                    let data = try Data(contentsOf: file)
                    guard data.count <= 256 * 1024 else {
                        throw ConfigurationError.invalidManifest("File exceeds 256 KiB")
                    }
                    let strings = try table(from: data)
                    _ = try manifest.localized(by: strings)
                    tables[tag] = strings
                } catch ConfigurationError.invalidManifest(let reason) {
                    throw ConfigurationError.invalidManifest("\(name): \(reason)")
                } catch {
                    throw ConfigurationError.invalidManifest("\(name): \(error.localizedDescription)")
                }
            }
            return tables
        } catch let error as ConfigurationError {
            throw error
        } catch {
            throw ConfigurationError.invalidManifest("localizations: \(error.localizedDescription)")
        }
    }

    private static func isCanonicalTag(_ tag: String) -> Bool {
        let pattern = #"^(?:[a-z]{2,3}(?:-[a-z]{3}){0,3}|[a-z]{4}|[a-z]{5,8})(?:-[A-Z][a-z]{3})?(?:-(?:[A-Z]{2}|[0-9]{3}))?(?:-(?:[a-z0-9]{5,8}|[0-9][a-z0-9]{3}))*(?:-[0-9a-wy-z](?:-[a-z0-9]{2,8})+)*(?:-x(?:-[a-z0-9]{1,8})+)?$"#
        return tag.range(of: pattern, options: .regularExpression) != nil
            && Locale(identifier: tag).identifier(.bcp47) == tag
    }

    private static func table(from data: Data) throws -> [String: String] {
        guard let text = String(data: data, encoding: .utf8), !text.contains("\0"),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ConfigurationError.invalidManifest("Expected a flat UTF-8 JSON object")
        }
        guard object.count <= 2000 else {
            throw ConfigurationError.invalidManifest("Object contains more than 2000 entries")
        }
        let tokens = try NSRegularExpression(pattern: #"\{[A-Za-z_][A-Za-z0-9_]*\}"#)
        func placeholders(in text: String) -> Set<String> {
            let source = text as NSString
            return Set(tokens.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
                source.substring(with: $0.range)
            })
        }
        var strings: [String: String] = [:]
        for (key, value) in object {
            guard let value = value as? String else {
                throw ConfigurationError.invalidManifest("Entry \(key.debugDescription) must be a string")
            }
            guard [key, value].allSatisfy({
                (1...4096).contains($0.unicodeScalars.count) && !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) else {
                throw ConfigurationError.invalidManifest("Entry \(key.debugDescription) needs a non-blank key and value of 1...4096 characters")
            }
            guard placeholders(in: key) == placeholders(in: value) else {
                throw ConfigurationError.invalidManifest("Entry \(key.debugDescription) changes its placeholders")
            }
            strings[key] = value
        }
        return strings
    }
}

public extension PluginManifest {
    func localized(by strings: [String: String]) throws -> PluginManifest {
        func text(_ source: String) -> String { strings[source] ?? source }
        func field(_ source: CommandConfigurationField) -> CommandConfigurationField {
            CommandConfigurationField(kind: source.kind, title: source.title.map(text),
                placeholder: source.placeholder.map(text), choices: source.choices,
                choiceTitles: source.choiceTitles.map(text), key: source.key, usedWhen: source.usedWhen,
                overridable: source.overridable, group: source.group.map(text),
                columns: source.columns.map { column in
                    ListFieldColumn(key: column.key, kind: column.kind, title: column.title.map(text),
                        placeholder: column.placeholder.map(text), unique: column.unique, maxLength: column.maxLength)
                }, maxRows: source.maxRows)
        }
        return try PluginManifest(protocolVersion: protocolVersion, hostCompatibility: hostCompatibility,
            appScripts: appScripts, externalAppConnections: externalAppConnections, id: id, name: text(name),
            explanation: explanation.map(text), version: version, icon: icon, tags: tags, capabilities: capabilities,
            capabilityPurposes: capabilityPurposes.mapValues(text), capabilityScopes: capabilityScopes, commands: commands.map { command in
                CommandDeclaration(id: command.id, title: text(command.title), execution: command.execution,
                    isConfigurable: command.isConfigurable, hostCommand: command.hostCommand, script: command.script,
                    configurationField: command.configurationField.map(field), explanation: command.explanation.map(text),
                    configurationFields: command.configurationFields.map(field), deepLinkTemplate: command.deepLinkTemplate,
                    hostServiceID: command.hostServiceID, fixedInput: command.fixedInput, icon: command.icon)
            }, preset: preset, settingsFields: settingsFields.map(field), defaultSettings: defaultSettings,
            migrations: migrations, updateSource: updateSource)
    }
}
