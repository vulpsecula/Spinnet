import Foundation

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

    init?(packageAt root: URL) {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("manifest.json")),
              let installed = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = installed
    }
}

public struct RefusedPlugin: Equatable {
    public let id: PluginID
    public let installed: InstalledPlugin?
    public let reason: String

    public var name: String? { installed?.name }

    public init(id: PluginID, installed: InstalledPlugin? = nil, reason: String) {
        self.id = id
        self.installed = installed
        self.reason = reason
    }
}
