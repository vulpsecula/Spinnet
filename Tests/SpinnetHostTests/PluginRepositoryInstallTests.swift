import Foundation
@testable import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

final class PluginRepositoryInstallTests: XCTestCase {
    private var directory: URL!
    private var suite: String!
    private var defaults: UserDefaults!
    private var registry: PluginRegistry!
    private var grants: PluginCapabilityGrantStore!
    private var store: PluginInstallationStore!
    private var transport: RecordedGitHubTransport!
    private var settings: SettingsWindowModel!
    private var editor: HostConfigurationEditor!
    private var systemPermissionGranted = true

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        suite = "PluginRepositoryInstall." + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        grants = PluginCapabilityGrantStore()
        registry = PluginRegistry(grantStore: grants, systemPermissionCheck: { [weak self] _ in
            self?.systemPermissionGranted == true
        })
        store = PluginInstallationStore(directory: directory.appendingPathComponent("Installed"),
                                        registry: registry, grants: grants, persistGrants: {})
        transport = RecordedGitHubTransport()
        editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: [.empty, .empty])))
        settings = SettingsWindowModel(editor: editor, metadata: .current, capabilityGrantStore: grants,
                                       defaults: defaults, accessibilityPermissionCheck: { true },
                                       mouseInputConflictCheck: { _ in [] })
        settings.menuEditor.installPlugin = { [store] in try store!.install($0) }
        settings.menuEditor.reviewPluginInstallation = { [store] in try store!.review($0) }
        let updater = PluginUpdater(store: store, registry: registry, transport: transport,
                                    downloads: directory.appendingPathComponent("Downloads"))
        let browser = PluginRepositoryBrowser(transport: transport)
        model.listReleases = { try browser.list($0, cancellation: $1) }
        model.lookUpRelease = { try updater.newestRelease(of: $0.id, named: $0.releaseTitle, from: $1, cancellation: $2) }
        model.runInBackground = { $0() }
        model.runListingInBackground = { $0() }
        model.deliver = { $0() }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }

    private var model: PluginRepositoryModel { settings.pluginRepositories }
    private var pluginID: PluginID { PluginReleaseFixture.pluginID }
    private var repository: String { PluginReleaseFixture.repository }

    private func publish(capabilities: [String] = ["write_clipboard"]) throws {
        let tag = "\(pluginID.rawValue)/v1.2.0"
        let asset = PluginReleaseFixture.assetURL(tag: tag)
        let release: [String: Any] = ["tag_name": tag, "name": "Updatable 1.2.0", "draft": false,
                                      "prerelease": false, "assets": [["name": PluginReleaseFixture.assetName,
                                                                          "browser_download_url": asset]]]
        transport.answer("https://api.github.com/repos/\(repository)/releases?per_page=100&page=1",
                         body: try JSONSerialization.data(withJSONObject: [release]))
        transport.answer("https://api.github.com/repos/\(OfficialPlugin.repository)/releases?per_page=100&page=1",
                         body: Data("[]".utf8))
        try PluginReleaseFixture.publish([.init(tag: tag)], on: transport)
        transport.answer(asset, body: try PluginReleaseFixture.zipped(
            PluginReleaseFixture.manifest(version: "1.2.0", capabilities: capabilities), in: directory))
    }

    private func openPublishedPlugin(capabilities: [String] = ["write_clipboard"]) throws -> PublishedPlugin {
        try publish(capabilities: capabilities)
        model.open()
        XCTAssertTrue(model.addRepository("https://github.com/example-org/plugins/"))
        guard case .loaded(let listing) = model.listing else {
            XCTFail("Repository did not load: \(model.listing)")
            throw CocoaError(.featureUnsupported)
        }
        return try XCTUnwrap(listing.plugins.first)
    }

    func testFindsAndInstallsFromAddedRepositoryAfterAccessReview() throws {
        settings.selectPage(.menu)
        XCTAssertTrue(settings.accessibleNames.contains("Browse Plugins"))
        let originalMenu = editor.configuration
        let plugin = try openPublishedPlugin()
        XCTAssertEqual(plugin.id, pluginID)
        XCTAssertEqual(model.state(for: plugin), .available)

        model.install(plugin)

        XCTAssertEqual(model.state(for: plugin), .awaitingReview)
        XCTAssertNil(registry.package(for: pluginID), "A download does not install before the access review")
        XCTAssertEqual(model.pendingReview?.review.requestedAccess, [.writeClipboard])
        model.confirmReview()
        XCTAssertEqual(registry.package(for: pluginID)?.manifest.version, "1.2.0")
        XCTAssertEqual(store.installationSource(for: pluginID), .github(try PluginUpdateSource(github: repository)))
        XCTAssertTrue(grants.allows(.writeClipboard, in: try XCTUnwrap(registry.package(for: pluginID)?.manifest)))
        XCTAssertEqual(model.state(for: plugin), .installed)
        XCTAssertEqual(editor.configuration, originalMenu, "Installing does not place a Menu Item")
    }

    func testRepairingAPrerequisiteWhileReviewingDoesNotBlockInstallation() throws {
        systemPermissionGranted = false
        let plugin = try openPublishedPlugin(capabilities: ["read_selected_text"])
        model.install(plugin)
        XCTAssertEqual(model.pendingReview?.review.unmetPrerequisites.map(\.kind), [.systemPermission(.accessibility)])

        systemPermissionGranted = true
        model.confirmReview()

        XCTAssertEqual(model.state(for: plugin), .installed)
        XCTAssertEqual(registry.package(for: pluginID)?.manifest.version, "1.2.0")
    }

    func testDecliningReviewAndAnInstalledIdentityNeverOverwriteThePlugin() throws {
        let plugin = try openPublishedPlugin()
        model.install(plugin)
        model.cancelReview()
        XCTAssertNil(registry.package(for: pluginID))
        XCTAssertEqual(model.state(for: plugin), .available, "Cancel is not reported as a failure")
        XCTAssertFalse(model.isInstalling)

        model.install(plugin)
        XCTAssertNotNil(model.pendingReview)
        let local = try PluginReleaseFixture.package(PluginReleaseFixture.manifest(version: "1.0.0"), in: directory)
        try store.installAgreeing(from: local)
        model.confirmReview()
        XCTAssertEqual(registry.package(for: pluginID)?.manifest.version, "1.0.0")
        XCTAssertEqual(model.state(for: plugin), .installed)
        let count = transport.requests.count
        model.install(plugin)
        XCTAssertEqual(transport.requests.count, count)
    }

    /// A repository of Plugins named by `names` whose lookups and listings
    /// wait in `work` until the test runs them.
    private func queueingModel(_ names: [String], access: [PluginCapability] = [])
        throws -> (model: PluginRepositoryModel, plugins: [PublishedPlugin], work: () -> [() -> Void]) {
        let source = PluginRepositoryModel.official
        func manifest(_ id: PluginID) throws -> PluginManifest {
            try PluginManifest(id: id, name: id.rawValue, version: "1.0.0", capabilities: access,
                               commands: [.init(id: CommandID("go"), title: "Go", hostServiceID: "open.url")], updateSource: source)
        }
        var installed: Set<PluginID> = [], work: [() -> Void] = []
        let model = PluginRepositoryModel(defaults: defaults, isInstalled: { installed.contains($0) }, review: {
            PluginInstallationReview(manifest: try manifest(PluginID($0.lastPathComponent)), requestedAccess: access)
        }, install: { installed.insert($0.review.manifest.id) })
        let plugins = names.map { PublishedPlugin(id: PluginID("com.example.\($0)"), releaseTitle: $0, version: "1.0.0") }
        model.listReleases = { _, _ in PluginRepositoryListing(plugins: plugins, isTruncated: false) }
        model.lookUpRelease = { plugin, _, _ in
            guard !plugin.releaseTitle.hasPrefix("bad") else { throw PluginUpdateError.offline }
            let manifest = try manifest(plugin.id)
            return PluginReleaseLookup(offer: PluginUpdateOffer(
                tag: "v1", manifest: manifest, review: PluginInstallationReview(manifest: manifest, requestedAccess: access),
                packageURL: URL(fileURLWithPath: "/tmp/\(plugin.id.rawValue)")), refusals: [])
        }
        model.runInBackground = { work.append($0) }
        model.runListingInBackground = { $0() }
        model.deliver = { $0() }
        model.open()
        return (model, plugins, { defer { work = [] }; return work })
    }

    /// Install stays usable while another Plugin installs: each waits for its
    /// turn, whether the one before it installed, failed or was declined.
    func testPluginsChosenDuringAnInstallTakeTheirTurns() throws {
        let (model, plugins, work) = try queueingModel(["one", "bad", "three"])
        plugins.forEach(model.install)
        model.install(plugins[2])
        XCTAssertEqual(plugins.map(model.state), [.downloading, .waiting, .waiting])
        work().forEach { $0() }
        XCTAssertEqual(plugins.map(model.state), [.installed, .downloading, .waiting])
        work().forEach { $0() }
        guard case .failed = model.state(for: plugins[1]) else { return XCTFail("\(model.state(for: plugins[1]))") }
        XCTAssertEqual(model.state(for: plugins[2]), .downloading)
        work().forEach { $0() }
        XCTAssertEqual(model.state(for: plugins[2]), .installed)
        XCTAssertFalse(model.isInstalling)
        XCTAssertEqual(work().count, 0)
        XCTAssertEqual(model.installedThisVisit, [plugins[0].id, plugins[2].id])
        model.endVisit()
        XCTAssertEqual(model.installedThisVisit, [])
    }

    func testDecliningAReviewStartsTheNextInLineAndClosingEmptiesIt() throws {
        let (model, plugins, work) = try queueingModel(["one", "two", "three"], access: [.writeClipboard])
        plugins.forEach(model.install)
        work().forEach { $0() }
        XCTAssertEqual(plugins.map(model.state), [.awaitingReview, .waiting, .waiting])
        model.cancelReview()
        XCTAssertEqual(plugins.map(model.state), [.available, .downloading, .waiting])
        model.close()
        work().forEach { $0() }
        XCTAssertEqual(plugins.map(model.state), [.available, .available, .available])
        XCTAssertFalse(model.isInstalling)
    }

    /// Refreshing never empties a list that is there, even without a connection.
    func testRefreshingKeepsTheListAndSaysWhyItCouldNot() throws {
        let (model, plugins, _) = try queueingModel(["one"])
        var pending: [() -> Void] = []
        model.runListingInBackground = { pending.append($0) }
        model.refresh()
        XCTAssertTrue(model.isRefreshing)
        XCTAssertEqual(model.listing, .loaded(.init(plugins: plugins, isTruncated: false)))
        model.listReleases = { _, _ in throw PluginUpdateError.offline }
        pending.removeFirst()()
        XCTAssertFalse(model.isRefreshing)
        XCTAssertNil(model.refreshFailure)

        model.refresh()
        pending.removeFirst()()
        XCTAssertEqual(model.listing, .loaded(.init(plugins: plugins, isTruncated: false)))
        XCTAssertEqual(model.refreshFailure, localizedFailure(PluginUpdateError.offline))
        let list = MarketplaceListView(repositories: model, search: "", filter: .all, sort: .name)
        XCTAssertEqual(list.rows.count, 1)
        model.refresh()
        XCTAssertNil(model.refreshFailure, "Trying again")
    }

    private func contents() throws -> PluginPackage {
        PluginPackage(rootURL: URL(fileURLWithPath: "/"), manifest: try PluginManifest(
            id: pluginID, name: "Updatable", version: "1.0.0", icon: .symbol("link"),
            commands: [.init(id: CommandID("go"), title: "Go", execution: .javascript, script: "go.js")]))
    }

    func testListedPackagesAreReadForPluginsThatAreNotInstalled() throws {
        var read: [PluginID] = []
        let package = try contents()
        model.runPackageInBackground = { $0() }
        model.readPackage = { plugin, _, _ in
            read.append(plugin.id)
            return package
        }
        let plugin = try openPublishedPlugin()
        XCTAssertEqual(model.icon(for: plugin), MenuItemIcon(symbolName: "link"))
        XCTAssertEqual(model.contents(of: plugin), .read(package))
        XCTAssertEqual(read, [pluginID])

        model.install(plugin)
        model.confirmReview()
        model.refresh()
        XCTAssertEqual(read, [pluginID], "An installed Plugin has its own package")
    }

    /// The listing asks once; the details may ask again after a failure.
    func testContentsThatCouldNotBeReadAreReadAgainWhenAskedFor() throws {
        var answer: Result<PluginPackage?, Error> = .failure(PluginUpdateError.offline)
        var reads = 0
        model.runPackageInBackground = { $0() }
        model.readPackage = { _, _, _ in reads += 1; return try answer.get() }
        let plugin = try openPublishedPlugin()
        XCTAssertEqual(model.contents(of: plugin), .failed)
        XCTAssertNil(model.icon(for: plugin))
        answer = .success(try contents())
        model.readContents(of: plugin)
        XCTAssertEqual(model.contents(of: plugin), .read(try contents()))
        model.readContents(of: plugin)
        XCTAssertEqual(reads, 2)
        answer = .success(nil)
        model.close()
        model.open()
        XCTAssertEqual(model.contents(of: plugin), .read(try contents()), "A version that was read stays read")
    }

    func testAPackageReadAfterClosingIsDropped() throws {
        var work: [() -> Void] = []
        let package = try contents()
        model.runPackageInBackground = { work.append($0) }
        model.readPackage = { _, _, _ in package }
        let plugin = try openPublishedPlugin()
        XCTAssertEqual(work.count, 1)
        XCTAssertEqual(model.contents(of: plugin), .reading)
        model.close()
        work.forEach { $0() }
        XCTAssertNil(model.icon(for: plugin))
        XCTAssertNil(model.contents(of: plugin))
    }

    func testAnInstalledPluginIsRemovedByItsIdentity() throws {
        let plugin = try openPublishedPlugin()
        settings.menuEditor.removePlugin = { [store] in try store!.uninstall($0, keepingData: $1); return nil }
        settings.menuEditor.keptData = { _ in PluginKeptData(hasSettings: true) }
        settings.menuEditor.requestPluginRemoval(pluginID)
        XCTAssertNil(settings.menuEditor.pluginPendingRemoval, "Nothing to remove yet")
        model.install(plugin)
        model.confirmReview()

        settings.menuEditor.requestPluginRemoval(pluginID)
        XCTAssertEqual(settings.menuEditor.pluginPendingRemoval?.name, "Updatable")
        XCTAssertEqual(model.state(for: plugin), .installed, "Removal waits for its confirmation")
        settings.menuEditor.confirmPluginRemoval(keepingData: false)
        XCTAssertEqual(model.state(for: plugin), .available)
    }

    func testAPluginRequestingNoAccessInstallsWhenChosen() throws {
        try publish(capabilities: [])
        model.open()
        XCTAssertTrue(model.addRepository(repository))
        guard case .loaded(let listing) = model.listing, let plugin = listing.plugins.first else {
            return XCTFail("Repository did not load")
        }
        model.install(plugin)
        XCTAssertNil(model.pendingReview)
        XCTAssertEqual(model.state(for: plugin), .installed)
        XCTAssertEqual(registry.package(for: pluginID)?.manifest.version, "1.2.0")
    }

    func testListingFailureCanBeRetried() throws {
        model.open()
        guard case .failed = model.listing else { return XCTFail("The offline repository did not report a failure") }
        try publish()
        model.refresh()
        guard case .loaded(let listing) = model.listing else { return XCTFail("Retry did not load") }
        XCTAssertTrue(listing.plugins.isEmpty)
    }

    func testAChangedPackageIsNotInstalledAfterReview() throws {
        let plugin = try openPublishedPlugin()
        model.install(plugin)
        let pending = try XCTUnwrap(model.pendingReview)
        let manifestURL = pending.source.appendingPathComponent("manifest.json")
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest["version"] = "1.3.0"
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
        model.confirmReview()
        XCTAssertNil(registry.package(for: pluginID))
        guard case .failed = model.state(for: plugin) else { return XCTFail("The changed package was not refused") }
    }

    func testRepositoriesAreValidatedDeduplicatedSavedAndRemovable() throws {
        try publish()
        model.open()
        XCTAssertFalse(model.addRepository("https://github.com.example.org/owner/repo"))
        XCTAssertFalse(model.addRepository("https://github.com/owner/repo?token=secret"))
        XCTAssertEqual(model.repositories.map(\.github), [OfficialPlugin.repository])
        XCTAssertTrue(model.addRepository("example-org/plugins"))
        XCTAssertTrue(model.addRepository("EXAMPLE-ORG/PLUGINS"))
        XCTAssertEqual(model.repositories.count, 2)

        let restored = PluginRepositoryModel(defaults: defaults, isInstalled: { _ in false },
                                             review: { _ in throw CocoaError(.featureUnsupported) },
                                             install: { _ in })
        XCTAssertEqual(restored.repositories.map(\.github), [OfficialPlugin.repository, repository])
        model.removeSelected()
        XCTAssertEqual(model.repositories.map(\.github), [OfficialPlugin.repository])
        XCTAssertFalse(model.canRemoveSelected)
        XCTAssertEqual(defaults.stringArray(forKey: PluginRepositoryModel.repositoriesKey), [])
    }

    func testClosingBeforeDownloadFinishesDoesNotInstall() throws {
        let plugin = try openPublishedPlugin()
        var queued: [() -> Void] = []
        model.runInBackground = { queued.append($0) }
        model.install(plugin)
        XCTAssertEqual(model.state(for: plugin), .downloading)
        let requests = transport.requests.count
        model.close()
        queued.forEach { $0() }
        XCTAssertEqual(transport.requests.count, requests, "A cancelled queued download never starts")
        XCTAssertNil(model.pendingReview)
        XCTAssertNil(registry.package(for: pluginID))
    }

    func testAnOlderListingCannotReplaceTheSelectedRepository() throws {
        try publish()
        var queued: [() -> Void] = []
        model.runListingInBackground = { queued.append($0) }
        model.open()
        XCTAssertTrue(model.addRepository(repository))
        XCTAssertEqual(queued.count, 2)
        queued[1]()
        queued[0]()
        guard case .loaded(let result) = model.listing else { return XCTFail("The selected repository did not load") }
        XCTAssertEqual(model.selectedSource.github, repository)
        XCTAssertEqual(result.plugins.map(\.id), [pluginID])
        XCTAssertFalse(transport.requestedURLs.contains(
            "https://api.github.com/repos/\(OfficialPlugin.repository)/releases?per_page=100&page=1"))
    }

}
