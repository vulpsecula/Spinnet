import Foundation
@testable import SpinnetCore

enum OperationsProbeFixture {
    static let package = NamespacesProbeFixture.fixtures.appendingPathComponent("OperationsProbe.spinnetplugin",
                                                                              isDirectory: true)
    static let pluginID = PluginID("com.example.operations-probe")

    static func manifest() throws -> PluginManifest { try PluginManifestLoader.load(packageAt: package).manifest }

    static func write(scripts: [String: String] = [:],
                      _ change: (inout [String: JSONValue]) -> Void = { _ in }) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("OperationsProbe.spinnetplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: package, to: root)
        guard case .object(var manifest) = try JSONDecoder().decode(
            JSONValue.self, from: Data(contentsOf: root.appendingPathComponent("manifest.json"))
        ) else { fatalError("The probe's manifest is not an object") }
        change(&manifest)
        try JSONEncoder().encode(JSONValue.object(manifest)).write(to: root.appendingPathComponent("manifest.json"))
        for (name, source) in scripts {
            try Data(source.utf8).write(to: root.appendingPathComponent(name))
        }
        return root
    }

}
