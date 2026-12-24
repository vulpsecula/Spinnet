import Foundation
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

final class PluginDataManagementTests: XCTestCase {
    private func manifest(_ number: Int) throws -> PluginManifest {
        let fields = PluginReleaseFixture.manifest(id: "com.example.plugin\(number)", version: "1.0.0")
        return try JSONDecoder().decode(PluginManifest.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    func testAnInstalledPluginsPictureIsReadFromItsPackage() throws {
        let manifest = try PluginManifest(
            id: PluginID("com.example.pictured"), name: "Pictured", version: "1.0.0",
            icon: .picture(IconPicture(path: "icons/app.png")),
            commands: [CommandDeclaration(id: CommandID("run"), title: "Run", execution: .javascript,
                                          isConfigurable: false, script: "run.js")])
        let root = URL(fileURLWithPath: "/tmp/Pictured.spinnetplugin")
        let model = PluginDataManagementModel(manifests: { [manifest] }, refused: { [] })
        model.packageRoot = { $0 == manifest.id ? root : nil }
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        model.refresh()
        XCTAssertEqual(model.entries.first?.managementIcon, MenuItemIcon(manifest: manifest, packageRoot: root))
        XCTAssertEqual(model.entries.first?.managementIcon?.picture?.url, root.appendingPathComponent("icons/app.png"))
    }

    func testPluginDataListsOnlyPluginsThatKeepSomething() throws {
        let manifests = try (0..<3).map(manifest)
        let model = PluginDataManagementModel(manifests: { manifests }, refused: { [] })
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        model.retainedPluginData = { [RetainedPluginData(id: PluginID("removed.plugin"), name: "Removed", source: .unknown)] }
        let kept: [PluginID: PluginKeptData] = [manifests[1].id: .init(credentialCount: 1, bytes: 48_000),
                                                PluginID("removed.plugin"): .init(bytes: 12_000)]
        model.keptData = { kept[$0] ?? .init() }
        model.refresh()
        XCTAssertEqual(model.entries.count, 4)
        XCTAssertEqual(Set(model.kept.map(\.id)), Set(kept.keys))
        XCTAssertEqual(model.keptBytes, 60_000)
        model.search = "removed.plugin"
        XCTAssertEqual(model.matching.map(\.id), [PluginID("removed.plugin")])
        XCTAssertEqual(model.kept.count, 2, "Searching what Plugins reach leaves their data listed")
    }

    func testClearingActsAtOnceAndUndoBringsTheDataBack() throws {
        let plugin = try manifest(1)
        let gone = PluginID("gone")
        var kept: [PluginID: PluginKeptData] = [plugin.id: .init(hasSettings: true, bytes: 48_000), gone: .init(bytes: 12_000)]
        let undo = HostUndoPresenter()
        let model = PluginDataManagementModel(manifests: { [plugin] }, refused: { [] })
        model.undo = undo
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        model.retainedPluginData = { kept[gone] == nil ? [] : [RetainedPluginData(id: gone, name: "Gone", source: .unknown)] }
        model.keptData = { kept[$0] ?? .init() }
        model.clearPluginData = { id in
            let before = kept.removeValue(forKey: id)
            return HostUndoSteps(undo: { kept[id] = before })
        }
        model.refresh()

        model.clear(gone)
        XCTAssertEqual(model.kept.map(\.id), [plugin.id])
        XCTAssertEqual(undo.shown?.title, "Gone data deleted, \(PluginKeptData.size(12_000))")
        undo.undo()
        XCTAssertEqual(Set(model.kept.map(\.id)), [gone, plugin.id])

        model.clear(plugin.id)
        XCTAssertEqual(model.kept.map(\.id), [gone])
        XCTAssertEqual(undo.shown?.detail, "Its settings and access start over")
        XCTAssertTrue(model.entries.contains { $0.id == plugin.id }, "It stays installed")
    }

    func testAFailedClearIsToldAndLeavesTheRow() throws {
        struct Refused: LocalizedError { var errorDescription: String? { "The disk is full." } }
        let plugin = try manifest(1)
        let undo = HostUndoPresenter()
        let model = PluginDataManagementModel(manifests: { [plugin] }, refused: { [] })
        model.undo = undo
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        model.keptData = { _ in .init(bytes: 1) }
        model.clearPluginData = { _ in throw Refused() }
        model.refresh()
        model.clear(plugin.id)
        XCTAssertFalse(undo.isOffering)
        XCTAssertEqual(undo.shown?.detail, "The disk is full.")
        XCTAssertEqual(model.kept.map(\.id), [plugin.id])
    }

    func testSlowRefreshCannotReplaceANewerResult() {
        let model = PluginDataManagementModel(manifests: { [] }, refused: { [] })
        var work: [() -> Void] = []
        model.runInBackground = { work.append($0) }
        model.deliver = { $0() }
        model.retainedPluginData = { [RetainedPluginData(id: PluginID("old"), name: "Old", source: .unknown)] }
        model.refresh()
        model.retainedPluginData = { [RetainedPluginData(id: PluginID("new"), name: "New", source: .unknown)] }
        model.refresh()
        work[1]()
        XCTAssertEqual(model.entries.map(\.id), [PluginID("new")])
        work[0]()
        XCTAssertEqual(model.entries.map(\.id), [PluginID("new")])
    }

    func testPrivacyDoesNotReadEveryPluginsGrantsWhenItIsCreated() throws {
        var reads = 0
        let plugin = try manifest(1)
        let suite = "PluginDataManagement." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let privacy = PrivacyPermissionsModel(grantStore: PluginCapabilityGrantStore(),
                                              manifests: { reads += 1; return [plugin] },
                                              accessibilityPermissionCheck: { true }, defaults: defaults,
                                              backgroundOperationsCheck: { .notEnabled })
        XCTAssertEqual(reads, 0)
        XCTAssertEqual(privacy.capabilityGrants(for: plugin).count, plugin.capabilities.count)
        XCTAssertEqual(reads, 0)
    }

    func testCredentialCleanupDoesNotMatchAnotherPluginsAccountPrefix() {
        let accounts = ["plugin/key", "plugin2/key", "plugin/nested/key", "plugin/second"]
        XCTAssertEqual(KeychainPluginCredentialStore.references(for: PluginID("plugin"), accounts: accounts), ["key", "second"])
        XCTAssertEqual(KeychainPluginCredentialStore.references(for: PluginID("plugin/nested"), accounts: accounts), ["key"])
    }
}
