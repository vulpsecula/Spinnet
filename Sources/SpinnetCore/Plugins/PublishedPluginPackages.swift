import Foundation

public final class PublishedPluginPackages {
    private let transport: HTTPSTransport
    private let directory: URL

    public init(transport: HTTPSTransport, directory: URL) {
        self.transport = transport
        self.directory = directory
    }

    public func package(of plugin: PublishedPlugin, from source: PluginUpdateSource,
                        cancellation: HostFetchedSections.Cancellation = .init()) throws -> PluginPackage? {
        let tag = PluginUpdateSource.releaseTag(for: plugin.id, version: plugin.version)
        guard let package = plugin.packageURL, PluginUpdateSource.isTagSafe(plugin.id),
              let version = try? PluginVersion(plugin.version),
              PluginUpdater.isReleaseAsset(package, of: source, tag: tag, named: PluginUpdateSource.assetName(for: plugin.id)),
              plugin.packageBytes ?? 0 <= PluginUpdateBudgets.maximumListedPackageBytes else { return nil }
        let versions = [source.owner.lowercased(), source.repository.lowercased(), plugin.id.rawValue]
            .reduce(directory) { $0.appendingPathComponent($1, isDirectory: true) }
        let root = versions.appendingPathComponent(version.description, isDirectory: true)
        if let kept = try? PluginManifestLoader.load(packageAt: root) { return kept }

        let files = FileManager.default
        let workspace = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: workspace) }
        let archive = try PluginUpdater.download(package, over: transport, limit: PluginUpdateBudgets.maximumListedPackageBytes,
                                                 cancellation: cancellation)
        let unpacked = try PluginPackageArchive.unpack(archive, into: workspace.appendingPathComponent("package"))
        let manifest = try PluginManifestLoader.load(packageAt: unpacked).manifest
        guard manifest.id == plugin.id, (try? PluginVersion(manifest.version)) == version else { return nil }
        guard !cancellation.isCancelled else { throw HTTPSTransportError.cancelled }
        try? files.removeItem(at: versions)
        try files.createDirectory(at: versions, withIntermediateDirectories: true)
        try files.moveItem(at: unpacked, to: root)
        return try PluginManifestLoader.load(packageAt: root)
    }
}
