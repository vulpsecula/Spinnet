import Foundation

/// A published Plugin's Plugin Icon, with its pictures under `root` at the
/// paths the declaration names.
public struct PublishedPluginIcon: Equatable, Sendable {
    /// Nil when the Plugin declares no Plugin Icon.
    public let declaration: IconDeclaration?
    /// The App whose installed icon is shown instead.
    public let representedApp: String?
    public let root: URL

    public init(declaration: IconDeclaration?, representedApp: String? = nil, root: URL) {
        self.declaration = declaration
        self.representedApp = representedApp
        self.root = root
    }
}

/// Reads the Plugin Icon of Plugins that are not installed from the package
/// their newest release publishes, and keeps only the icon: a published
/// version never changes, so each is downloaded once. Nothing is installed.
public final class PublishedPluginIcons {
    private struct Record: Codable {
        let icon: IconDeclaration?
        let app: String?
    }

    private static let recordName = "icon.json"

    private let transport: HTTPSTransport
    private let directory: URL

    /// `directory` holds the kept icons and may be emptied at any time.
    public init(transport: HTTPSTransport, directory: URL) {
        self.transport = transport
        self.directory = directory
    }

    /// The icon of `plugin` as `source` publishes it, or nil when its package
    /// is not a release asset of `source` or is too large to fetch for an icon.
    public func icon(of plugin: PublishedPlugin, from source: PluginUpdateSource,
                     cancellation: HostFetchedSections.Cancellation = .init()) throws -> PublishedPluginIcon? {
        let tag = PluginUpdateSource.releaseTag(for: plugin.id, version: plugin.version)
        guard let package = plugin.packageURL, PluginUpdateSource.isTagSafe(plugin.id),
              let version = try? PluginVersion(plugin.version),
              PluginUpdater.isReleaseAsset(package, of: source, tag: tag, named: PluginUpdateSource.assetName(for: plugin.id)),
              plugin.packageBytes ?? 0 <= PluginUpdateBudgets.maximumIconPackageBytes else { return nil }
        let versions = [source.owner.lowercased(), source.repository.lowercased(), plugin.id.rawValue]
            .reduce(directory) { $0.appendingPathComponent($1, isDirectory: true) }
        let root = versions.appendingPathComponent(version.description, isDirectory: true)
        if let kept = Self.kept(at: root) { return kept }

        let files = FileManager.default
        let workspace = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: workspace) }
        let archive = try PluginUpdater.download(package, over: transport, limit: PluginUpdateBudgets.maximumIconPackageBytes,
                                                 cancellation: cancellation)
        let unpacked = try PluginPackageArchive.unpack(archive, into: workspace.appendingPathComponent("package"))
        let manifest = try PluginManifestLoader.load(packageAt: unpacked).manifest
        guard manifest.id == plugin.id, (try? PluginVersion(manifest.version)) == version else { return nil }

        let staged = workspace.appendingPathComponent("icon", isDirectory: true)
        try files.createDirectory(at: staged, withIntermediateDirectories: true)
        for path in Set(manifest.identityIcon?.picture?.paths ?? []) {
            let destination = staged.appendingPathComponent(path)
            try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: unpacked.appendingPathComponent(path), to: destination)
        }
        try JSONEncoder().encode(Record(icon: manifest.identityIcon, app: manifest.representedApp)).write(to: staged.appendingPathComponent(Self.recordName))
        guard !cancellation.isCancelled else { throw HTTPSTransportError.cancelled }
        // Only the newest version is listed, so it replaces any other.
        try? files.removeItem(at: versions)
        try files.createDirectory(at: versions, withIntermediateDirectories: true)
        try files.moveItem(at: staged, to: root)
        return PublishedPluginIcon(declaration: manifest.identityIcon, representedApp: manifest.representedApp, root: root)
    }

    private static func kept(at root: URL) -> PublishedPluginIcon? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(recordName)),
              let record = try? JSONDecoder().decode(Record.self, from: data),
              (try? record.icon?.picture?.check(in: root)) != nil || record.icon?.picture == nil else { return nil }
        return PublishedPluginIcon(declaration: record.icon, representedApp: record.app, root: root)
    }
}
