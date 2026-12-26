import Foundation
import SpinnetTestSupport
import XCTest
@testable import SpinnetCore

final class PluginDataLifecycleTests: XCTestCase {
    private final class FailingCredentials: PluginCredentialStore {
        let backing: InMemoryPluginCredentialStore
        var failRemoval = true
        init(_ backing: InMemoryPluginCredentialStore) { self.backing = backing }
        func secret(for pluginID: PluginID, reference: String) throws -> String? { try backing.secret(for: pluginID, reference: reference) }
        func setSecret(_ secret: String, for pluginID: PluginID, reference: String) throws { try backing.setSecret(secret, for: pluginID, reference: reference) }
        func removeSecret(for pluginID: PluginID, reference: String) throws { try backing.removeSecret(for: pluginID, reference: reference) }
        func removeAllSecrets(for pluginID: PluginID) throws {
            if failRemoval { throw ConfigurationError.persistence("Test failure") }
            try backing.removeAllSecrets(for: pluginID)
        }
        func pluginIDsWithSecrets() throws -> [PluginID] { try backing.pluginIDsWithSecrets() }
    }
    private var directory: URL!
    private var registry: PluginRegistry!
    private var grants: PluginCapabilityGrantStore!
    private var storage: PluginStorage!
    private var settings: PluginSettingsStore!
    private var credentials: InMemoryPluginCredentialStore!
    private var store: PluginInstallationStore!
    private let id = PluginReleaseFixture.pluginID

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        credentials = InMemoryPluginCredentialStore()
        try launch()
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: directory) }

    private func launch() throws {
        registry = PluginRegistry()
        grants = PluginCapabilityGrantStore()
        storage = PluginStorage(directory: directory.appendingPathComponent("Storage"))
        settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("Settings.json"))
        store = PluginInstallationStore(directory: directory.appendingPathComponent("Plugins"), registry: registry,
                                        grants: grants, persistGrants: {}, storage: storage,
                                        settings: settings, credentials: credentials)
        try store.restore()
    }

    private func package(_ version: String = "1.0.0") throws -> URL {
        try PluginReleaseFixture.package(PluginReleaseFixture.manifest(version: version), in: directory)
    }

    private func populate() throws {
        try settings.setValues(["language": .string("zh")], for: id)
        try storage.setValue(.string("saved"), forKey: "item", of: id)
        try credentials.setSecret("secret", for: id, reference: "key")
    }

    func testSourceIsPersistedAndLegacyInstallDoesNotPretendItsUpdateSourceWasItsSource() throws {
        let path = try package()
        let installed = directory.appendingPathComponent("Plugins")
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: path, to: installed.appendingPathComponent("legacy.spinnetplugin"))
        try JSONEncoder().encode([id.rawValue: "legacy.spinnetplugin"]).write(to: installed.appendingPathComponent("installed.json"))
        try launch()
        XCTAssertEqual(store.installationSource(for: id), .unknown)

        let github = try PluginUpdateSource(github: PluginReleaseFixture.repository)
        try store.installAgreeing(from: path, source: .github(github))
        try launch()
        XCTAssertEqual(store.installationSource(for: id), .github(github))
        try store.installAgreeing(from: path, source: .localFile)
        try launch()
        XCTAssertEqual(store.installationSource(for: id), .localFile)
    }

    func testRemovalCanKeepDataAcrossLaunchAndReinstallButForgetsAccess() throws {
        try store.installAgreeing(from: package())
        try populate()
        let oldGeneration = storage.generation(for: id)
        try store.uninstall(id, keepingData: true)
        XCTAssertNil(registry.package(for: id))
        XCTAssertNil(grants.consent(for: id))
        let lateWrite: JSONValue = .object(["key": .string("late"), "value": .string("old")])
        XCTAssertThrowsError(try storage.answer(.setStorageValue, input: lateWrite, for: id, generation: oldGeneration))

        try launch()
        XCTAssertEqual(try store.retainedPluginData().map(\.id), [id])
        let source = try package("1.1.0")
        XCTAssertEqual(try store.review(source).requestedAccess, [.writeClipboard])
        let installed = try store.installAgreeing(from: source)
        XCTAssertEqual(settings.values(for: id)["language"], .string("zh"))
        XCTAssertEqual(try storage.value(forKey: "item", of: id), .string("saved"))
        XCTAssertEqual(try credentials.secret(for: id, reference: "key"), "secret")
        XCTAssertTrue(grants.allows(.writeClipboard, in: installed))
        XCTAssertEqual(try store.retainedPluginData(), [])
    }

    func testRemovalWithoutKeepingDataClearsSettingsStorageCredentialsAndAccess() throws {
        try store.installAgreeing(from: package())
        try populate()
        try store.uninstall(id, keepingData: false)
        XCTAssertFalse(settings.hasValues(for: id))
        XCTAssertEqual(try storage.keys(of: id), [])
        XCTAssertNil(try credentials.secret(for: id, reference: "key"))
        XCTAssertNil(grants.consent(for: id))
        try launch()
        XCTAssertEqual(try store.retainedPluginData(), [])
    }

    func testClearingInstalledPluginDataKeepsThePackageAndRevokesItsRunningWork() throws {
        try store.installAgreeing(from: package())
        try populate()
        var invalidated: [PluginID] = []
        let observation = registry.observeInvalidation { invalidated.append($0) }
        defer { registry.removeInvalidationObserver(observation) }

        try store.clearPluginData(id)

        XCTAssertNotNil(registry.package(for: id))
        XCTAssertTrue(registry.isEnabled(for: id))
        XCTAssertEqual(invalidated, [id])
        XCTAssertFalse(settings.hasValues(for: id))
        XCTAssertEqual(try storage.keys(of: id), [])
        XCTAssertNil(try credentials.secret(for: id, reference: "key"))
        XCTAssertTrue(grants.allows(.writeClipboard, in: try XCTUnwrap(registry.package(for: id)).manifest))
        XCTAssertEqual(store.installationSource(for: id), .localFile)
    }

    func testKeptDataCanBeClearedAfterRemovalAndAnotherLaunch() throws {
        try store.installAgreeing(from: package())
        try populate()
        try store.uninstall(id, keepingData: true)
        try launch()
        try store.clearPluginData(id)
        XCTAssertEqual(try store.retainedPluginData(), [])
        XCTAssertFalse(settings.hasValues(for: id))
        XCTAssertEqual(try storage.keys(of: id), [])
        XCTAssertNil(try credentials.secret(for: id, reference: "key"))
    }

    func testHistoricalSettingsAndCredentialsRemainDiscoverableAfterOldRemoval() throws {
        let settingsID = PluginID("old.settings")
        let credentialsID = PluginID("old.credentials")
        try settings.setValues(["value": .string("saved")], for: settingsID)
        try credentials.setSecret("secret", for: credentialsID, reference: "key")
        XCTAssertEqual(Set(try store.retainedPluginData().map(\.id)), [settingsID, credentialsID])
        try store.clearPluginData(settingsID)
        try store.clearPluginData(credentialsID)
        XCTAssertEqual(try store.retainedPluginData(), [])
    }

    func testRemovalCleanupFailureRemainsVisibleAndCanBeRetried() throws {
        try store.installAgreeing(from: package())
        try populate()
        let failing = FailingCredentials(credentials)
        store = PluginInstallationStore(directory: directory.appendingPathComponent("Plugins"), registry: registry,
                                        grants: grants, persistGrants: {}, storage: storage,
                                        settings: settings, credentials: failing)
        XCTAssertThrowsError(try store.uninstall(id))
        XCTAssertNil(registry.package(for: id))
        XCTAssertEqual(try store.retainedPluginData().map(\.id), [id])
        XCTAssertEqual(try credentials.secret(for: id, reference: "key"), "secret")
        failing.failRemoval = false
        try store.clearPluginData(id)
        XCTAssertNil(try credentials.secret(for: id, reference: "key"))
        XCTAssertEqual(try store.retainedPluginData(), [])
    }

    func testClearingDataDoesNotEnableADisabledPlugin() throws {
        try store.installAgreeing(from: package())
        try registry.setEnabled(false, for: id)
        try store.clearPluginData(id)
        XCTAssertFalse(registry.isEnabled(for: id))
        XCTAssertNotNil(registry.package(for: id))
    }

    func testLateStorageWriteCannotRecreateDataAfterHostClearsIt() throws {
        try store.installAgreeing(from: package())
        try populate()
        let oldGeneration = storage.generation(for: id)
        try store.clearPluginData(id)
        let input: JSONValue = .object(["key": .string("late"), "value": .string("old")])
        XCTAssertThrowsError(try storage.answer(.setStorageValue, input: input, for: id, generation: oldGeneration))
        XCTAssertEqual(try storage.keys(of: id), [])
        let newGeneration = storage.generation(for: id)
        _ = try storage.answer(.setStorageValue, input: input, for: id, generation: newGeneration)
        XCTAssertEqual(try storage.value(forKey: "late", of: id), .string("old"))
    }

    func testPluginCanKeepUsingStorageAfterItsOwnClearRequest() throws {
        let generation = storage.generation(for: id)
        _ = try storage.answer(.clearStorage, input: .null, for: id, generation: generation)
        let input: JSONValue = .object(["key": .string("new"), "value": .string("value")])
        _ = try storage.answer(.setStorageValue, input: input, for: id, generation: generation)
        XCTAssertEqual(try storage.value(forKey: "new", of: id), .string("value"))
    }

    func testUndoingARemovalPutsBackThePackageDataAndAccess() throws {
        for keepingData in [true, false] {
            try store.installAgreeing(from: package(), source: .github(PluginUpdateSource(github: PluginReleaseFixture.repository)))
            try populate()
            let source = store.installationSource(for: id)
            let undo = try store.uninstallKeepingUndo(id, keepingData: keepingData)
            XCTAssertNil(registry.package(for: id))
            try store.undo(undo)
            XCTAssertNotNil(registry.package(for: id))
            XCTAssertEqual(store.installationSource(for: id), source)
            try assertPopulated()
            try launch()
            XCTAssertNotNil(registry.package(for: id), "The Plugin is still installed after a launch")
            try store.uninstall(id)
        }
    }

    /// A Plugin whose package is gone from disk is listed as refused, and
    /// removing it is the only thing left to do with it.
    func testAPluginWhosePackageIsMissingCanBeRemovedAndTheRemovalUndone() throws {
        let plugins = directory.appendingPathComponent("Plugins")
        for keepingData in [true, false] {
            try store.installAgreeing(from: package())
            try populate()
            let index = try JSONDecoder().decode([String: String].self, from: Data(
                contentsOf: plugins.appendingPathComponent("installed.json")))
            try FileManager.default.removeItem(at: plugins.appendingPathComponent(XCTUnwrap(index[id.rawValue])))
            try launch()
            XCTAssertEqual(registry.refusedPlugins().map(\.id), [id])

            let undo = try store.uninstallKeepingUndo(id, keepingData: keepingData)
            XCTAssertEqual(registry.refusedPlugins(), [])
            XCTAssertEqual(try storage.value(forKey: "item", of: id), keepingData ? .string("saved") : .null)

            try store.undo(undo)
            XCTAssertEqual(registry.refusedPlugins().map(\.id), [id], "It is refused again, as it was")
            XCTAssertEqual(try storage.value(forKey: "item", of: id), .string("saved"))
            XCTAssertEqual(try credentials.secret(for: id, reference: "key"), "secret")

            _ = try store.uninstallKeepingUndo(id, keepingData: keepingData)
            try launch()
            XCTAssertEqual(registry.refusedPlugins(), [], "It stays removed after a launch")
        }
    }

    func testUndoingAClearPutsBackTheDataOfInstalledAndRemovedPlugins() throws {
        try store.installAgreeing(from: package())
        try populate()
        try store.undo(store.clearPluginDataKeepingUndo(id))
        try assertPopulated()
        try store.uninstall(id, keepingData: true)
        let undo = try store.clearPluginDataKeepingUndo(id)
        XCTAssertEqual(try store.retainedPluginData(), [])
        try store.undo(undo)
        XCTAssertEqual(try store.retainedPluginData().map(\.name), [try PluginManifestLoader.load(packageAt: package()).manifest.name])
        XCTAssertEqual(try storage.value(forKey: "item", of: id), .string("saved"))
        XCTAssertEqual(try credentials.secret(for: id, reference: "key"), "secret")
    }

    func testUndoIsRefusedOnceThePluginIsInstalledAgainAndLeavesNothingAside() throws {
        try store.installAgreeing(from: package())
        let undo = try store.uninstallKeepingUndo(id, keepingData: false)
        try store.installAgreeing(from: package("1.1.0"))
        XCTAssertThrowsError(try store.undo(undo))
        XCTAssertEqual(registry.package(for: id)?.manifest.version, "1.1.0")
        let aside = directory.appendingPathComponent("Plugins/Undo")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: aside.path), [])
        _ = try store.uninstallKeepingUndo(id, keepingData: false)
        try launch()
        XCTAssertFalse(FileManager.default.fileExists(atPath: aside.path), "A launch ends every Undo")
        XCTAssertNil(registry.package(for: id))
    }

    func testUndoRestoresAddedHostsAndOnlyRemovalForgetsConsent() throws {
        let source = try PluginReleaseFixture.package(PluginReleaseFixture.manifest(version: "1.0.0"), in: directory)
        let file = source.appendingPathComponent("manifest.json")
        try JSONEncoder().encode(NetworkPluginFixture.manifest()).write(to: file)
        try Data("null".utf8).write(to: source.appendingPathComponent("fetch.js"))
        try Data("null".utf8).write(to: source.appendingPathComponent("copy.js"))
        let manifest = try store.installAgreeing(from: source)
        try grants.addHTTPSHosts(["self.example.com"], for: manifest)
        let saved = grants.allConsents

        let clear = try store.clearPluginDataKeepingUndo(manifest.id)
        XCTAssertEqual(grants.allConsents, [PluginConsent(to: manifest)])
        XCTAssertEqual(grants.addedHTTPSHosts(for: manifest), [])
        try store.undo(clear)
        XCTAssertEqual(grants.allConsents, saved)

        let removal = try store.uninstallKeepingUndo(manifest.id, keepingData: false)
        XCTAssertNil(grants.consent(for: manifest.id))
        try store.undo(removal)
        XCTAssertEqual(grants.allConsents, saved)
        XCTAssertEqual(grants.addedHTTPSHosts(for: manifest), ["self.example.com"])
        XCTAssertEqual(registry.package(for: manifest.id)?.manifest, manifest)
    }

    private func assertPopulated(file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(settings.values(for: id)["language"], .string("zh"), file: file, line: line)
        XCTAssertEqual(try storage.value(forKey: "item", of: id), .string("saved"), file: file, line: line)
        XCTAssertEqual(try credentials.secret(for: id, reference: "key"), "secret", file: file, line: line)
        XCTAssertTrue(grants.allows(.writeClipboard, in: try XCTUnwrap(registry.package(for: id)).manifest), file: file, line: line)
    }
}
