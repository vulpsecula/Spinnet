import Foundation
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class SavedDataRegressionFixture {
    let directory: URL

    init(baseline: URL) throws {
        let name = "\(baseline.lastPathComponent)Baseline-\(UUID())"
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            for name in ["configuration.json", "capability-grants.json", "PluginSettings.json"] {
                try FileManager.default.copyItem(at: baseline.appendingPathComponent(name),
                                                to: directory.appendingPathComponent(name))
            }
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func cleanup() throws {
        try FileManager.default.removeItem(at: directory)
    }

    var files: HostPluginFiles { HostPluginFiles(dataDirectory: directory) }

    func restoreConsents(into grants: PluginCapabilityGrantStore, for registry: PluginRegistry) throws {
        let legacy = try Data(contentsOf: files.capabilityDecisionsFile)
        try files.restoreConsents(into: grants, for: registry)
        try files.saveConsents(grants.allConsents)
        XCTAssertEqual(try Data(contentsOf: files.capabilityDecisionsFile), legacy)
    }

    func configuration() throws -> HostConfiguration {
        try XCTUnwrap(HostConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json")).load())
    }
}
