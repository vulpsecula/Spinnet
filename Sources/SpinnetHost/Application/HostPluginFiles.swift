import Foundation
import SpinnetCore

/// Where a Host's saved data keeps its Plugins: the installed packages, each
/// Plugin's Plugin Storage and what the user agreed to. The running Host and
/// the launcher's development install both open Plugin installation through
/// it, so they read and write the same files the same way.
struct HostPluginFiles {
    let dataDirectory: URL

    var pluginsDirectory: URL { dataDirectory.appendingPathComponent("Plugins") }
    var pluginStorageDirectory: URL { dataDirectory.appendingPathComponent("PluginStorage") }
    /// What the user agreed to, for each Plugin.
    var consentsFile: URL { dataDirectory.appendingPathComponent("plugin-access.json") }
    /// A decision for each Capability, as Spinnet saved them before the user
    /// agreed to a Plugin as a whole. Read once, while there is no
    /// `consentsFile`, and left for an earlier Spinnet.
    var capabilityDecisionsFile: URL { dataDirectory.appendingPathComponent("capability-grants.json") }

    /// Reads into `grants` what the user agreed to for the Plugins `registry`
    /// holds, which must be every installed one, loaded or refused. Anything
    /// saved for another Plugin is forgotten: it would otherwise wait for
    /// whatever later claims the same ID.
    func restoreConsents(into grants: PluginCapabilityGrantStore, for registry: PluginRegistry) throws {
        let saved: [PluginConsent]
        if FileManager.default.fileExists(atPath: consentsFile.path) {
            saved = try JSONDecoder().decode([PluginConsent].self, from: Data(contentsOf: consentsFile))
        } else if FileManager.default.fileExists(atPath: capabilityDecisionsFile.path) {
            saved = try StoredDataMigration.consents(fromDecisions: Data(contentsOf: capabilityDecisionsFile),
                                                     installedVersion: { registry.installedPlugin($0)?.version })
        } else {
            saved = []
        }
        let installed = Set(registry.manifests().map(\.id) + registry.refusedPlugins().map(\.id))
        for consent in saved where installed.contains(consent.pluginID) { grants.restore(consent, for: consent.pluginID) }
    }

    func saveConsents(_ consents: [PluginConsent]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(consents)
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try data.write(to: consentsFile, options: .atomic)
    }

    /// The installation store over these files. By default it keeps Plugin
    /// Storage in its own directory and saves `grants` here after each change.
    func installationStore(
        registry: PluginRegistry,
        grants: PluginCapabilityGrantStore,
        storage: PluginStorage? = nil,
        settings: PluginSettingsStore? = nil,
        credentials: PluginCredentialStore? = nil,
        persistGrants: (() throws -> Void)? = nil,
        forgetHostPreferences: @escaping (PluginID) -> Void,
        rememberHostPreferences: @escaping (PluginID) -> () -> Void = { _ in {} }
    ) -> PluginInstallationStore {
        PluginInstallationStore(
            directory: pluginsDirectory, registry: registry, grants: grants,
            persistGrants: persistGrants ?? { [self, grants] in try saveConsents(grants.allConsents) },
            storage: storage ?? PluginStorage(directory: pluginStorageDirectory),
            settings: settings, credentials: credentials,
            forgetHostPreferences: forgetHostPreferences,
            rememberHostPreferences: rememberHostPreferences
        )
    }
}
