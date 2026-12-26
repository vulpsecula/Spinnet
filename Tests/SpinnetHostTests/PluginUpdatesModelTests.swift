import Foundation
import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

/// The Library's per-Plugin Check for Update and Update, driven against
/// recorded GitHub answers through the Host's install-and-update path.
final class PluginUpdatesModelTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suite: String!
    private var grants: PluginCapabilityGrantStore!
    private var registry: PluginRegistry!
    private var store: PluginInstallationStore!
    private var transport: RecordedGitHubTransport!
    private var settings: SettingsWindowModel!
    private var plugins: FakePluginStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        suite = "PluginUpdatesModel." + UUID().uuidString
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        grants = PluginCapabilityGrantStore()
        registry = PluginRegistry(grantStore: grants)
        store = PluginInstallationStore(directory: directory.appendingPathComponent("Installed"),
                                        registry: registry, grants: grants, persistGrants: {})
        transport = RecordedGitHubTransport()
        let updater = PluginUpdater(store: store, registry: registry, transport: transport,
                                    downloads: directory.appendingPathComponent("Downloads"))
        let configuration = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))
        settings = SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration),
            metadata: .current, capabilityGrantStore: grants, defaults: defaults,
            accessibilityPermissionCheck: { true }, mouseInputConflictCheck: { _ in [] })
        plugins = FakePluginStore(base: InstalledPluginFiles(store: store, updater: updater))
        settings.pluginInstaller.store = plugins
        settings.pluginUpdates.checkPluginUpdate = { try updater.check($0) }
        settings.pluginUpdates.runInBackground = { $1() }
        settings.pluginUpdates.deliver = { $0() }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }

    private let pluginID = PluginReleaseFixture.pluginID
    private var updates: PluginUpdatesModel { settings.pluginUpdates }
    private var installedVersion: String? { registry.package(for: pluginID)?.manifest.version }

    private func install(version: String, updateSource: String? = PluginReleaseFixture.repository) throws {
        try store.installAgreeing(from: PluginReleaseFixture.package(
            PluginReleaseFixture.manifest(version: version, updateSource: updateSource), in: directory))
    }

    private func publish(version: String, capabilities: [String] = ["write_clipboard"],
                         changing change: (inout [String: Any]) -> Void = { _ in }) throws {
        var manifest = PluginReleaseFixture.manifest(version: version, capabilities: capabilities)
        change(&manifest)
        let tag = "\(pluginID.rawValue)/v\(version)"
        try PluginReleaseFixture.publish([.init(tag: tag)], on: transport)
        transport.answer(PluginReleaseFixture.assetURL(tag: tag), body: try PluginReleaseFixture.zipped(manifest, in: directory))
    }

    func testARefusedPluginWithAnUpdateSourceCanStillBeCheckedAndUpdated() throws {
        let package = try PluginReleaseFixture.package(PluginReleaseFixture.manifest(version: "1.0.0"), in: directory)
        let manifest = try PluginManifestLoader.load(packageAt: package).manifest
        registry.recordRefused(RefusedPlugin(id: pluginID, installed: InstalledPlugin(manifest), reason: "It needs a newer Spinnet."))
        try publish(version: "1.1.0")

        XCTAssertTrue(updates.offersUpdates(for: pluginID), "A refused Plugin offers update controls")
        updates.checkForUpdate(pluginID)

        XCTAssertEqual(updates.availableVersion(for: pluginID), "1.1.0")
        updates.update(pluginID)
        XCTAssertEqual(updates.pendingConfirmation?.items.first?.newAccess, [.writeClipboard])
        updates.confirmUpdate(try XCTUnwrap(updates.pendingConfirmation).id)

        XCTAssertEqual(installedVersion, "1.1.0")
        XCTAssertNil(registry.refusedPlugin(pluginID))
    }

    func testAnUpdateKeepsAgreementRestoredAfterTheCheck() throws {
        try install(version: "1.0.0")
        try publish(version: "1.0.1")
        updates.checkForUpdate(pluginID)
        let manifest = try XCTUnwrap(registry.package(for: pluginID)?.manifest)
        grants.removeConsent(for: pluginID)
        grants.agree(to: manifest)
        updates.update(pluginID)

        XCTAssertNil(settings.pluginInstaller.pendingInstallation)
        XCTAssertEqual(installedVersion, "1.0.1")
        XCTAssertTrue(grants.allows(.writeClipboard, in: manifest))
        XCTAssertNil(updates.history.first?.failure)
    }

    func testAnUpdateBelowRefusedVersionsShowsTheirReasons() throws {
        try install(version: "1.0.0")
        let higher = "\(pluginID.rawValue)/v1.2.0", lower = "\(pluginID.rawValue)/v1.1.0"
        try PluginReleaseFixture.publish([.init(tag: higher), .init(tag: lower)], on: transport)
        transport.answer(PluginReleaseFixture.assetURL(tag: higher), body: try PluginReleaseFixture.zipped(
            PluginReleaseFixture.manifest(id: "com.example.impostor", version: "1.2.0"), in: directory))
        transport.answer(PluginReleaseFixture.assetURL(tag: lower), body: try PluginReleaseFixture.zipped(
            PluginReleaseFixture.manifest(version: "1.1.0"), in: directory))

        updates.checkForUpdate(pluginID)

        XCTAssertEqual(updates.status(for: pluginID), .available)
        XCTAssertEqual(updates.message(for: pluginID), "Version 1.1.0 is available. "
            + "1.2.0 was refused: The package is a different Plugin, com.example.impostor.")
    }

    func testARefusalNamesTheVersionCoreReports() throws {
        try install(version: "1.0.0")
        try PluginReleaseFixture.publish([.init(tag: "\(pluginID.rawValue)/vnext")], on: transport)

        updates.checkForUpdate(pluginID)

        XCTAssertEqual(updates.message(for: pluginID), "No acceptable update. next: The release tag does not name a SemVer version.")
    }

    func testRefusalsAndFailuresAreShownInTheInterfaceLanguage() throws {
        try install(version: "1.0.0")
        try HostLocalization.withLanguage(.simplifiedChinese) {
            updates.checkForUpdate(pluginID)
            XCTAssertEqual(updates.message(for: pluginID), "Spinnet 无法连接 GitHub。请检查网络连接后重试。")

            try PluginReleaseFixture.publish([.init(tag: "\(pluginID.rawValue)/vnext")], on: transport)
            updates.checkForUpdate(pluginID)
            XCTAssertEqual(updates.message(for: pluginID), "没有可接受的更新。next：发布标签未指明 SemVer 版本。")

            let higher = "\(pluginID.rawValue)/v1.2.0", lower = "\(pluginID.rawValue)/v1.1.0"
            try PluginReleaseFixture.publish([.init(tag: higher), .init(tag: lower)], on: transport)
            transport.answer(PluginReleaseFixture.assetURL(tag: higher), body: try PluginReleaseFixture.zipped(
                PluginReleaseFixture.manifest(id: "com.example.impostor", version: "1.2.0"), in: directory))
            transport.answer(PluginReleaseFixture.assetURL(tag: lower), body: try PluginReleaseFixture.zipped(
                PluginReleaseFixture.manifest(version: "1.1.0"), in: directory))
            updates.checkForUpdate(pluginID)
            XCTAssertEqual(updates.message(for: pluginID), "版本 1.1.0 可用。1.2.0 被拒：该软件包是另一个插件 com.example.impostor。")
        }
    }

    func testAPluginWithoutAnUpdateSourceOffersNoUpdateControls() throws {
        try install(version: "1.0.0", updateSource: nil)

        XCTAssertFalse(updates.offersUpdates(for: pluginID))
        updates.checkForUpdate(pluginID)
        XCTAssertEqual(updates.status(for: pluginID), .notChecked)
        XCTAssertEqual(transport.requests, [])
    }

    func testCheckForUpdateOffersANewerVersionAndInstallsNothing() throws {
        try install(version: "1.0.0")
        try publish(version: "1.1.0")

        XCTAssertTrue(updates.offersUpdates(for: pluginID))
        XCTAssertEqual(updates.status(for: pluginID), .notChecked)
        updates.checkForUpdate(pluginID)

        XCTAssertEqual(updates.availableVersion(for: pluginID), "1.1.0")
        XCTAssertEqual(updates.message(for: pluginID), "Version 1.1.0 is available.")
        XCTAssertEqual(installedVersion, "1.0.0", "Nothing installs automatically")
    }

    func testAnUpdateIsSummarizedAndAgreesToAllNewAccess() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        updates.now = { now }
        try install(version: "1.0.0")
        try publish(version: "2.0.0", capabilities: ["write_clipboard", "read_selected_text"])
        updates.checkForUpdate(pluginID)

        updates.update(pluginID)
        updates.confirmUpdate(try XCTUnwrap(updates.pendingConfirmation).id)

        XCTAssertNil(settings.pluginInstaller.pendingInstallation)
        XCTAssertNil(settings.pluginInstaller.installationResult)
        XCTAssertEqual(updates.updateSummary, .init(title: "Updatable updated", detail: "1.0.0 to 2.0.0", pluginID: pluginID))
        XCTAssertEqual(installedVersion, "2.0.0")
        let manifest = try XCTUnwrap(registry.package(for: pluginID)?.manifest)
        XCTAssertTrue(grants.allows(.writeClipboard, in: manifest))
        XCTAssertTrue(grants.allows(.readSelectedText, in: manifest))
        XCTAssertTrue(settings.privacy.missingAccess(of: manifest).isEmpty)
        let action = try ActionConfiguration(id: ActionID("run"), pluginID: pluginID,
                                             command: manifest.commands[0], input: .null)
        XCTAssertEqual(registry.availability(for: action), .available)
        XCTAssertEqual(updates.status(for: pluginID), .notChecked)
        let record = try XCTUnwrap(updates.history.first)
        XCTAssertEqual(record.pluginName, "Updatable")
        XCTAssertEqual(record.fromVersion, "1.0.0")
        XCTAssertEqual(record.toVersion, "2.0.0")
        XCTAssertEqual(record.date, now)
        XCTAssertNil(record.failure)
        XCTAssertTrue(updates.availableUpdates.isEmpty)
        XCTAssertEqual(PluginUpdatesModel(installed: { [] }, defaults: defaults).history, [record])
    }

    func testAnUpdateAskingForNothingNewIsAppliedOnceTheUserAsks() throws {
        try install(version: "1.0.0")
        try publish(version: "1.0.1")
        updates.checkForUpdate(pluginID)

        updates.update(pluginID)

        XCTAssertNil(settings.pluginInstaller.pendingInstallation)
        XCTAssertEqual(installedVersion, "1.0.1")
        XCTAssertNil(settings.pluginInstaller.installationResult)
        XCTAssertEqual(updates.updateSummary, .init(title: "Updatable updated", detail: "1.0.0 to 1.0.1", pluginID: pluginID))
    }

    func testAnOfferThatChangedAfterTheCheckIsRefusedRecordedAndSummarized() throws {
        try install(version: "1.0.0")
        try publish(version: "2.0.0")
        let apply = plugins.onApply
        plugins.onApply = { offer, agreed in
            try FileManager.default.removeItem(at: offer.packageURL.appendingPathComponent("manifest.json"))
            return try apply(offer, agreed)
        }
        updates.checkForUpdate(pluginID)

        updates.update(pluginID)

        XCTAssertEqual(installedVersion, "1.0.0")
        XCTAssertNil(settings.pluginInstaller.pendingInstallation)
        XCTAssertNil(settings.pluginInstaller.installationResult)
        XCTAssertEqual(updates.updateSummary, .init(
            title: "Updatable was not updated",
            detail: "The update no longer applies: The downloaded package changed. Check again.",
            pluginID: pluginID, hasFailure: true))
        let refusal = try XCTUnwrap(updates.history.first)
        XCTAssertEqual(refusal.fromVersion, "1.0.0")
        XCTAssertEqual(refusal.toVersion, "2.0.0")
        XCTAssertEqual(refusal.failure, "The update no longer applies: The downloaded package changed. Check again.")
        XCTAssertEqual(updates.status(for: pluginID), .notChecked, "A failed application lets the user check again")
    }

    func testAnIncompatibleLocalUpdateIsRefusedRecordedAndReported() throws {
        try install(version: "1.0.0")
        let requirement = "^\(HostVersion.current.major + 1).0.0"
        let source = try PluginReleaseFixture.package(
            PluginReleaseFixture.manifest(version: "2.0.0", engines: requirement), in: directory)

        settings.pluginInstaller.installPackage(at: source)

        XCTAssertEqual(installedVersion, "1.0.0")
        XCTAssertNil(settings.pluginInstaller.pendingInstallation)
        // The update summary reports the refusal, once.
        XCTAssertNil(settings.pluginInstaller.installationResult)
        XCTAssertEqual(updates.updateSummary?.title, "Updatable was not updated")
        let refusal = try XCTUnwrap(updates.history.first)
        XCTAssertEqual(refusal.toVersion, "2.0.0")
        XCTAssertTrue(try XCTUnwrap(refusal.failure).contains(requirement))
    }

    /// The new version runs, but the Menu Items it moved could not be saved.
    func testAnUpdateWhoseMovedMenuItemsCannotBeSavedIsStillAnUpdate() throws {
        try install(version: "1.0.0")
        let command = try XCTUnwrap(registry.package(for: pluginID)?.manifest.commands.first)
        let action = try ActionConfiguration(id: ActionID("run"), pluginID: pluginID, command: command, input: .null)
        settings.editor.restore(try HostConfiguration(actions: [action], menu: MenuConfiguration(slots: [
            .occupied(MenuItemConfiguration(primaryActionID: action.id))])))
        let error = CocoaError(.fileWriteNoPermission)
        settings.menuEditor.persistConfiguration = { _ in throw error }
        try publish(version: "1.1.0") {
            $0["commands"] = [["id": "updatable.go", "title": "Go", "execution": "javascript", "script": "run.js"]]
            $0["migrations"] = ["rename_commands": ["updatable.run": "updatable.go"]]
        }
        updates.checkForUpdate(pluginID)

        updates.update(pluginID)

        XCTAssertEqual(installedVersion, "1.1.0")
        XCTAssertEqual(updates.updateSummary, .init(
            title: "Updatable updated", detail: "Spinnet could not save settings: \(localizedFailure(error))",
            pluginID: pluginID, hasFailure: true))
        let entry = try XCTUnwrap(updates.history.first)
        XCTAssertEqual(entry.failure, localizedFailure(error))
        XCTAssertFalse(updates.needsRetry(entry), "There is no update left to retry")
        let menu = RecentPluginUpdates.menu(updates, actions: .init(icon: { _ in nil }, open: { _ in }))
        XCTAssertEqual(menu.items.compactMap { ($0.view as? HostMenuRow)?.content.news }, ["1.1.0"])
        let relaunched = PluginUpdatesModel(installed: { [] }, defaults: defaults)
        XCTAssertEqual(relaunched.updateSummary, updates.updateSummary)
    }

    func testUpdateHistoryKeepsOnlyTheTwentyMostRecentRecordsAcrossLaunches() throws {
        try install(version: "1.0.0")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var date = start
        updates.now = { date }
        let manifest = try XCTUnwrap(settings.menuEditor.editor.installedPlugins.manifest(pluginID))
        for index in 0..<21 {
            let next = try PluginManifestLoader.decode(JSONSerialization.data(
                withJSONObject: PluginReleaseFixture.manifest(version: "1.0.\(index + 1)")))
            updates.recordApplication(of: next, replacing: InstalledPlugin(manifest), .installed)
            date += 1
        }

        let restored = PluginUpdatesModel(installed: { [] }, defaults: defaults).history
        XCTAssertEqual(restored.count, 20)
        XCTAssertEqual(restored.first?.date, start + 20)
        XCTAssertEqual(restored.last?.date, start + 1)
    }

    func testTheSummaryCountsEachPluginOnceAndNamesFailures() throws {
        try install(version: "1.0.0")
        func record(_ name: String, _ version: String, error: Error? = nil) throws {
            var source = PluginReleaseFixture.manifest(version: version)
            source["id"] = "test." + name.lowercased()
            source["name"] = name
            let manifest = try PluginManifestLoader.decode(JSONSerialization.data(withJSONObject: source))
            updates.recordApplication(of: manifest, replacing: nil, error.map(PluginUpdateOutcome.notInstalled) ?? .installed)
        }
        try record("Spotify", "1.0.3", error: CocoaError(.fileWriteNoPermission))
        updates.updateSummaryShown()
        try record("Keep", "1.0.1")
        XCTAssertEqual(updates.updateSummary?.detail, "1.0.1", "The version it had is not always known")
        try record("Spotify", "1.0.3", error: CocoaError(.fileWriteNoPermission))
        try record("Spotify", "1.0.4")
        XCTAssertEqual(updates.updateSummary, .init(title: "2 Plugins updated", detail: "Keep 1.0.1, Spotify 1.0.4"))
        try record("Translator", "2.0.0", error: CocoaError(.fileWriteNoPermission))
        XCTAssertEqual(updates.updateSummary, .init(title: "Translator was not updated", detail: "Updated: Keep 1.0.1, Spotify 1.0.4", hasFailure: true))
    }

    func testASummaryOfSeveralUpdatesNamesThoseNotSaved() throws {
        try recordApplication(id: "test.keep", name: "Keep", version: "1.0.1")
        try recordApplication(id: "test.notes", name: "Notes", version: "1.1.0",
                              .installedWithoutSaving(CocoaError(.fileWriteNoPermission)))

        XCTAssertEqual(updates.updateSummary, .init(
            title: "2 Plugins updated", detail: "Spinnet could not save settings for Notes 1.1.0", hasFailure: true))
    }

    private func recordApplication(id: String, name: String, version: String, _ outcome: PluginUpdateOutcome = .installed) throws {
        var source = PluginReleaseFixture.manifest(id: id, version: version)
        source["name"] = name
        let manifest = try PluginManifestLoader.decode(JSONSerialization.data(withJSONObject: source))
        updates.recordApplication(of: manifest, replacing: nil, outcome)
    }

    /// A Plugin is its ID: its name can change, and another can share it.
    func testARenamedPluginIsSummarizedOnce() throws {
        try recordApplication(id: "test.notes", name: "Notes", version: "1.1.0")
        try recordApplication(id: "test.notes", name: "Quick Notes", version: "1.2.0")

        XCTAssertEqual(updates.updateSummary?.title, "Quick Notes updated")
    }

    func testTheSameFailureOfTwoPluginsWithOneNameIsRecordedForBoth() throws {
        let error = CocoaError(.fileWriteNoPermission)
        for id in ["test.first", "test.second", "test.second"] {
            try recordApplication(id: id, name: "Notes", version: "1.1.0", .notInstalled(error))
        }

        XCTAssertEqual(updates.history.map(\.pluginID), [PluginID("test.second"), PluginID("test.first")])
        XCTAssertEqual(updates.updateSummary?.title, "2 Plugins were not updated")
    }

    /// An earlier version recorded the name alone.
    func testARecordWithoutAnIDIsAboutThePluginOfThatName() throws {
        let error = CocoaError(.fileWriteNoPermission)
        let old = PluginUpdatesModel.Record(pluginName: "Notes", fromVersion: nil, toVersion: "1.1.0", date: Date(),
                                            failure: localizedFailure(error))
        defaults.set(try JSONEncoder().encode([old]), forKey: "plugin-updates.history")
        defaults.set(try JSONEncoder().encode([old]), forKey: "plugin-updates.unshown-summary")
        let updates = PluginUpdatesModel(installed: { [] }, defaults: defaults)
        var source = PluginReleaseFixture.manifest(id: "test.notes", version: "1.1.0")
        source["name"] = "Notes"
        let manifest = try PluginManifestLoader.decode(JSONSerialization.data(withJSONObject: source))

        updates.recordApplication(of: manifest, replacing: nil, .notInstalled(error))

        XCTAssertEqual(updates.history.count, 1)
        XCTAssertEqual(updates.updateSummary?.title, "Notes was not updated")
    }

    func testUnshownUpdatesWaitAcrossLaunchesUntilTheUserReadsOrDismissesThem() throws {
        try install(version: "1.0.0")
        try publish(version: "1.0.1")
        updates.checkForUpdate(pluginID)
        updates.update(pluginID)

        let relaunched = PluginUpdatesModel(installed: { [] }, defaults: defaults)
        XCTAssertEqual(relaunched.updateSummary, .init(title: "Updatable updated", detail: "1.0.0 to 1.0.1", pluginID: pluginID))

        relaunched.updateSummaryShown()

        XCTAssertNil(relaunched.updateSummary)
        XCTAssertNil(PluginUpdatesModel(installed: { [] }, defaults: defaults).updateSummary)
        XCTAssertEqual(relaunched.history.count, 1, "History is kept")
    }

    func testTurningSummariesOffDropsThePendingOneAndSummarizesNothingMore() throws {
        try install(version: "1.0.0")
        try publish(version: "1.0.1")
        updates.checkForUpdate(pluginID)
        updates.update(pluginID)
        XCTAssertNotNil(updates.updateSummary)

        updates.showsUpdateSummary = false

        XCTAssertNil(updates.updateSummary)
        try publish(version: "1.0.2")
        updates.checkForUpdate(pluginID)
        updates.update(pluginID)
        XCTAssertEqual(installedVersion, "1.0.2")
        XCTAssertNil(updates.updateSummary)
        XCTAssertEqual(updates.history.first?.toVersion, "1.0.2", "History still records it")
        XCTAssertFalse(PluginUpdatesModel(installed: { [] }, defaults: defaults).showsUpdateSummary)
    }

    func testARepeatedCheckFailureIsRecordedOnce() throws {
        try install(version: "1.0.0")
        updates.checkForUpdate(pluginID)
        updates.checkForUpdate(pluginID)

        XCTAssertEqual(updates.history.count, 1)
        XCTAssertEqual(updates.history.first?.failure, "Spinnet could not reach GitHub. Check your connection and try again.")
    }

    func testRefusalsAndFailuresShowTheirReasonAndTheInstalledVersionKeepsWorking() throws {
        try install(version: "1.0.0")

        updates.checkForUpdate(pluginID)
        XCTAssertEqual(updates.status(for: pluginID), .failed)
        XCTAssertEqual(updates.message(for: pluginID), "Spinnet could not reach GitHub. Check your connection and try again.")

        transport.answer(PluginReleaseFixture.tagsURL, status: 429, headers: [:])
        updates.checkForUpdate(pluginID)
        XCTAssertEqual(updates.message(for: pluginID), "GitHub's limit on update checks is reached. Try again later.")

        let tag = "\(pluginID.rawValue)/v1.1.0"
        try PluginReleaseFixture.publish([.init(tag: tag)], on: transport)
        transport.answer(PluginReleaseFixture.assetURL(tag: tag), body: try PluginReleaseFixture.zipped(
            PluginReleaseFixture.manifest(id: "com.example.impostor", version: "1.1.0"), in: directory))
        updates.checkForUpdate(pluginID)
        XCTAssertEqual(updates.status(for: pluginID), .refused)
        XCTAssertEqual(updates.message(for: pluginID),
                       "No acceptable update. 1.1.0: The package is a different Plugin, com.example.impostor.")
        XCTAssertEqual(updates.history.first?.toVersion, "1.1.0")
        XCTAssertEqual(updates.history.first?.failure, "The package is a different Plugin, com.example.impostor.")
        XCTAssertNil(settings.pluginInstaller.installationResult)

        try PluginReleaseFixture.publish([], on: transport)
        updates.checkForUpdate(pluginID)
        XCTAssertEqual(updates.status(for: pluginID), .upToDate)
        XCTAssertEqual(updates.message(for: pluginID), "1.0.0 is the latest version.")

        XCTAssertEqual(installedVersion, "1.0.0")
        XCTAssertTrue(registry.menuItemPreset(for: pluginID)?.isAvailable == true)
    }
}
