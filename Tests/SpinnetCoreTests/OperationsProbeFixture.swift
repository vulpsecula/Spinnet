import Foundation
@testable import SpinnetCore

enum OperationsProbeFixture {
    static let package = NamespacesProbeFixture.fixtures.appendingPathComponent("OperationsProbe.spinnetplugin",
                                                                              isDirectory: true)

    static func write(scripts: [String: String] = [:],
                      _ change: (inout [String: JSONValue]) -> Void = { _ in }) throws -> URL {
        try ManifestVariant.write(package, scripts: scripts, change)
    }
}
