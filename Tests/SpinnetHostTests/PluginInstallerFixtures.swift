import Foundation
import SpinnetTestSupport
@testable import SpinnetCore
@testable import SpinnetHost

/// Answers the installer without any package on disk and keeps what it was
/// asked. With a registry, what is installed and removed shows there; with a
/// `base`, whatever a test does not answer itself goes there.
final class FakePluginStore: PluginInstallerStore {
    var onReview: (URL) throws -> PluginInstallationReview
    var onApply: (PluginUpdateOffer, Bool) throws -> PluginManifest
    var onRemove: (PluginID, Bool) throws -> HostUndoSteps?
    var onClearData: (PluginID) throws -> HostUndoSteps?
    var onAgree: (PluginManifest) throws -> Void
    var retained: [RetainedPluginData] = []
    private(set) var installed: [PendingPluginInstallation] = []
    private(set) var removed: [PluginID] = []
    private(set) var keptData: [Bool] = []
    private let registry: PluginRegistry?
    private let base: PluginInstallerStore?

    init(registry: PluginRegistry? = nil, base: PluginInstallerStore? = nil,
         review: ((URL) throws -> PluginInstallationReview)? = nil) {
        self.registry = registry
        self.base = base
        onReview = review ?? { url in
            guard let base else { throw CocoaError(.featureUnsupported) }
            return try base.review(url)
        }
        onApply = { offer, agreed in try base?.apply(offer, agreed: agreed) ?? offer.manifest }
        onRemove = { try base?.remove($0, keepingData: $1) }
        onClearData = { try base?.clearData(of: $0) }
        onAgree = { try base?.agree(to: $0) }
    }

    func review(_ package: URL) throws -> PluginInstallationReview { try onReview(package) }

    func install(_ pending: PendingPluginInstallation) throws -> PluginManifest {
        installed.append(pending)
        let manifest = try base?.install(pending) ?? pending.review.manifest
        try register(manifest, at: pending.source)
        return manifest
    }

    func apply(_ update: PluginUpdateOffer, agreed: Bool) throws -> PluginManifest {
        let manifest = try onApply(update, agreed)
        try register(manifest, at: update.packageURL)
        return manifest
    }

    private func register(_ manifest: PluginManifest, at url: URL) throws {
        registry?.unregister(manifest.id)
        try registry?.register(PluginPackage(rootURL: url, manifest: manifest))
    }

    func remove(_ pluginID: PluginID, keepingData: Bool) throws -> HostUndoSteps? {
        let steps = try onRemove(pluginID, keepingData)
        removed.append(pluginID)
        keptData.append(keepingData)
        registry?.unregister(pluginID)
        return steps
    }

    func clearData(of pluginID: PluginID) throws -> HostUndoSteps? { try onClearData(pluginID) }
    func agree(to manifest: PluginManifest) throws { try onAgree(manifest) }
    func source(of pluginID: PluginID) -> PluginInstallationSource { base?.source(of: pluginID) ?? .unknown }
    func retainedData() throws -> [RetainedPluginData] { try base?.retainedData() ?? retained }
}

extension InstalledPluginFiles {
    /// The Host's own store, where nothing is downloaded.
    init(_ store: PluginInstallationStore, registry: PluginRegistry) {
        self.init(store: store, updater: PluginUpdater(
            store: store, registry: registry, transport: RecordedGitHubTransport(),
            downloads: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
    }
}

extension PluginInstaller {
    /// Over nothing but the Plugins in `registry` and an empty Menu.
    static func fixture(registry: PluginRegistry, store: PluginInstallerStore? = nil) throws -> PluginInstaller {
        let editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: [.empty])))
        let installer = PluginInstaller(menuEditor: MenuEditorModel(editor: editor))
        installer.store = store
        return installer
    }
}

/// An installed Plugin that opens a URL.
func fixtureManifest(_ id: String, name: String, tags: [PluginTag] = []) throws -> PluginManifest {
    try PluginManifest(id: PluginID(id), name: name, version: "1.0.0", tags: tags.map(\.rawValue),
                       commands: [CommandDeclaration(id: CommandID("open"), title: "Open", hostServiceID: "open.url")])
}

func fixtureRegistry(_ manifests: [PluginManifest]) throws -> PluginRegistry {
    let registry = PluginRegistry()
    for manifest in manifests {
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/\(manifest.id.rawValue)"), manifest: manifest))
    }
    return registry
}

/// A Library of these Plugins over a Menu with one empty Slot.
func fixtureLibraryEditor(_ manifests: [PluginManifest]) throws -> HostConfigurationEditor {
    HostConfigurationEditor(registry: try fixtureRegistry(manifests), configuration: try HostConfiguration(
        actions: [], menu: MenuConfiguration(slots: [.empty])))
}
