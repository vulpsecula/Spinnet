import AppKit
@testable import SpinnetCore
import SpinnetTestSupport
import XCTest
@testable import SpinnetHost

final class OfficialPluginInstallTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suite: String!
    private var grants: PluginCapabilityGrantStore!
    private var registry: PluginRegistry!
    private var store: PluginInstallationStore!
    private var transport: RecordedGitHubTransport!
    private var editor: HostConfigurationEditor!
    private var settings: SettingsWindowModel!

    private let repository = "vulpsecula/SpinnetPlugins"
    private let starterNames = ["Open Application", "Open URL", "Screenshot", "Clipboard History", "Finder",
                                "Go to Directory", "Smart Jump", "Window Position"]

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        suite = TestDefaults.suite("OfficialPluginInstall")
        defaults = TestDefaults.open(suite)
        grants = PluginCapabilityGrantStore()
        registry = PluginRegistry(grantStore: grants)
        store = PluginInstallationStore(directory: directory.appendingPathComponent("Installed"),
                                        registry: registry, grants: grants, persistGrants: {})
        transport = RecordedGitHubTransport()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }

    private func launch(slots: Int = 2) throws {
        let updater = PluginUpdater(store: store, registry: registry, transport: transport,
                                    downloads: directory.appendingPathComponent("Downloads"))
        editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
            actions: [], menu: MenuConfiguration(slots: Array(repeating: .empty, count: slots))))
        settings = SettingsWindowModel(editor: editor, metadata: .current, capabilityGrantStore: grants,
                                       defaults: defaults, accessibilityPermissionCheck: { true },
                                       mouseInputConflictCheck: { _ in [] })
        settings.pluginInstaller.store = InstalledPluginFiles(store: store, updater: updater)
        settings.officialPlugins.lookUpRelease = { try updater.newestRelease(of: $0.id, named: $0.name, from: $0.updateSource) }
        settings.officialPlugins.runInBackground = { $0() }
        settings.officialPlugins.deliver = { $0() }
        settings.openAtLaunch()
    }

    private var official: OfficialPluginInstallModel { settings.officialPlugins }

    private func shownGuide() -> Set<String> {
        let (window, view) = mountWelcomeGuide(settings)
        defer { window.close() }
        return shownTexts(in: view)
    }

    private func plugin(named name: String) throws -> OfficialPlugin {
        try XCTUnwrap(official.plugins.first { $0.name == name }, name)
    }

    private func id(_ name: String) throws -> PluginID { try plugin(named: name).id }

    private var installedNames: Set<String> { Set(registry.manifests().map(\.name)) }

    private func toOfficialStep() {
        while settings.welcomeGuide.step != .officialPlugins { settings.welcomeGuide.next() }
    }

    private func publish(_ name: String) throws {
        let fixture = try OfficialPluginFixtures.named(name)
        let id = fixture.manifest.id.rawValue, version = fixture.manifest.version
        let package = directory.appendingPathComponent(UUID().uuidString)
            .appendingPathComponent(fixture.rootURL.lastPathComponent)
        try FileManager.default.createDirectory(at: package.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture.rootURL, to: package)
        let manifestURL = package.appendingPathComponent("manifest.json")
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest["update_source"] = ["github": repository]
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
        let archive = package.deletingLastPathComponent().appendingPathComponent("package.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", package.path, archive.path]
        try ditto.run()
        ditto.waitUntilExit()

        let tag = "\(id)/v\(version)"
        let asset = "https://github.com/\(repository)/releases/download/\(tag)/\(id).spinnetplugin.zip"
        transport.answer("https://api.github.com/repos/\(repository)/git/matching-refs/tags/\(id)/v",
                         body: try JSONSerialization.data(withJSONObject: [["ref": "refs/tags/\(tag)"]]))
        transport.answer("https://api.github.com/repos/\(repository)/releases/tags/\(tag)",
                         body: try JSONSerialization.data(withJSONObject: [
                            "tag_name": tag, "draft": false, "prerelease": false,
                            "assets": [["name": "\(id).spinnetplugin.zip", "browser_download_url": asset]]
                         ] as [String: Any]))
        transport.answer(asset, body: try Data(contentsOf: archive))
    }

    func testTheGuideOffersEveryOfficialPluginWithTheStarterSetChecked() throws {
        try launch()
        toOfficialStep()

        XCTAssertEqual(Dictionary(uniqueKeysWithValues: official.plugins.map { ($0.id, $0.name) }),
                       Dictionary(uniqueKeysWithValues: try OfficialPluginFixtures.all().map { ($0.manifest.id, $0.manifest.name) }),
                       "Every Official Plugin is offered under its own identity and name")
        for plugin in official.plugins {
            XCTAssertEqual(plugin.updateSource.github, repository)
            XCTAssertFalse(plugin.summary.isEmpty, plugin.name)
            XCTAssertEqual(official.state(for: plugin.id), .notInstalled)
        }
        XCTAssertEqual(Set(official.plugins.filter { official.isSelected($0.id) }.map(\.name)), Set(starterNames))
        XCTAssertTrue(shownGuide().contains("Install & Continue"),
                      "Continue installs what is checked; there is no separate Install button")
        XCTAssertFalse(shownGuide().contains("You can revoke access later in Plugin Settings."))
        XCTAssertTrue(shownGuide().contains("Window Position"))
        XCTAssertEqual(transport.requests, [], "Showing the step asks nothing of GitHub")
    }

    func testContinueInstallsEachNewestVersionWithItsAccess() throws {
        for name in starterNames { try publish(name) }
        try launch()
        toOfficialStep()

        settings.continueWelcomeGuide()

        XCTAssertTrue(official.pendingReview.isEmpty, "Recommended Plugins install without a sheet")
        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin)
        XCTAssertEqual(installedNames, Set(starterNames))
        XCTAssertEqual(store.installationSource(for: try id("Smart Jump")), .github(try PluginUpdateSource(github: repository)))
        for name in starterNames { XCTAssertEqual(official.state(for: try id(name)), .installed, name) }
        let smartJump = try OfficialPluginFixtures.named("Smart Jump").manifest
        XCTAssertEqual(registry.package(for: smartJump.id)?.manifest.version, smartJump.version)
        XCTAssertTrue(smartJump.capabilities.allSatisfy { grants.allows($0, in: smartJump) })
        XCTAssertEqual(settings.pluginInstaller.installationResult, nil, "The guide shows progress in its own rows")
    }

    func testOnlyOtherPluginsAreAskedAboutAndCancelInstallsNothing() throws {
        try publish("Copy Selected Text")
        try offerStarterPlugins()
        official.setSelected(true, for: try id("Copy Selected Text"))
        let checked = Set(starterNames + ["Copy Selected Text"])

        settings.continueWelcomeGuide()
        XCTAssertEqual(official.pendingReview.map(\.review.manifest.name), ["Copy Selected Text"])
        XCTAssertTrue(installedNames.isEmpty)
        official.cancelReview()
        XCTAssertTrue(official.pendingReview.isEmpty)
        XCTAssertFalse(official.hasInstallsUnderWay)
        XCTAssertEqual(settings.welcomeGuide.step, .officialPlugins)
        XCTAssertEqual(Set(official.plugins.filter { official.isSelected($0.id) }.map(\.name)), checked)
        XCTAssertTrue(installedNames.isEmpty)
        XCTAssertTrue(grants.allConsents.isEmpty)

        settings.continueWelcomeGuide()
        official.confirmReview()
        XCTAssertEqual(installedNames, checked)
        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin)
    }

    func testMissingExternalAppInTheGuideCanBeReviewedAndInstalled() throws {
        try publish("Spotify")
        try launch()
        toOfficialStep()
        let spotify = try id("Spotify")
        for plugin in official.plugins { official.setSelected(plugin.id == spotify, for: plugin.id) }

        settings.continueWelcomeGuide()

        let pending = try XCTUnwrap(official.pendingReview.first)
        let note = try XCTUnwrap(pending.review.unmetPrerequisites.first)
        XCTAssertEqual(note.kind, .externalApp(bundleID: "com.spotify.client", displayName: "Spotify"))
        XCTAssertEqual(note.commandIDs.count, 9)
        XCTAssertTrue(official.hasInstallsUnderWay)
        XCTAssertTrue(installedNames.isEmpty)

        official.confirmReview()

        XCTAssertEqual(installedNames, ["Spotify"])
        XCTAssertEqual(registry.menuItemPreset(for: spotify)?.unavailableReason, .externalAppMissing("Spotify"))
        XCTAssertTrue(official.pendingReview.isEmpty)
        XCTAssertFalse(official.hasInstallsUnderWay)
    }

    func testWithNothingCheckedContinueOnlyContinues() throws {
        try launch()
        toOfficialStep()
        for plugin in official.plugins { official.setSelected(false, for: plugin.id) }

        XCTAssertEqual(official.continueTitle, "Continue")
        settings.continueWelcomeGuide()

        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin)
        XCTAssertEqual(transport.requests, [])
        XCTAssertFalse(settings.offersStarterMenu, "Nothing of the Starter Menu was installed")
        XCTAssertFalse(shownGuide().contains("The Menu starts with"))
    }

    func testOfflineEachPluginFailsOnItsOwnAndRetryInstallsIt() throws {
        try launch()
        toOfficialStep()
        let screenshot = try id("Screenshot")

        official.installSelected()

        for name in starterNames {
            guard case .failed(let message) = official.state(for: try id(name)) else {
                return XCTFail("\(name) is \(official.state(for: try id(name)))")
            }
            XCTAssertEqual(message, "Spinnet could not reach GitHub. Check your connection and try again.")
        }
        XCTAssertTrue(shownGuide().contains("Retry Screenshot"))
        XCTAssertEqual(installedNames, [])

        try publish("Screenshot")
        official.retry(screenshot)

        XCTAssertEqual(official.state(for: screenshot), .installed)
        XCTAssertEqual(installedNames, ["Screenshot"])
        guard case .failed = official.state(for: try id("Smart Jump")) else { return XCTFail("Smart Jump is not retried") }

        settings.welcomeGuide.next()
        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin)
    }

    func testAPluginWithNoAcceptableReleaseSaysWhy() throws {
        try launch()
        toOfficialStep()
        let screenshot = try id("Screenshot")
        for name in starterNames where name != "Screenshot" { official.setSelected(false, for: try id(name)) }
        transport.answer("https://api.github.com/repos/\(repository)/git/matching-refs/tags/\(screenshot.rawValue)/v",
                         body: try JSONSerialization.data(withJSONObject: [[String: Any]]()))

        official.installSelected()

        XCTAssertEqual(official.state(for: screenshot), .failed("SpinnetPlugins has no release of Screenshot that Spinnet can install."))
    }

    func testARefusedReleaseSaysWhyInTheInterfaceLanguage() throws {
        try launch()
        toOfficialStep()
        let screenshot = try id("Screenshot")
        for name in starterNames where name != "Screenshot" { official.setSelected(false, for: try id(name)) }
        transport.answer("https://api.github.com/repos/\(repository)/git/matching-refs/tags/\(screenshot.rawValue)/v",
                         body: try JSONSerialization.data(withJSONObject: [["ref": "refs/tags/\(screenshot.rawValue)/vnext"]]))

        official.installSelected()
        XCTAssertEqual(official.state(for: screenshot), .failed("SpinnetPlugins has no release of Screenshot that Spinnet can install. "
            + "next was refused: The release tag does not name a SemVer version."))

        try HostLocalization.withLanguage(.simplifiedChinese) { official.retry(screenshot) }
        XCTAssertEqual(official.state(for: screenshot), .failed("SpinnetPlugins 中没有 Spinnet 可以安装的截图版本。"
            + "next 被拒：发布标签未指明 SemVer 版本。"))
    }

    func testClosingTheGuideDropsDownloadsAndAReview() throws {
        try offerStarterPlugins()
        var held: [() -> Void] = []
        official.runInBackground = { held.append($0) }
        settings.continueWelcomeGuide()
        XCTAssertTrue(official.hasInstallsUnderWay)
        XCTAssertEqual(settings.welcomeGuide.step, .officialPlugins)
        XCTAssertEqual(held.count, starterNames.count)
        held.removeFirst()()
        XCTAssertTrue(official.pendingReview.isEmpty)
        settings.welcomeGuide.skip()
        for work in held { work() }
        XCTAssertFalse(official.hasInstallsUnderWay)
        XCTAssertTrue(official.pendingReview.isEmpty)
        XCTAssertTrue(installedNames.isEmpty)

        settings.openWelcomeGuide()
        toOfficialStep()
        official.runInBackground = { $0() }
        try publish("Copy Selected Text")
        official.setSelected(true, for: try id("Copy Selected Text"))
        settings.continueWelcomeGuide()
        XCTAssertFalse(official.pendingReview.isEmpty)
        settings.welcomeGuide.skip()
        official.confirmReview()
        XCTAssertTrue(official.pendingReview.isEmpty)
        XCTAssertTrue(installedNames.isEmpty)
    }

    func testAnInstalledOfficialPluginIsShownInstalledAndNotDownloadedAgain() throws {
        try store.installAgreeing(from: try OfficialPluginFixtures.named("Cut").rootURL)
        try publish("Paste")
        try launch()
        settings.openWelcomeGuide()
        toOfficialStep()
        let cut = try id("Cut")
        for plugin in official.plugins where plugin.name != "Paste" && plugin.id != cut {
            official.setSelected(false, for: plugin.id)
        }
        official.setSelected(true, for: try id("Paste"))

        XCTAssertEqual(official.state(for: cut), .installed)
        XCTAssertFalse(official.isSelected(cut))
        official.setSelected(true, for: cut)
        official.installSelected()
        official.confirmReview()

        XCTAssertEqual(official.state(for: try id("Paste")), .installed)
        XCTAssertFalse(transport.requestedURLs.contains { $0.contains(cut.rawValue) }, "\(transport.requestedURLs)")
    }

    private func pluginIDs(inSlotsOf configuration: HostConfiguration) -> [String?] {
        configuration.menu.slots.map { slot in
            slot.item.flatMap { item in configuration.actions.first { $0.id == item.primaryActionID }?.pluginID.rawValue }
        }
    }

    private func offerStarterPlugins(slots: Int = 8) throws {
        for name in starterNames { try publish(name) }
        try launch(slots: slots)
        toOfficialStep()
    }

    private let placedStarterMenu = [
        "com.spinnet.builtin.screenshot", "com.spinnet.clipboard-history", "com.spinnet.window-position",
        nil, nil, nil, nil, nil,
    ]

    func testTheStarterMenuFillsEmptySlotsWithReadyToUsePresetsInOrder() throws {
        try offerStarterPlugins()
        XCTAssertTrue(settings.offersStarterMenu)
        XCTAssertTrue(shownGuide().isSuperset(of: ["The Menu starts with", "Starter Menu"]))
        XCTAssertEqual(settings.welcomeGuide.menuStart, .starterMenu, "The Starter Menu is the suggested start")
        XCTAssertEqual(settings.welcomeGuideStageSlots.map(\.presentation.title),
                       ["Screenshot", "Clipboard History", "Window Position"] + Array(repeating: "Empty Slot", count: 5),
                       "The stage shows the Menu before anything is installed")

        settings.continueWelcomeGuide()

        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin)
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), placedStarterMenu)
        XCTAssertEqual(settings.welcomeGuideMenu, WelcomeGuideMenu(slotCount: 8, isEmpty: false))
        settings.welcomeGuide.complete()
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), placedStarterMenu)
        XCTAssertNil(settings.menuEditor.editingMenuIndex, "No Configuration Sheet opens")
        XCTAssertEqual(settings.page, .menu)

        settings.menuEditor.undoSlotEdit()
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), Array(repeating: nil, count: 8),
                       "One undo takes the whole Starter Menu back")
    }

    func testTheStarterMenuStopsWhenTheSlotsAreFull() throws {
        try offerStarterPlugins(slots: 2)
        settings.continueWelcomeGuide()
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration),
                       ["com.spinnet.builtin.screenshot", "com.spinnet.clipboard-history"])
    }

    func testChoosingAnEmptyMenuPlacesNothing() throws {
        try offerStarterPlugins()
        let menu = editor.configuration

        settings.welcomeGuide.menuStart = .empty
        XCTAssertTrue(settings.welcomeGuideStageSlots.allSatisfy(\.presentation.isEmpty))
        settings.continueWelcomeGuide()
        settings.welcomeGuide.complete()

        XCTAssertEqual(editor.configuration, menu)
        XCTAssertEqual(settings.page, .menu)
    }

    func testAMenuThatAlreadyHasAMenuItemIsNotOfferedTheStarterMenu() throws {
        try store.installAgreeing(from: try OfficialPluginFixtures.named("Paste").rootURL)
        try offerStarterPlugins()
        settings.openWelcomeGuide()
        toOfficialStep()
        XCTAssertTrue(settings.menuEditor.placePreset(pluginID: "com.spinnet.builtin.paste", at: 3))
        let menu = editor.configuration

        XCTAssertFalse(settings.offersStarterMenu)
        XCTAssertFalse(shownGuide().contains("The Menu starts with"))
        settings.continueWelcomeGuide()
        settings.welcomeGuide.complete()
        XCTAssertEqual(editor.configuration, menu)
    }

    func testReopeningTheGuideSuggestsTheStarterMenuAgain() throws {
        try offerStarterPlugins()
        settings.welcomeGuide.menuStart = .empty
        settings.continueWelcomeGuide()
        settings.welcomeGuide.complete()

        settings.openWelcomeGuide()
        toOfficialStep()
        XCTAssertEqual(settings.welcomeGuide.menuStart, .starterMenu)
        XCTAssertTrue(settings.offersStarterMenu)
        settings.continueWelcomeGuide()
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), placedStarterMenu)
    }

    func testTheStarterMenuIsPlacedOnceTheInstallsAreDoneAndARetriedPluginJoinsIt() throws {
        for name in starterNames where name != "Clipboard History" { try publish(name) }
        try launch(slots: 8)
        toOfficialStep()
        var held: [() -> Void] = []
        official.runInBackground = { held.append($0) }

        settings.continueWelcomeGuide()
        XCTAssertEqual(settings.welcomeGuide.step, .officialPlugins)
        XCTAssertTrue(settings.welcomeGuideMenu.isEmpty, "Nothing is placed while installs are under way")

        for work in held { work() }
        XCTAssertEqual(official.failedNames, ["Clipboard History"])
        XCTAssertEqual(installedNames, Set(starterNames).subtracting(["Clipboard History"]))
        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin)
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), [
            "com.spinnet.builtin.screenshot", "com.spinnet.window-position", nil, nil, nil, nil, nil, nil,
        ])

        settings.welcomeGuide.back()
        official.runInBackground = { $0() }
        try publish("Clipboard History")
        official.retry(try id("Clipboard History"))
        settings.continueWelcomeGuide()
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), [
            "com.spinnet.builtin.screenshot", "com.spinnet.window-position", "com.spinnet.clipboard-history",
            nil, nil, nil, nil, nil,
        ])
    }

    func testThePluginOfTheAddAPluginStepInstallsAloneAndStaysOnTheStep() throws {
        try publish("Smart Jump")
        try launch(slots: 3)
        toOfficialStep()
        for plugin in official.plugins { official.setSelected(false, for: plugin.id) }
        settings.continueWelcomeGuide()
        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin)

        official.install(OfficialPlugin.smartJump)
        XCTAssertTrue(official.pendingReview.isEmpty, "A recommended Plugin installs without a sheet")
        XCTAssertEqual(installedNames, ["Smart Jump"])
        XCTAssertEqual(settings.welcomeGuide.step, .addPlugin, "The user still drags it onto the Menu")
        XCTAssertNil(settings.welcomeGuideMenu.openLinkSlot, "Installing places nothing")

        XCTAssertTrue(settings.addToMenuInWelcomeGuide(OfficialPlugin.smartJump, at: 1))
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), [nil, OfficialPlugin.smartJump.rawValue, nil])
        XCTAssertFalse(settings.addToMenuInWelcomeGuide(OfficialPlugin.smartJump, at: 1), "The guide replaces nothing")
        XCTAssertEqual(settings.welcomeGuideMenu.practiceParts(accessibilityGranted: true), [.selectText, .openMenu, .openLink])
        XCTAssertEqual(settings.welcomeGuideMenu.practiceParts(accessibilityGranted: false), [.openMenu])
    }

    func testLeavingTheAddAPluginStepDropsWhatItStillDownloads() throws {
        try publish("Smart Jump")
        try launch(slots: 3)
        settings.welcomeGuide.next()
        while settings.welcomeGuide.step != .addPlugin { settings.welcomeGuide.next() }
        var held: [() -> Void] = []
        official.runInBackground = { held.append($0) }
        official.install(OfficialPlugin.smartJump)
        XCTAssertTrue(official.hasInstallsUnderWay)

        settings.welcomeGuide.next()
        XCTAssertFalse(official.hasInstallsUnderWay)
        for work in held { work() }
        XCTAssertTrue(official.pendingReview.isEmpty, "A review never opens on another step")
        XCTAssertTrue(installedNames.isEmpty)
    }

    func testAFullMenuTakesThePluginInANewSlot() throws {
        for name in ["Paste", "Smart Jump"] { try store.installAgreeing(from: try OfficialPluginFixtures.named(name).rootURL) }
        try launch(slots: 1)
        XCTAssertTrue(settings.menuEditor.placePreset(pluginID: OfficialPlugin.paste.rawValue, at: 0))
        XCTAssertTrue(settings.addToMenuInWelcomeGuide(OfficialPlugin.smartJump))
        XCTAssertEqual(pluginIDs(inSlotsOf: editor.configuration), [OfficialPlugin.paste.rawValue, OfficialPlugin.smartJump.rawValue])
    }

    @MainActor
    func testTheGuideCanLoadItsSymbolsOnThisMac() {
        for plugin in OfficialPlugin.all {
            guard let symbol = plugin.symbolName else { continue }
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), plugin.name)
        }
    }

    func testTheGuideShowsEachPluginAsItsPackageDoes() throws {
        let frozen = Dictionary(uniqueKeysWithValues: try OfficialPluginFixtures.all().map { ($0.manifest.id, $0.manifest) })
        XCTAssertEqual(Set(OfficialPlugin.all.map(\.id)), Set(frozen.keys))
        for plugin in OfficialPlugin.all { XCTAssertEqual(plugin.name, frozen[plugin.id]?.name) }

        let checkout = TestRepository.root.deletingLastPathComponent().appendingPathComponent("SpinnetPlugins/Plugins", isDirectory: true)
        let packages = ((try? FileManager.default.contentsOfDirectory(at: checkout, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "spinnetplugin" }.compactMap { try? PluginManifestLoader.load(packageAt: $0) }
        try XCTSkipIf(packages.isEmpty, "No SpinnetPlugins checkout beside this repository")
        for package in packages {
            guard let plugin = OfficialPlugin.all.first(where: { $0.id == package.manifest.id }) else { continue }
            XCTAssertEqual(plugin.symbolName, package.manifest.identityIcon?.symbolName, plugin.name)
        }
    }
}
