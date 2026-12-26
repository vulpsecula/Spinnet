import Foundation
import SpinnetCore

public extension PluginCapabilityGrantStore {
    func agree(only capability: PluginCapability, _ others: PluginCapability..., to manifest: PluginManifest) {
        restore(PluginConsent(pluginID: manifest.id,
                              grants: ([capability] + others).map { PluginCapabilityGrant($0, scope: manifest.scope(for: $0)) },
                              addedHTTPSHosts: consent(for: manifest.id)?.addedHTTPSHosts ?? []),
                for: manifest.id)
    }
}

public extension PluginInstallationStore {
    @discardableResult
    func installAgreeing(from package: URL, source: PluginInstallationSource = .localFile) throws -> PluginManifest {
        try install(from: package, source: source, agreedTo: review(package))
    }
}
