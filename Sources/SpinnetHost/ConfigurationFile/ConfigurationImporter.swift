import Foundation
import SpinnetCore

/// A configuration that was read, checked and loaded in a folder of its own.
/// Nothing in use has changed yet; `ConfigurationReplacement` puts it in place.
struct StagedConfiguration {
    let exportedAt: Date
    let spinnetVersion: String
    /// By name. Those Spinnet cannot load are in `refusedPlugins`.
    let plugins: [PluginManifest]
    let refusedPlugins: [RefusedPlugin]
    /// What the import agrees to and this Mac has not agreed to yet.
    let access: [PluginInstallationReview]
    let startsClipboardCollection: Bool
    /// The credentials this Mac does not have.
    let credentialsToEnter: [(plugin: PluginManifest, titles: [String])]
    let slotCount: Int
    let overrideCount: Int
    let packageRoots: [PluginID: URL]
    let folder: URL

    func discard() { try? FileManager.default.removeItem(at: folder) }
}

struct ConfigurationImporter {
    let dataDirectory: URL
    let defaults: UserDefaults
    var hasSecret: (PluginID, String) -> Bool = { _, _ in false }

    private let files = FileManager.default

    init(dataDirectory: URL, defaults: UserDefaults, hasSecret: @escaping (PluginID, String) -> Bool = { _, _ in false }) {
        self.dataDirectory = dataDirectory
        self.defaults = defaults
        self.hasSecret = hasSecret
    }

    /// Reads a configuration file, or a folder one was unpacked into. Runs off
    /// the main thread and writes only its own folder.
    func stage(_ source: URL) throws -> StagedConfiguration {
        let workspace = ConfigurationReplacement.folder(in: dataDirectory)
        let unpacked = workspace.appendingPathComponent("Unpacked", isDirectory: true) // Not localized: a folder name
        let incoming = ConfigurationReplacement.incoming(in: dataDirectory)
        for folder in [unpacked, incoming] where files.fileExists(atPath: folder.path) { try files.removeItem(at: folder) }
        defer { try? files.removeItem(at: unpacked) }
        do {
            try files.createDirectory(at: workspace, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let manifest = try unpack(source, into: unpacked)
            try prepare(SavedDataFiles(directory: incoming), from: unpacked)
            return try load(SavedDataFiles(directory: incoming), manifest: manifest)
        } catch {
            try? files.removeItem(at: incoming)
            throw error
        }
    }

    private func unpack(_ source: URL, into folder: URL) throws -> ConfigurationFile.Manifest {
        let isFolder = (try source.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true
        if isFolder {
            _ = try ConfigurationFile.files(in: source)
            try files.copyItem(at: source, to: folder)
        } else {
            do {
                try ZipArchive.unpack(Data(contentsOf: source, options: .mappedIfSafe), into: folder, limits: ConfigurationFile.limits)
            } catch let refusal as ZipArchive.Refusal {
                throw ConfigurationFileError.damaged("\(refusal)")
            }
        }
        struct Format: Decodable { let format_version: Int }
        let file = folder.appendingPathComponent(ConfigurationFile.Name.manifest)
        let format = try read(file, Format.self).format_version
        guard format <= ConfigurationFile.formatVersion else { throw ConfigurationFileError.needsNewerSpinnet }
        guard format >= 1 else { throw ConfigurationFileError.damaged("Unknown format \(format)") } // Not localized: a log line
        let manifest = try read(file, ConfigurationFile.Manifest.self)
        // An unpacked folder is there to be edited.
        if !isFolder { try verify(manifest, in: folder) }
        return manifest
    }

    private func verify(_ manifest: ConfigurationFile.Manifest, in folder: URL) throws {
        let listed = manifest.files ?? [:]
        let present = Set(try ConfigurationFile.files(in: folder)).subtracting([ConfigurationFile.Name.manifest])
        guard present == Set(listed.keys) else {
            throw ConfigurationFileError.damaged("Its files are not the ones it lists") // Not localized: a log line
        }
        for (path, checksum) in listed
        where ConfigurationFile.checksum(of: try Data(contentsOf: folder.appendingPathComponent(path))) != checksum {
            throw ConfigurationFileError.damaged("\(path) fails its checksum") // Not localized: a log line
        }
    }

    private func read<Value: Decodable>(_ file: URL, _ type: Value.Type) throws -> Value {
        do { return try ConfigurationFile.decoder.decode(type, from: Data(contentsOf: file)) }
        catch { throw ConfigurationFileError.damaged("\(file.lastPathComponent): \(error)") }
    }

    /// Moves only what Spinnet knows, checked, into a data folder.
    private func prepare(_ incoming: SavedDataFiles, from unpacked: URL) throws {
        let source = SavedDataFiles(directory: unpacked)
        try files.createDirectory(at: incoming.directory, withIntermediateDirectories: true)
        for name in [SavedDataFiles.configuration, SavedDataFiles.pluginSettings, SavedDataFiles.consents,
                     ConfigurationFile.Name.preferences, ConfigurationFile.Name.clipboardHistory] where source.exists(name) {
            try files.moveItem(at: source.url(name), to: incoming.url(name))
        }
        if incoming.exists(ConfigurationFile.Name.preferences) {
            _ = try SavedPreferences.values(fromFile: Data(contentsOf: incoming.url(ConfigurationFile.Name.preferences)))
        }
        if incoming.exists(ConfigurationFile.Name.clipboardHistory) {
            let policy = try read(incoming.url(ConfigurationFile.Name.clipboardHistory), ConfigurationFile.ClipboardPolicy.self)
            do { try policy.settings.validate() } catch { throw ConfigurationFileError.damaged("\(error)") }
        }
        try preparePlugins(incoming, from: source)
        for folder in names(in: source.url(SavedDataFiles.pluginStorage)) where PluginStorage.isDigest(folder) {
            for name in names(in: source.url(SavedDataFiles.pluginStorage).appendingPathComponent(folder)) where PluginStorage.isDigest(name) {
                try move("\(SavedDataFiles.pluginStorage)/\(folder)/\(name)", from: source, to: incoming)
            }
        }
        for name in names(in: source.url(SavedDataFiles.icons)) where MenuItemOwnIcon.isPictureName(name) {
            try move("\(SavedDataFiles.icons)/\(name)", from: source, to: incoming)
        }
        if source.exists(ConfigurationFile.Name.iconTitles) {
            let pictures = MenuItemIconPictures(directory: incoming.url(SavedDataFiles.icons))
            for (name, title) in try read(source.url(ConfigurationFile.Name.iconTitles), [String: String].self) {
                pictures.setTitle(title, of: name)
            }
        }
    }

    private func preparePlugins(_ incoming: SavedDataFiles, from source: SavedDataFiles) throws {
        let index: [String: String]
        do { index = try source.installedIndex() } catch { throw ConfigurationFileError.damaged("\(error)") }
        guard Set(index.values).count == index.count else {
            throw ConfigurationFileError.damaged("Two Plugins share a package") // Not localized: a log line
        }
        for name in index.values {
            var isFolder: ObjCBool = false
            let package = source.pluginsDirectory.appendingPathComponent(name)
            guard SavedDataFiles.isPackageName(name), files.fileExists(atPath: package.path, isDirectory: &isFolder), isFolder.boolValue else {
                throw ConfigurationFileError.damaged("The Plugin package \(name) is missing") // Not localized: a log line
            }
            try move("\(SavedDataFiles.plugins)/\(name)", from: source, to: incoming)
        }
        for name in [SavedDataFiles.installedIndex, SavedDataFiles.pluginRecords]
        where files.fileExists(atPath: source.pluginsDirectory.appendingPathComponent(name).path) {
            try move("\(SavedDataFiles.plugins)/\(name)", from: source, to: incoming)
        }
    }

    private func names(in folder: URL) -> [String] { (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] }

    private func move(_ path: String, from source: SavedDataFiles, to target: SavedDataFiles) throws {
        let destination = target.url(path)
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: source.url(path), to: destination)
    }

    /// Reads the staged data the way a launch does, migrations included, so
    /// one that a launch could not read is refused here.
    private func load(_ incoming: SavedDataFiles, manifest: ConfigurationFile.Manifest) throws -> StagedConfiguration {
        let registry: PluginRegistry
        let grants: PluginCapabilityGrantStore
        let settings: PluginSettingsStore
        var slots: [MenuSlotConfiguration] = []
        do {
            (registry, grants) = try incoming.loadPlugins()
            settings = try PluginSettingsStore(fileURL: incoming.url(SavedDataFiles.pluginSettings))
            let store = HostConfigurationStore(fileURL: incoming.url(SavedDataFiles.configuration))
            if let stored = try store.load() {
                let migrated = try StoredDataMigration.migrate(stored, registry: registry, pluginSettings: settings)
                if migrated != stored { try store.save(migrated) }
                slots = migrated.menu.slots
            }
        } catch {
            throw ConfigurationFileError.damaged("\(error)")
        }
        let plugins = registry.manifests().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let agreed = try agreements(for: plugins, recorded: grants)
        try HostPluginFiles(dataDirectory: incoming.directory).saveConsents(agreed.allConsents)
        let policy = incoming.exists(ConfigurationFile.Name.clipboardHistory)
            ? try read(incoming.url(ConfigurationFile.Name.clipboardHistory), ConfigurationFile.ClipboardPolicy.self) : nil
        let collects = policy?.collecting == true
        var credentials: [(plugin: PluginManifest, titles: [String])] = []
        for manifest in plugins {
            let values = manifest.resolvedSettings(stored: settings.values(for: manifest.id))
            let missing = manifest.missingSettings(in: values) { hasSecret(manifest.id, $0) }.filter { $0.kind == .credential }
            if !missing.isEmpty { credentials.append((manifest, missing.map { $0.title ?? localized("Credential") })) }
        }
        var packageRoots: [PluginID: URL] = [:]
        for (id, name) in try incoming.installedIndex() {
            packageRoots[PluginID(id)] = incoming.pluginsDirectory.appendingPathComponent(name, isDirectory: true)
        }
        return StagedConfiguration(
            exportedAt: manifest.exportedAt, spinnetVersion: manifest.spinnetVersion, plugins: plugins,
            refusedPlugins: registry.refusedPlugins(),
            access: newAccess(of: plugins, agreed: agreed),
            startsClipboardCollection: collects && !defaults.bool(forKey: ClipboardHistorySettingsModel.Keys.collectionAsked),
            credentialsToEnter: credentials,
            slotCount: slots.count, overrideCount: slots.reduce(0) { $0 + $1.appOverrides.count },
            packageRoots: packageRoots,
            folder: incoming.directory
        )
    }

    /// Agrees anew to exactly what each Plugin asks for, when the file says
    /// the user agreed to all of it. A grant beyond that would silently cover
    /// a later update, and nobody would have seen it.
    private func agreements(for plugins: [PluginManifest], recorded: PluginCapabilityGrantStore) throws -> PluginCapabilityGrantStore {
        let agreed = PluginCapabilityGrantStore()
        for manifest in plugins where recorded.missing(in: manifest).isEmpty {
            agreed.agree(to: manifest)
            let hosts = recorded.addedHTTPSHosts(for: manifest)
            if !hosts.isEmpty { try agreed.addHTTPSHosts(hosts, for: manifest) }
        }
        return agreed
    }

    private func newAccess(of plugins: [PluginManifest], agreed: PluginCapabilityGrantStore) -> [PluginInstallationReview] {
        let here = PluginCapabilityGrantStore()
        let consents = HostPluginFiles(dataDirectory: dataDirectory).consentsFile
        for consent in (try? JSONDecoder().decode([PluginConsent].self, from: Data(contentsOf: consents))) ?? [] {
            here.restore(consent, for: consent.pluginID)
        }
        return plugins.compactMap { manifest in
            guard agreed.missing(in: manifest).isEmpty else { return nil }
            let access = here.missing(in: manifest)
            let known = here.addedHTTPSHosts(for: manifest)
            let hosts = agreed.addedHTTPSHosts(for: manifest).filter { !known.contains($0) }
            guard !access.isEmpty || !hosts.isEmpty else { return nil }
            return PluginInstallationReview(manifest: manifest, requestedAccess: access, addedHTTPSHosts: hosts)
        }
    }
}
