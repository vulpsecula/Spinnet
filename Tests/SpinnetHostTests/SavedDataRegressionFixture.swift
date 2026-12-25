import Foundation
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// An isolated copy of an official Plugin's saved user data for one test.
/// Each suite keeps its own semantic assertions about migration and removal.
final class SavedDataRegressionFixture {
    let directory: URL
    let defaultsSuite: String

    init(baseline: URL) throws {
        let name = "\(baseline.lastPathComponent)Baseline-\(UUID())"
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defaultsSuite = name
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
        UserDefaults().removePersistentDomain(forName: defaultsSuite)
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
