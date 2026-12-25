import Foundation
import SpinnetCore

public extension PluginCapabilityGrantStore {
    /// As if the user had installed a version of `manifest` that asked for
    /// `capabilities` and nothing else, so the rest still needs their
    /// agreement. Hosts they added stay.
    func agree(only capability: PluginCapability, _ others: PluginCapability..., to manifest: PluginManifest) {
        restore(PluginConsent(pluginID: manifest.id,
                              grants: ([capability] + others).map { PluginCapabilityGrant($0, scope: manifest.scope(for: $0)) },
                              addedHTTPSHosts: consent(for: manifest.id)?.addedHTTPSHosts ?? []),
                for: manifest.id)
    }
}

public extension PluginInstallationStore {
    /// Installs a package as the user does, agreeing to what it asks for.
    @discardableResult
    func installAgreeing(from package: URL, source: PluginInstallationSource = .localFile) throws -> PluginManifest {
        try install(from: package, source: source, agreedTo: review(package))
    }
}
