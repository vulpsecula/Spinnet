import Foundation
import SpinnetTestSupport
import XCTest
@testable import SpinnetCore

/// The Library asks the user to allow an install before anything is copied, so
/// the store has to say what an install would do without doing it: which
/// Plugin would be registered, and which access it would ask for.
final class PluginInstallationReviewTests: XCTestCase {

    private func makeStore() -> (URL, PluginRegistry, PluginCapabilityGrantStore, PluginInstallationStore) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let registry = PluginRegistry()
        let grants = PluginCapabilityGrantStore()
        return (directory, registry, grants, PluginInstallationStore(
            directory: directory, registry: registry, grants: grants, persistGrants: {}
        ))
    }

    private func installedCopies(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "spinnetplugin" }
    }

    func testANewPluginAsksForEveryCapabilityItDeclaresAndNothingIsInstalledYet() throws {
        let (directory, registry, grants, store) = makeStore()

        let source = try ScriptedPackageFixture.write()
        let review = try store.review(source)
        XCTAssertThrowsError(try store.install(from: source))

        XCTAssertEqual(review.manifest.id, ScriptedPackageFixture.pluginID)
        XCTAssertEqual(review.requestedAccess, [.readSelectedText, .writeClipboard, .openURL])
        XCTAssertNil(registry.package(for: ScriptedPackageFixture.pluginID))
        XCTAssertTrue(try installedCopies(in: directory).isEmpty)
        XCTAssertTrue(grants.allConsents.isEmpty, "Reviewing records no decision")
    }

    func testAnUpdateAsksOnlyForAccessItCannotInherit() throws {
        let (_, _, grants, store) = makeStore()
        let manifest = try store.installAgreeing(from: ScriptedPackageFixture.write())
        grants.agree(only: .readSelectedText, .openURL, to: manifest)

        let review = try store.review(ScriptedPackageFixture.write())

        XCTAssertEqual(review.requestedAccess, [.writeClipboard],
                       "An unchanged scope keeps its decision; an undecided one is asked for")
    }

    func testRefusalAndStaleReviewLeaveTheInstalledPackageAndConsentIntact() throws {
        let (directory, registry, grants, store) = makeStore()
        let source = try PluginReleaseFixture.package(PluginReleaseFixture.manifest(version: "1.0.0"), in: directory)
        let original = try store.installAgreeing(from: source)
        let root = try XCTUnwrap(registry.package(for: original.id)).rootURL
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        let bytes = try files.map { try Data(contentsOf: root.appendingPathComponent($0)) }
        let saved = grants.allConsents
        let candidate = PluginReleaseFixture.manifest(version: "2.0.0", capabilities: ["write_clipboard", "read_selected_text"])
        let update = try PluginReleaseFixture.package(candidate, in: directory)
        let review = try store.review(update)
        XCTAssertEqual(review.requestedAccess, [.readSelectedText])
        XCTAssertThrowsError(try store.install(from: update))
        XCTAssertEqual(registry.package(for: original.id)?.manifest, original)
        XCTAssertEqual(try installedCopies(in: directory).map(\.lastPathComponent), [root.lastPathComponent])
        XCTAssertEqual(try files.map { try Data(contentsOf: root.appendingPathComponent($0)) }, bytes)
        XCTAssertEqual(grants.allConsents, saved)
        var changed = candidate
        changed["version"] = "2.1.0"
        try JSONSerialization.data(withJSONObject: changed).write(to: update.appendingPathComponent("manifest.json"))
        XCTAssertThrowsError(try store.install(from: update, agreedTo: review))
        XCTAssertEqual(registry.package(for: original.id)?.manifest, original)
        XCTAssertEqual(try installedCopies(in: directory).map(\.lastPathComponent), [root.lastPathComponent])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted(), files)
        XCTAssertEqual(try files.map { try Data(contentsOf: root.appendingPathComponent($0)) }, bytes)
        XCTAssertEqual(grants.allConsents, saved)

        let unchanged = try PluginReleaseFixture.package(PluginReleaseFixture.manifest(version: "3.0.0"), in: directory)
        XCTAssertEqual(try store.review(unchanged).requestedAccess, [])
        XCTAssertEqual(try store.install(from: unchanged).version, "3.0.0")
        XCTAssertEqual(grants.allConsents, saved)
    }

    func testFailedPersistenceRestoresPreviousConsentAndPackage() throws {
        let (directory, registry, grants, store) = makeStore()
        let original = try store.installAgreeing(from: ScriptedPackageFixture.write())
        let saved = grants.allConsents
        let copies = try installedCopies(in: directory)
        let failing = PluginInstallationStore(directory: directory, registry: registry, grants: grants, persistGrants: {
            throw CocoaError(.fileWriteNoPermission)
        })
        let source = try ScriptedPackageFixture.write()
        let file = source.appendingPathComponent("manifest.json")
        let json = try String(contentsOf: file, encoding: .utf8)
        try json.replacingOccurrences(of: "read_selected_text", with: "read_frontmost_app")
            .write(to: file, atomically: true, encoding: .utf8)
        let review = try failing.review(source)
        XCTAssertEqual(review.requestedAccess, [.readFrontmostApp])
        XCTAssertThrowsError(try failing.install(from: source, agreedTo: review))
        XCTAssertEqual(grants.allConsents, saved)
        XCTAssertEqual(try installedCopies(in: directory), copies)
        XCTAssertEqual(registry.package(for: original.id)?.manifest, original)
    }

    func testAPluginThatNeedsANewerHostIsRefusedBeforeTheUserIsAsked() throws {
        let (_, _, _, store) = makeStore()
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("Newer.spinnetplugin")
        addTeardownBlock { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        // Require the next Host major version, independent of this release.
        let nextMajor = HostVersion.current.major + 1
        let required = "^\(nextMajor).0.0"
        try Data("""
        {"protocol_version": "1.0", "engines": {"spinnet": "\(required)"}, "id": "com.example.newer", "name": "Newer",
         "version": "1.0.0",
         "commands": [{"id": "newer.run", "title": "Run", "execution": "javascript", "script": "run.js"}]}
        """.utf8).write(to: source.appendingPathComponent("manifest.json"))
        try Data("null".utf8).write(to: source.appendingPathComponent("run.js"))

        XCTAssertThrowsError(try store.review(source)) { error in
            let refusal = error as? UnsupportedPluginHostVersion
            XCTAssertEqual(refusal?.requirement.rawValue, required)
            XCTAssertEqual(refusal?.hostVersion, .current)
        }
    }

    /// Removing a Plugin forgot its access, so installing it again asks for
    /// all of it again.
    func testAPluginInstalledAgainAfterRemovalAsksForEverythingAgain() throws {
        let (_, registry, grants, store) = makeStore()
        let installed = try XCTUnwrap(registry.package(for: try store.installAgreeing(from: ScriptedPackageFixture.write()).id))
        XCTAssertTrue(grants.missing(in: installed.manifest).isEmpty)
        try store.uninstall(installed.manifest.id)

        let review = try store.review(ScriptedPackageFixture.write())

        XCTAssertEqual(review.requestedAccess, [.readSelectedText, .writeClipboard, .openURL])
        XCTAssertNil(registry.package(for: installed.manifest.id), "Reviewing changes nothing")
    }
}
