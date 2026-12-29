import CryptoKit
import Foundation
import SpinnetCore

/// The file a configuration is exported to: a ZIP holding the saved data as
/// it is on disk, without what belongs to one Mac or is private to it. An
/// older file is older saved data, so the migrations of a launch read it.
enum ConfigurationFile {
    static let pathExtension = "spinnetconfig" // Not localized: a file extension
    static let formatVersion = 1
    static let limits = ZipArchive.Limits(entries: 50_000, unpackedBytes: 512 * 1024 * 1024)

    enum Name {
        static let manifest = "manifest.json" // Not localized: a file name
        static let preferences = "preferences.json" // Not localized: a file name
        static let clipboardHistory = "clipboard-history.json" // Not localized: a file name
        static let iconTitles = "icon-names.json" // Not localized: a file name
    }

    struct Manifest: Codable {
        var formatVersion = ConfigurationFile.formatVersion
        let spinnetVersion: String
        let exportedAt: Date
        /// Every other file's path and SHA-256.
        let files: [String: String]?

        enum CodingKeys: String, CodingKey {
            case formatVersion = "format_version"
            case spinnetVersion = "spinnet_version"
            case exportedAt = "exported_at"
            case files
        }
    }

    struct ClipboardPolicy: Codable, Equatable {
        let collecting: Bool
        let retentionDays: Int
        let excludedApplications: [String]

        enum CodingKeys: String, CodingKey {
            case collecting
            case retentionDays = "retention_days"
            case excludedApplications = "excluded_applications"
        }

        init(_ settings: ClipboardHistorySettings) {
            collecting = settings.enabled && !settings.paused
            retentionDays = settings.retentionDays
            excludedApplications = settings.excludedApplications.filter { !ClipboardHistoryStore.defaultExcludedApplications.contains($0) }
        }

        var settings: ClipboardHistorySettings {
            ClipboardHistorySettings(enabled: collecting, paused: false, retentionDays: retentionDays,
                                     excludedApplications: excludedApplications)
        }
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func checksum(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Every file below `folder` as its path there. Refuses a link or special
    /// file, which could name anything on this Mac.
    static func files(in folder: URL) throws -> [String] {
        var paths: [String] = []
        func visit(_ directory: URL, _ prefix: String) throws {
            let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
            for entry in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
                .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let values = try entry.resourceValues(forKeys: Set(keys))
                let path = prefix + entry.lastPathComponent
                if values.isSymbolicLink != true, values.isDirectory == true { try visit(entry, path + "/") }
                else if values.isSymbolicLink != true, values.isRegularFile == true { paths.append(path) }
                else { throw ConfigurationFileError.damaged("\(path) is a link or special file") } // Not localized: a log line
            }
        }
        try visit(folder, "")
        return paths
    }
}

enum ConfigurationFileError: Error, Equatable {
    /// What is wrong, for the log.
    case damaged(String)
    case needsNewerSpinnet
}

/// Where each part of the saved data is, in a data folder or a staged copy.
struct SavedDataFiles {
    let directory: URL

    static let configuration = "configuration.json" // Not localized: a file name
    static let pluginSettings = "PluginSettings.json" // Not localized: a file name
    static let consents = "plugin-access.json" // Not localized: a file name
    static let capabilityDecisions = "capability-grants.json" // Not localized: a file name
    static let plugins = "Plugins" // Not localized: a folder name
    static let pluginStorage = "PluginStorage" // Not localized: a folder name
    static let icons = "Menu Item Icons" // Not localized: a folder name
    static let clipboardHistory = "ClipboardHistory" // Not localized: a folder name

    static let installedIndex = "installed.json" // Not localized: a file name
    static let pluginRecords = "plugin-records.json" // Not localized: a file name

    /// What an import replaces as whole files and folders.
    static let replaced = [configuration, pluginSettings, consents, capabilityDecisions, plugins, pluginStorage, icons]

    func url(_ name: String) -> URL { directory.appendingPathComponent(name) }
    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }
    var pluginsDirectory: URL { url(Self.plugins) }
    var clipboardHistoryFile: URL { url(Self.clipboardHistory).appendingPathComponent("history.json") } // Not localized: a file name

    func installedIndex() throws -> [String: String] {
        let file = pluginsDirectory.appendingPathComponent(Self.installedIndex)
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
    }

    static func isPackageName(_ name: String) -> Bool {
        name == URL(fileURLWithPath: name).lastPathComponent && name.hasSuffix(".spinnetplugin") && !name.hasPrefix(".")
    }

    /// The Plugins installed here and what the user agreed to for them, as a
    /// launch reads them. Changes nothing on disk.
    func loadPlugins() throws -> (registry: PluginRegistry, grants: PluginCapabilityGrantStore) {
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        let files = HostPluginFiles(dataDirectory: directory)
        try files.installationStore(registry: registry, grants: grants, forgetHostPreferences: { _ in }).registerInstalledPlugins()
        try files.restoreConsents(into: grants, for: registry)
        return (registry, grants)
    }
}
