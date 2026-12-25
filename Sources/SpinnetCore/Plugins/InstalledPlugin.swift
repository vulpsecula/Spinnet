import Foundation

/// What names an installed Plugin and finds its updates. It is read apart
/// from the rest of the manifest, so a package this Host refuses can still
/// be named and updated.
public struct InstalledPlugin: Decodable, Equatable, Hashable, Identifiable, Sendable {
    public let id: PluginID
    public let name: String
    public let version: String
    public let updateSource: PluginUpdateSource?

    private enum CodingKeys: String, CodingKey {
        case id, name, version
        case updateSource = "update_source"
    }

    public init(_ manifest: PluginManifest) {
        id = manifest.id
        name = manifest.name
        version = manifest.version
        updateSource = manifest.updateSource
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(PluginID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decode(String.self, forKey: .version)
        updateSource = try? container.decode(PluginUpdateSource.self, forKey: .updateSource)
    }

    /// Reads it from the package at `root`, or nil when its manifest does not
    /// say this much.
    init?(packageAt root: URL) {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("manifest.json")),
              let installed = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = installed
    }
}

/// An installed Plugin that could not load. Its package, Menu Items, settings,
/// storage and what the user agreed to stay for a version that does load, or
/// until the user removes it.
public struct RefusedPlugin: Equatable {
    public let id: PluginID
    /// Nil when its manifest could not be read.
    public let installed: InstalledPlugin?
    /// Why the Host refused it, as the user reads it.
    public let reason: String

    public var name: String? { installed?.name }

    public init(id: PluginID, installed: InstalledPlugin? = nil, reason: String) {
        self.id = id
        self.installed = installed
        self.reason = reason
    }
}
