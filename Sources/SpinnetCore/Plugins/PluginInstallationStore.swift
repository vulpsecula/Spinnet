import Foundation

/// What installing a package would do, worked out before anything is copied
/// so the user can agree to it first.
public struct PluginInstallationReview: Equatable, Sendable {
    /// The Plugin the install registers.
    public let manifest: PluginManifest
    /// The Capabilities it declares that the user has not agreed to, or not
    /// with this reach. It is installed only with their agreement to these.
    public let requestedAccess: [PluginCapability]
    /// Hosts the user had added, which it may contact with those it declares.
    public let addedHTTPSHosts: [String]
    public let prerequisites: [PluginPrerequisite]

    public init(manifest: PluginManifest, requestedAccess: [PluginCapability], addedHTTPSHosts: [String] = [],
                prerequisites: [PluginPrerequisite] = []) {
        self.manifest = manifest
        self.requestedAccess = requestedAccess
        self.addedHTTPSHosts = addedHTTPSHosts
        self.prerequisites = prerequisites
    }
}

/// What a Plugin was before it was removed or its data was cleared, kept
/// aside while Undo is on offer. The copies live in the Plugins folder until
/// `discard` or the next launch.
public struct PluginUndo {
    public let pluginID: PluginID
    fileprivate let folder: URL
    /// The installed copy's name, for a removal.
    fileprivate let packageName: String?
    /// Whether that copy was there to keep. A Refused Plugin's may be gone.
    fileprivate let hadPackage: Bool
    fileprivate let record: Data?
    fileprivate let consent: PluginConsent?
    fileprivate let hadStorage: Bool
    fileprivate let settings: [String: JSONValue]?
    fileprivate let secrets: [String: String]
    fileprivate let restoreHostPreferences: () -> Void
}

/// Owns installed package copies and an atomic index. Every Plugin, whoever
/// publishes it, is installed, updated and removed here the same way: only
/// with the user's agreement to everything it declares, and without starting
/// a helper. Old copies remain available if writing fails.
///
/// It also records installation sources and retained data, while preserving
/// the original installed index format for older Hosts.
public final class PluginInstallationStore {
    private let directory: URL
    private let registry: PluginRegistry
    private let grants: PluginCapabilityGrantStore
    private let persistGrants: () throws -> Void
    private let storage: PluginStorage?
    private let settings: PluginSettingsStore?
    private let credentials: PluginCredentialStore?
    private let forgetHostPreferences: (PluginID) -> Void
    private let rememberHostPreferences: (PluginID) -> () -> Void

    /// `forgetHostPreferences` forgets what the Host remembers of a Plugin
    /// outside its Plugin Storage and what the user agreed to, such as its Pin.
    /// `rememberHostPreferences` returns what puts them back.
    public init(directory: URL, registry: PluginRegistry, grants: PluginCapabilityGrantStore,
                persistGrants: @escaping () throws -> Void, storage: PluginStorage? = nil,
                settings: PluginSettingsStore? = nil, credentials: PluginCredentialStore? = nil,
                forgetHostPreferences: @escaping (PluginID) -> Void = { _ in },
                rememberHostPreferences: @escaping (PluginID) -> () -> Void = { _ in {} }) {
        self.directory = directory
        self.registry = registry
        self.grants = grants
        self.persistGrants = persistGrants
        self.storage = storage
        self.settings = settings
        self.credentials = credentials
        self.forgetHostPreferences = forgetHostPreferences
        self.rememberHostPreferences = rememberHostPreferences
    }

    private var indexURL: URL { directory.appendingPathComponent("installed.json") }
    private var recordsURL: URL { directory.appendingPathComponent("plugin-records.json") }
    private struct Record: Codable {
        var name: String
        var source: PluginInstallationSource
        /// Source is valid only for this indexed package copy.
        var packageName: String?
        /// Data was deliberately kept for a subsequent install.
        var retainedData: Bool
    }
    private var cachedIndex: [String: String]?
    private var cachedRecords: [String: Record]?

    private func readIndex() throws -> [String: String] {
        if let cachedIndex { return cachedIndex }
        let result = FileManager.default.fileExists(atPath: indexURL.path)
            ? try JSONDecoder().decode([String: String].self, from: Data(contentsOf: indexURL)) : [:]
        cachedIndex = result
        return result
    }

    private func writeIndex(_ index: [String: String]) throws {
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
        cachedIndex = index
    }

    private func readRecords() throws -> [String: Record] {
        if let cachedRecords { return cachedRecords }
        let records = FileManager.default.fileExists(atPath: recordsURL.path)
            ? try JSONDecoder().decode([String: Record].self, from: Data(contentsOf: recordsURL)) : [:]
        cachedRecords = records
        return records
    }

    private func writeRecords(_ records: [String: Record]) throws {
        if records.isEmpty {
            if FileManager.default.fileExists(atPath: recordsURL.path) { try FileManager.default.removeItem(at: recordsURL) }
        } else {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: recordsURL, options: .atomic)
        }
        cachedRecords = records
    }

    /// Legacy installed indexes did not record provenance; an Update Source
    /// in a manifest is not evidence of how a package was installed.
    public func installationSource(for pluginID: PluginID) -> PluginInstallationSource {
        guard let index = try? readIndex(), let name = index[pluginID.rawValue],
              let record = try? readRecords()[pluginID.rawValue], record.packageName == name else { return .unknown }
        return record.source
    }

    public func retainedPluginData() throws -> [RetainedPluginData] {
        // Read atomic snapshots without touching the Host's cached index: the
        // Privacy page can enumerate old settings and Keychain attributes off
        // the main thread while the running Host owns the installation store.
        func snapshot<T: Decodable>(_ type: T.Type, at url: URL, empty: T) throws -> T {
            do { return try JSONDecoder().decode(type, from: Data(contentsOf: url)) }
            catch CocoaError.fileReadNoSuchFile { return empty }
        }
        let index = try snapshot([String: String].self, at: indexURL, empty: [:])
        let records = try snapshot([String: Record].self, at: recordsURL, empty: [:])
        var retained = records.compactMap { id, record -> RetainedPluginData? in
            guard record.retainedData, index[id] == nil else { return nil }
            return RetainedPluginData(id: PluginID(id), name: record.name, source: record.source)
        }
        let known = Set(retained.map(\.id))
        let historical = Set(settings?.pluginIDsWithValues() ?? []).union(try credentials?.pluginIDsWithSecrets() ?? [])
        retained += historical.filter { index[$0.rawValue] == nil && !known.contains($0) }
            .map { RetainedPluginData(id: $0, name: $0.rawValue, source: .unknown) }
        return retained.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Removes a Plugin the user no longer wants. Menu Items that referenced it
    /// are left alone: they report the same unavailability as a disabled
    /// Plugin, so nothing the user arranged is discarded by a removal. The
    /// user can retain Plugin Settings, Plugin Storage and credentials; what
    /// they agreed to and Host preferences such as its Pin are always forgotten.
    ///
    /// The durable record is written before the Plugin leaves the registry, so
    /// a crash in between leaves the removal done rather than half done.
    public func uninstall(_ pluginID: PluginID, keepingData: Bool = false) throws {
        let package = registry.package(for: pluginID)
        // A Refused Plugin has no package registered, but is removed the same
        // way, from what is on disk.
        let refused = registry.refusedPlugin(pluginID)
        guard package != nil || refused != nil else { return }
        let previousRecords = try readRecords()
        var records = previousRecords
        let name = package?.manifest.name ?? refused?.name ?? pluginID.rawValue
        records[pluginID.rawValue] = Record(name: name, source: installationSource(for: pluginID),
                                            packageName: nil, retainedData: true)
        // Keep an entry until all requested cleanup has completed, so a
        // partial failure remains visible and retryable.
        try writeRecords(records)
        do {
            try discardInstalledCopy(of: pluginID)
        } catch {
            try? writeRecords(previousRecords)
            throw error
        }
        registry.unregister(pluginID)
        storage?.invalidatePendingRequests(for: pluginID)
        grants.removeConsent(for: pluginID)
        try persistGrants()
        // Clearing the data forgets the Host's preferences for it too.
        if keepingData { forgetHostPreferences(pluginID) } else { try clearPluginData(pluginID) }
    }

    /// Clears the Plugin's own data, settings and credentials, and the hosts
    /// the user added in those settings. Its package and Menu Items stay, and
    /// so does what the user agreed to: an installed Plugin has all of it.
    /// Running work ends, so a helper cannot keep using what was cleared.
    public func clearPluginData(_ pluginID: PluginID) throws {
        let enabled = registry.package(for: pluginID) != nil && registry.isEnabled(for: pluginID)
        if enabled { try registry.setEnabled(false, for: pluginID) }
        defer { if enabled { try? registry.setEnabled(true, for: pluginID) } }
        storage?.invalidatePendingRequests(for: pluginID)
        try grants.removeAddedHTTPSHosts(for: pluginID)
        try persistGrants()
        try storage?.clear(pluginID)
        try settings?.restoreValues(nil, for: pluginID)
        try credentials?.removeAllSecrets(for: pluginID)
        forgetHostPreferences(pluginID)
        if try readIndex()[pluginID.rawValue] == nil {
            var records = try readRecords()
            records.removeValue(forKey: pluginID.rawValue)
            try writeRecords(records)
        }
    }

    // MARK: Undo

    private var undoDirectory: URL { directory.appendingPathComponent("Undo", isDirectory: true) }

    /// `uninstall` with everything it takes away kept aside for `undo`.
    public func uninstallKeepingUndo(_ pluginID: PluginID, keepingData: Bool) throws -> PluginUndo {
        try keepingUndo(pluginID, withPackage: true) { try uninstall(pluginID, keepingData: keepingData) }
    }

    /// `clearPluginData` with everything it clears kept aside for `undo`.
    public func clearPluginDataKeepingUndo(_ pluginID: PluginID) throws -> PluginUndo {
        try keepingUndo(pluginID, withPackage: false) { try clearPluginData(pluginID) }
    }

    private func keepingUndo(_ pluginID: PluginID, withPackage: Bool, _ change: () throws -> Void) throws -> PluginUndo {
        let folder = undoDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let packageName = withPackage ? try readIndex()[pluginID.rawValue] : nil
            let package = packageName.flatMap { name in
                name == URL(fileURLWithPath: name).lastPathComponent ? directory.appendingPathComponent(name) : nil
            }
            let hadPackage = package.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            if let package, hadPackage {
                // Copies on APFS share their blocks, so this costs no space.
                try FileManager.default.copyItem(at: package, to: folder.appendingPathComponent("package"))
            }
            let kept = storage?.directory(of: pluginID)
            let hadStorage = kept.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            if let kept, hadStorage {
                try FileManager.default.copyItem(at: kept, to: folder.appendingPathComponent("storage"))
            }
            let undo = PluginUndo(
                pluginID: pluginID, folder: folder, packageName: packageName, hadPackage: hadPackage,
                record: try readRecords()[pluginID.rawValue].map { try JSONEncoder().encode($0) },
                consent: grants.consent(for: pluginID), hadStorage: hadStorage,
                settings: settings.flatMap { $0.hasValues(for: pluginID) ? $0.values(for: pluginID) : nil },
                secrets: try credentials?.secrets(for: pluginID) ?? [:],
                restoreHostPreferences: rememberHostPreferences(pluginID)
            )
            try change()
            return undo
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Puts back the package, data, credentials, what the user agreed to and
    /// Host preferences as they were. Refuses once the Plugin was installed
    /// again.
    public func undo(_ undo: PluginUndo) throws {
        let id = undo.pluginID
        defer { discard(undo) }
        var index = try readIndex()
        if undo.packageName != nil, index[id.rawValue] != nil {
            throw ConfigurationError.invalidAction("The Plugin was installed again")
        }
        // Running work must not see half of the old data.
        let enabled = registry.package(for: id) != nil && registry.isEnabled(for: id)
        if enabled { try registry.setEnabled(false, for: id) }
        defer { if enabled { try? registry.setEnabled(true, for: id) } }
        if undo.hadStorage { try storage?.restore(id, from: undo.folder.appendingPathComponent("storage")) }
        try settings?.restoreValues(undo.settings, for: id)
        for (reference, secret) in undo.secrets { try credentials?.setSecret(secret, for: id, reference: reference) }
        // Clearing took only the hosts the user added, and the Plugin may have
        // been updated since.
        grants.restore(undo.packageName != nil ? undo.consent
            : PluginConsent(pluginID: id, grants: grants.consent(for: id)?.grants ?? [],
                            addedHTTPSHosts: undo.consent?.addedHTTPSHosts ?? []), for: id)
        try persistGrants()
        undo.restoreHostPreferences()
        var records = try readRecords()
        records[id.rawValue] = try undo.record.map { try JSONDecoder().decode(Record.self, from: $0) }
        if let name = undo.packageName {
            if undo.hadPackage {
                try FileManager.default.moveItem(at: undo.folder.appendingPathComponent("package"),
                                                 to: directory.appendingPathComponent(name))
            }
            index[id.rawValue] = name
            try writeRecords(records)
            try writeIndex(index)
            registerInstalledCopy(name, of: id)
        } else {
            try writeRecords(records)
        }
    }

    /// Deletes what was kept aside; the change can no longer be undone.
    public func discard(_ undo: PluginUndo) {
        try? FileManager.default.removeItem(at: undo.folder)
    }

    /// Drops the user's own copy of a Plugin: its index entry first, so a
    /// crash leaves an unreferenced file rather than an index naming one that
    /// is gone.
    private func discardInstalledCopy(of pluginID: PluginID) throws {
        var index = try readIndex()
        guard let name = index.removeValue(forKey: pluginID.rawValue) else { return }
        try writeIndex(index)
        if name == URL(fileURLWithPath: name).lastPathComponent {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// Registers every installed Plugin at launch.
    public func restore() throws {
        // Undo is never offered across launches.
        try? FileManager.default.removeItem(at: undoDirectory)
        try registerInstalledPlugins()
    }

    /// Registers every installed Plugin. One this Host cannot register, such
    /// as a broken package, incompatible Host range or obsolete declaration,
    /// is recorded as a Refused Plugin with the reason
    /// and left installed, and the others register regardless. Unreadable
    /// indexes stop it. It only reads, so a report can use it beside the
    /// running Host that owns these files.
    public func registerInstalledPlugins() throws {
        cachedIndex = nil
        cachedRecords = nil
        _ = try readRecords()
        let installed = try readIndex()
        for (rawID, name) in installed.sorted(by: { $0.key < $1.key }) {
            registerInstalledCopy(name, of: PluginID(rawID))
        }
    }

    private func registerInstalledCopy(_ name: String, of pluginID: PluginID) {
        var installed: InstalledPlugin?
        do {
            guard name == URL(fileURLWithPath: name).lastPathComponent else {
                throw ConfigurationError.invalidManifest("Invalid installed package location")
            }
            let root = directory.appendingPathComponent(name)
            installed = InstalledPlugin(packageAt: root)
            let package = try PluginManifestLoader.load(packageAt: root)
            guard package.manifest.id == pluginID else {
                throw ConfigurationError.invalidManifest("Installed Plugin identity changed")
            }
            // Named in the user's language.
            installed = InstalledPlugin(package.manifest)
            try registry.register(package)
        } catch {
            let retired = [AppScriptDeclaration.retiredScopeRefusal, DeepLinkTemplate.retiredScopeRefusal]
                .contains(error as? ConfigurationError)
            registry.recordRefused(RefusedPlugin(
                id: pluginID, installed: installed?.id == pluginID ? installed : nil,
                reason: retired ? AppScriptDeclaration.retiredScopeReason : error.localizedDescription))
        }
    }

    /// A package must be a plain tree. A symbolic link inside it would let a
    /// script reach outside the package, which the manifest's own rejection of
    /// escaping script paths cannot see, and a link copied into the install
    /// directory would dangle the moment whatever it points at moves.
    private func rejectSymbolicLinks(in root: URL) throws {
        var pending = [root]
        while let directory = pending.popLast() {
            let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey]
            for entry in try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys)
            ) {
                let values = try entry.resourceValues(forKeys: keys)
                guard values.isSymbolicLink != true else {
                    throw ConfigurationError.invalidManifest(
                        "Plugin package contains a symbolic link: \(entry.lastPathComponent)"
                    )
                }
                if values.isDirectory == true { pending.append(entry) }
            }
        }
    }

    /// What an install from `source` would do, found by the same checks the
    /// install makes, without copying, registering, or deciding anything.
    public func review(_ source: URL, includingPrerequisites: Bool = true) throws -> PluginInstallationReview {
        let candidate = try check(source.resolvingSymlinksInPath())
        return PluginInstallationReview(
            manifest: candidate.manifest,
            requestedAccess: grants.missing(in: candidate.manifest),
            addedHTTPSHosts: grants.addedHTTPSHosts(for: candidate.manifest),
            prerequisites: includingPrerequisites ? registry.prerequisites(for: candidate) : []
        )
    }

    private func check(_ source: URL) throws -> PluginPackage {
        let candidate = try PluginManifestLoader.load(packageAt: source)
        try registry.contracts.check(candidate.manifest)
        return candidate
    }

    /// Whether the user agreed to everything `manifest` declares, before or
    /// in `review`, the list of this same package they were shown.
    private func checkAgreement(to manifest: PluginManifest, in review: PluginInstallationReview?) throws {
        let missing = grants.missing(in: manifest)
        guard !missing.isEmpty else { return }
        guard let review, review.manifest == manifest, Set(missing).isSubset(of: review.requestedAccess) else {
            throw ConfigurationError.invalidAction("\(manifest.name) asks for access you have not agreed to. Review it first.")
        }
    }

    /// The user agreed to everything the installed Plugin declares, shown to
    /// them from `manifest`.
    public func agree(to manifest: PluginManifest) throws {
        guard registry.package(for: manifest.id)?.manifest == manifest else {
            throw ConfigurationError.invalidAction("\(manifest.name) changed since you reviewed it. Review it again.")
        }
        let previous = grants.consent(for: manifest.id)
        grants.agree(to: manifest)
        do {
            try persistGrants()
        } catch {
            grants.restore(previous, for: manifest.id)
            throw error
        }
    }

    /// Installs the package the user chose, whatever its identity: a new
    /// Plugin, a Plugin Update, or a Plugin the user removed earlier.
    ///
    /// `review` is the list the user agreed to. Without one, a package that
    /// asks for anything they have not agreed to is refused, and the installed
    /// version stays as it is.
    @discardableResult
    public func install(from package: URL, source installationSource: PluginInstallationSource = .localFile,
                        agreedTo review: PluginInstallationReview? = nil) throws -> PluginManifest {
        // Copying follows no links, so a symlinked package would be installed
        // as the link itself and break as soon as it is read from elsewhere.
        let source = package.resolvingSymlinksInPath()
        let candidate = try check(source)
        try checkAgreement(to: candidate.manifest, in: review)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".spinnetplugin"
        let destination = directory.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: destination)
        let previousConsent = grants.consent(for: candidate.manifest.id)
        var previousRecords: [String: Record]?
        var recordsChanged = false
        do {
            try rejectSymbolicLinks(in: destination)
            let package = try PluginManifestLoader.load(packageAt: destination)
            guard package.manifest == candidate.manifest else {
                throw ConfigurationError.invalidManifest("Plugin changed during installation")
            }
            let isRegistered = registry.package(for: package.manifest.id) != nil
            let isUpdate = isRegistered || registry.refusedPlugin(package.manifest.id) != nil
            let existingRecords = try readRecords()
            let isRetained = existingRecords[package.manifest.id.rawValue]?.retainedData == true
            // A Plugin that is not registered starts with empty Plugin
            // Storage, even if a write reached it after it was removed. An
            // update keeps what the earlier version kept.
            if !isUpdate && !isRetained {
                try storage?.clear(package.manifest.id)
                forgetHostPreferences(package.manifest.id)
            }
            // Saved before the package is published, so a Host that stops in
            // between never starts it without the user's agreement.
            grants.agree(to: package.manifest)
            try persistGrants()
            var index = try readIndex()
            var records = existingRecords
            records[package.manifest.id.rawValue] = Record(name: package.manifest.name, source: installationSource,
                                                           packageName: name, retainedData: isRetained)
            previousRecords = existingRecords
            try writeRecords(records)
            recordsChanged = true
            let oldName = index.updateValue(name, forKey: package.manifest.id.rawValue)
            try writeIndex(index)
            if !isRegistered {
                try registry.register(package)
            } else {
                try registry.replace(package)
            }
            if let oldName, oldName == URL(fileURLWithPath: oldName).lastPathComponent {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(oldName))
            }
            return package.manifest
        } catch {
            // An indexed copy must survive a later activation failure.
            if (try? readIndex().values.contains(name)) != true {
                if recordsChanged, let previousRecords { try? writeRecords(previousRecords) }
                if grants.consent(for: candidate.manifest.id) != previousConsent {
                    grants.restore(previousConsent, for: candidate.manifest.id)
                    try? persistGrants()
                }
                try? FileManager.default.removeItem(at: destination)
            }
            throw error
        }
    }
}
