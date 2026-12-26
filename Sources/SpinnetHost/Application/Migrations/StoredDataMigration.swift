import Foundation
import SpinnetCore

enum StoredDataMigration {
    static func migrate(
        _ stored: HostConfiguration,
        registry: PluginRegistry,
        pluginSettings: PluginSettingsStore?
    ) throws -> HostConfiguration {
        var configuration = stored
        // Before Plugin Settings take anything from an Action, so an input a
        // Plugin drops is not moved into its settings instead.
        for manifest in registry.manifests() {
            configuration = try applyMigrations(declaredBy: manifest, to: configuration, pluginSettings: pluginSettings)
        }
        // Actions from before their Plugin declared settings carried every
        // value; those move into Plugin Settings once.
        if let pluginSettings {
            for manifest in registry.manifests() where manifest.hasSettings {
                let stored = pluginSettings.hasValues(for: manifest.id) ? pluginSettings.values(for: manifest.id) : nil
                guard let result = try PluginSettingsMigration.migrate(configuration, manifest: manifest,
                                                                      storedSettings: stored) else { continue }
                if let seeded = result.settings { try pluginSettings.setValues(seeded, for: manifest.id) }
                configuration = result.configuration
            }
        }
        return configuration
    }

    static func removeRetiredDefaults(from defaults: UserDefaults) {
        defaults.removeObject(forKey: "settings.developer-page-revealed")
    }

    static func applyMigrations(
        declaredBy manifest: PluginManifest,
        to configuration: HostConfiguration,
        pluginSettings: PluginSettingsStore?
    ) throws -> HostConfiguration {
        if let pluginSettings, let renamed = manifest.migrateSettings(pluginSettings.values(for: manifest.id)) {
            try pluginSettings.setValues(renamed, for: manifest.id)
        }
        if let pluginSettings, let rows = manifest.listSettingsAsRows(pluginSettings.values(for: manifest.id)) {
            try pluginSettings.setValues(rows, for: manifest.id)
        }
        return try manifest.migrate(configuration) ?? configuration
    }

    private struct SavedDecision: Decodable {
        let pluginID: PluginID
        let pluginVersion: String
        let capability: String
        let decision: String
        let scope: JSONValue?
    }

    /// What the user agreed to, read from the decisions an earlier Spinnet
    /// saved. Only those on a Plugin's installed version count, and only when
    /// they allowed all of it. A Plugin with anything refused or never decided
    /// asks for everything once, so nothing is switched on for the user. The
    /// hosts they had added stay for when they allow it.
    static func consents(fromDecisions data: Data,
                         installedVersion: (PluginID) -> String?) throws -> [PluginConsent] {
        let decisions = try JSONDecoder().decode([SavedDecision].self, from: data)
        let current = decisions.filter {
            $0.pluginVersion == installedVersion($0.pluginID) && PluginCapability(rawValue: $0.capability) != nil
        }
        return Dictionary(grouping: current, by: \.pluginID).map { pluginID, decisions in
            let allowed = decisions.filter { $0.decision == "granted" }
            var addedHosts: [String] = []
            let grants = allowed.flatMap { grants(from: $0, addedHosts: &addedHosts) }
            return PluginConsent(pluginID: pluginID, grants: allowed.count == decisions.count ? grants : [],
                                 addedHTTPSHosts: addedHosts)
        }
    }

    /// One allowed decision as what the user agreed to. A scope this Spinnet
    /// cannot read gives nothing, so the Plugin asks for it.
    private static func grants(from decision: SavedDecision, addedHosts: inout [String]) -> [PluginCapabilityGrant] {
        guard let capability = PluginCapability(rawValue: decision.capability) else { return [] }
        guard case .object(var members)? = decision.scope else { return [PluginCapabilityGrant(capability)] }
        if case .array(let hosts)? = members.removeValue(forKey: "consented_https_hosts") {
            addedHosts += hosts.compactMap { if case .string(let host) = $0 { return host } else { return nil } }
        }
        guard let scope = try? JSONDecoder().decode(PluginCapabilityScope.self,
                                                    from: JSONEncoder().encode(JSONValue.object(members))) else { return [] }
        guard capability == .controlExternalApp else { return [PluginCapabilityGrant(capability, scope: scope)] }
        // Links into an App were part of controlling it, and are their own
        // Capability now.
        func grant(_ capability: PluginCapability, _ apps: [PluginCapabilityScope.ExternalAppScope]) -> [PluginCapabilityGrant] {
            apps.isEmpty ? [] : [PluginCapabilityGrant(capability, scope: PluginCapabilityScope(
                capability: capability, commandIDs: scope.commandIDs, externalApps: apps))]
        }
        return grant(.controlExternalApp, scope.externalApps.filter(\.scripting).map {
            .init(bundleID: $0.bundleID, name: $0.name, scripting: true)
        }) + grant(.openAppLinks, scope.externalApps.filter { !$0.deepLinkTemplates.isEmpty }.map {
            .init(bundleID: $0.bundleID, name: $0.name, deepLinkTemplates: $0.deepLinkTemplates)
        })
    }
}
