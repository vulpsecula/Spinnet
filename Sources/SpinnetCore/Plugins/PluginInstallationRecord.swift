import Foundation

public enum PluginInstallationSource: Codable, Equatable, Sendable {
    case unknown
    case localFile
    case github(PluginUpdateSource)
}

public struct RetainedPluginData: Equatable, Identifiable, Sendable {
    public let id: PluginID
    public let name: String
    public let source: PluginInstallationSource

    public init(id: PluginID, name: String, source: PluginInstallationSource) {
        self.id = id
        self.name = name
        self.source = source
    }
}
