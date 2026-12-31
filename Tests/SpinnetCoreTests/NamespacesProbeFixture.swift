import SpinnetTestSupport
import Foundation
@testable import SpinnetCore

enum NamespacesProbeFixture {
    static let fixtures = TestRepository.tests
        .appendingPathComponent("Fixtures", isDirectory: true)
    static let package = fixtures.appendingPathComponent("NamespacesProbe.spinnetplugin", isDirectory: true)
    static let pluginID = PluginID("com.example.namespaces-probe")

    static var host: PluginInterfaceContracts { .host }

    static func write(scripts: [String: String] = [:],
                      _ change: (inout [String: JSONValue]) -> Void = { _ in }) throws -> URL {
        try ManifestVariant.write(package, scripts: scripts, change)
    }

    static func hostCommand(_ change: @escaping (inout [String: JSONValue]) -> Void) -> (inout [String: JSONValue]) -> Void {
        { manifest in
            guard case .array(var commands)? = manifest["commands"] else { return }
            for index in commands.indices {
                guard case .object(var command) = commands[index],
                      command["id"] == .string("probe.copy_greeting") else { continue }
                change(&command)
                commands[index] = .object(command)
            }
            manifest["commands"] = .array(commands)
        }
    }

    static func naming(_ name: String) -> (inout [String: JSONValue]) -> Void {
        hostCommand { command in
            command["host_command"] = .string(name)
            command["input"] = nil
        }
    }

}
