import SpinnetTestSupport
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

/// Installing, updating and removing a Plugin, and what follows each: Slot 1
/// opens a URL with the installed Fixture 1.0.0, and nothing is on disk.
final class PluginInstallerTests: XCTestCase {
    private var registry: PluginRegistry!
    private var editor: HostConfigurationEditor!
    private var menuEditor: MenuEditorModel!
    private var store: FakePluginStore!
    private var undo: HostUndoPresenter!
    private var installer: PluginInstaller!

    override func setUpWithError() throws {
        registry = PluginRegistry()
        editor = try MenuEditorModelTests.makeEditor(registry: registry)
        menuEditor = MenuEditorModel(editor: editor)
        undo = HostUndoPresenter()
        menuEditor.undo = undo
        store = FakePluginStore(registry: registry)
        installer = PluginInstaller(menuEditor: menuEditor)
        installer.store = store
    }

    override func tearDown() {
        undo.end()
    }

    private func makeManifest(_ id: String, name: String) throws -> PluginManifest {
        try PluginManifest(
            id: PluginID(id),
            name: name,
            version: "1.0.0",
            capabilities: [.readSelectedText, .writeClipboard],
            commands: [CommandDeclaration(id: CommandID("\(id).run"), title: "Run", hostServiceID: "open.url")]
        )
    }

    func testInstallingAsksTheUserToAllowTheRequestedAccessBeforeAnythingIsInstalled() throws {
        let manifest = try makeManifest("com.example.uppercase", name: "Uppercase")
        let source = URL(fileURLWithPath: "/tmp/Uppercase.spinnetplugin")
        store.onReview = { _ in
            PluginInstallationReview(manifest: manifest, requestedAccess: [.readSelectedText, .writeClipboard])
        }

        installer.installPackage(at: source)

        XCTAssertEqual(installer.pendingInstallation?.review.manifest, manifest)
        XCTAssertTrue(store.installed.isEmpty, "Nothing is installed until the user allows it")

        installer.confirmPendingInstallation()

        XCTAssertEqual(store.installed.map(\.source), [source])
        XCTAssertEqual(store.installed.first?.isAgreed, true)
        XCTAssertEqual(store.installed.first?.review.requestedAccess, [.readSelectedText, .writeClipboard])
        XCTAssertNil(installer.pendingInstallation)
        XCTAssertNil(installer.installationResult)
        XCTAssertEqual(undo.shown?.title, "Uppercase installed")
    }

    func testCancellingAnInstallInstallsNothing() throws {
        let manifest = try makeManifest("com.example.uppercase", name: "Uppercase")
        store.onReview = { _ in
            PluginInstallationReview(manifest: manifest, requestedAccess: [.readSelectedText])
        }

        installer.installPackage(at: URL(fileURLWithPath: "/tmp/Uppercase.spinnetplugin"))
        installer.cancelPendingInstallation()
        installer.confirmPendingInstallation()

        XCTAssertTrue(store.installed.isEmpty)
        XCTAssertNil(installer.pendingInstallation)
    }

    func testAPluginThatAsksForNoNewAccessInstallsStraightAway() throws {
        let manifest = try makeManifest("com.example.uppercase", name: "Uppercase")
        store.onReview = { _ in PluginInstallationReview(manifest: manifest, requestedAccess: []) }

        installer.installPackage(at: URL(fileURLWithPath: "/tmp/Uppercase.spinnetplugin"))

        XCTAssertEqual(store.installed.count, 1)
        XCTAssertNil(installer.pendingInstallation)
        XCTAssertNil(installer.installationResult)
        XCTAssertEqual(undo.shown?.title, "Uppercase installed")
    }

    private func fixture(version: String) throws -> PluginManifest {
        try PluginManifest(
            id: PluginID("com.spinnet.fixture"),
            name: "Fixture",
            version: version,
            commands: [CommandDeclaration(id: CommandID("fixture.open"), title: "Open URL", hostServiceID: "open.url")]
        )
    }

    func testUpdatingALocalPluginHandsTheVersionsToTheUpdateSummary() throws {
        let update = try fixture(version: "2.0.0")
        store.onReview = { _ in PluginInstallationReview(manifest: update, requestedAccess: []) }
        var recorded: (String?, String, PluginUpdateOutcome)?
        installer.onUpdate = { candidate, previous, outcome in recorded = (previous?.version, candidate.version, outcome) }

        installer.installPackage(at: URL(fileURLWithPath: "/tmp/Fixture.spinnetplugin"))

        XCTAssertNil(installer.installationResult)
        XCTAssertNil(installer.pendingInstallation)
        XCTAssertEqual(recorded?.0, "1.0.0")
        XCTAssertEqual(recorded?.1, "2.0.0")
        guard case .installed = recorded?.2 else { return XCTFail("The update is installed") }
    }

    /// Installing the same version again changes nothing a user can see, so
    /// the result is the only sign it happened, and it shows every time.
    func testInstallingTheSameVersionAgainIsReportedEveryTime() throws {
        let same = try fixture(version: "1.0.0")
        store.onReview = { _ in PluginInstallationReview(manifest: same, requestedAccess: []) }

        installer.installPackage(at: URL(fileURLWithPath: "/tmp/Fixture.spinnetplugin"))
        XCTAssertEqual(undo.shown?.title, "Fixture installed again")
        undo.tell("Something else")
        installer.installPackage(at: URL(fileURLWithPath: "/tmp/Fixture.spinnetplugin"))

        XCTAssertEqual(undo.shown?.title, "Fixture installed again")
        XCTAssertNil(undo.shown?.detail, "Nothing was away, so nothing is back")
    }

    /// Data kept through Plugin Removal is there again, and the toast says so.
    func testInstallingARemovedPluginAgainSaysItsDataIsBack() throws {
        let manifest = try makeManifest("com.example.uppercase", name: "Uppercase")
        installer.keptData = { _ in PluginKeptData(hasSettings: true, credentialCount: 1, bytes: 48_000) }
        store.onReview = { _ in PluginInstallationReview(manifest: manifest, requestedAccess: []) }

        installer.installPackage(at: URL(fileURLWithPath: "/tmp/Uppercase.spinnetplugin"))

        XCTAssertEqual(undo.shown?.title, "Uppercase installed")
        XCTAssertEqual(undo.shown?.detail, "Its settings and API key are back")
    }

    /// Installing from the Library goes through the real installation store,
    /// so the message is the one a user sees for a Plugin written against a
    /// newer Documented Plugin Interface. Every result is an alert, because
    /// the Library's own message sits below the fold.
    func testInstallingAPluginThatNeedsANewerHostTellsTheUserToUpdateSpinnet() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let registry = PluginRegistry()
        installer.store = InstalledPluginFiles(PluginInstallationStore(
            directory: directory.appendingPathComponent("Plugins"), registry: registry,
            grants: PluginCapabilityGrantStore(), persistGrants: {}
        ), registry: registry)
        let source = directory.appendingPathComponent("Newer.spinnetplugin")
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

        installer.installPackage(at: source)

        XCTAssertNil(installer.pendingInstallation)
        XCTAssertEqual(installer.installationResult, PluginInstallationResult(
            title: "Plugin Not Installed",
            message: "Newer requires Spinnet \(required), but this Host is \(HostVersion.current). Install a compatible Plugin revision or a Spinnet version in that range."
        ))
    }

    func testRemovalNamesEverySlotThatUsesThePlugin() throws {
        installer.keptData = { _ in PluginKeptData(hasSettings: true) }
        let used = PluginID("com.spinnet.fixture")

        installer.requestRemoval(of: used)
        XCTAssertEqual(installer.removalConsequence, "Slot 1 becomes unavailable")

        installer.cancelRemoval()
        XCTAssertTrue(menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 2))
        installer.requestRemoval(of: used)
        XCTAssertEqual(installer.removalConsequence, "Slots 1 and 3 become unavailable")
    }

    func testRemovalSaysNothingAboutTheMenuWhenNoMenuItemUsesThePlugin() throws {
        installer.keptData = { _ in PluginKeptData(hasSettings: true) }
        let unused = try makeManifest("com.example.unused", name: "Unused")
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/unused"), manifest: unused))

        installer.requestRemoval(of: unused.id)

        XCTAssertEqual(installer.pendingRemoval?.pluginID, unused.id)
        XCTAssertNil(installer.removalConsequence)
    }

    /// With nothing kept there is nothing to ask: the Plugin goes at once and
    /// Undo takes it back.
    func testRemovingAPluginThatKeepsNothingGoesStraightThroughAndCanBeUndone() throws {
        var undone = 0, discarded = 0
        store.onRemove = { _, _ in HostUndoSteps(undo: { undone += 1 }, discard: { discarded += 1 }) }
        let preset = try XCTUnwrap(editor.installedPlugins.menuItemPresets.first)
        let menuBefore = editor.configuration.menu

        installer.requestRemoval(of: preset.pluginID)

        XCTAssertEqual(store.removed, [preset.pluginID])
        XCTAssertEqual(store.keptData, [false])
        XCTAssertNil(installer.pendingRemoval)
        XCTAssertEqual(editor.configuration.menu, menuBefore)
        XCTAssertTrue(undo.isOffering)
        XCTAssertEqual(undo.shown?.title, "\(preset.name) removed")
        XCTAssertEqual(undo.shown?.detail, "Slot 1 is unavailable")
        undo.undo()
        XCTAssertEqual([undone, discarded], [1, 0])
        XCTAssertFalse(undo.isOffering)
    }

    func testCancellingAPluginRemovalRemovesNothing() throws {
        installer.keptData = { _ in PluginKeptData(hasSettings: true) }
        let preset = try XCTUnwrap(editor.installedPlugins.menuItemPresets.first)

        installer.requestRemoval(of: preset.pluginID)
        XCTAssertEqual(installer.pendingRemoval?.pluginID, preset.pluginID)
        installer.cancelRemoval()
        installer.confirmRemoval(keepingData: true)

        XCTAssertTrue(store.removed.isEmpty)
        XCTAssertNil(installer.pendingRemoval)
    }

    func testRemovalPassesOnWhetherTheDataIsKept() throws {
        let id = PluginID("com.spinnet.fixture")
        installer.keptData = { _ in PluginKeptData(bytes: 48_000) }
        for keep in [true, false] {
            if !keep { try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/fixture"), manifest: fixture(version: "1.0.0"))) }
            installer.requestRemoval(of: id)
            XCTAssertEqual(store.removed.count, keep ? 0 : 1, "Its data waits for the answer")
            installer.confirmRemoval(keepingData: keep)
        }
        XCTAssertEqual(store.removed, [id, id])
        XCTAssertEqual(store.keptData, [true, false])
    }

    /// A removal that fails says so, and never looks like one that worked.
    func testAFailedRemovalIsToldAndOffersNoUndo() throws {
        struct Refused: LocalizedError { var errorDescription: String? { "The package is in use." } }
        store.onRemove = { _, _ in throw Refused() }
        let preset = try XCTUnwrap(editor.installedPlugins.menuItemPresets.first)

        installer.requestRemoval(of: preset.pluginID)

        XCTAssertFalse(undo.isOffering)
        XCTAssertEqual(undo.shown?.title, "\(preset.name) was not removed")
        XCTAssertEqual(undo.shown?.detail, "The package is in use.")
    }

    /// Open URL runs a Host Command, and is still a Plugin the user may remove.
    func testThePluginsThatRunHostCommandsCanBeRemovedLikeAnyOther() throws {
        for package in try OfficialPluginFixtures.hostCommandPlugins() { try registry.register(package) }
        let openURL = try XCTUnwrap(editor.installedPlugins.menuItemPresets.first { $0.name == "Open URL" })

        installer.requestRemoval(of: openURL.pluginID)

        XCTAssertEqual(store.removed, [PluginID("com.spinnet.builtin.open-url")])
    }

    // MARK: What follows a change

    /// The Menu and every page that shows Plugins hear of each change, of one
    /// that failed halfway and of one taken back too.
    func testEveryChangeIsFollowedUp() throws {
        var menu = 0, pages = 0
        installer.onChange = { menu += 1 }
        let observation = installer.$revision.dropFirst().sink { _ in pages += 1 }
        defer { observation.cancel() }
        func assertFollowed(_ change: String, line: UInt = #line, _ work: () throws -> Void) rethrows {
            let before = [menu, pages]
            try work()
            XCTAssertEqual([menu, pages], before.map { $0 + 1 }, change, line: line)
        }
        let id = PluginID("com.spinnet.fixture"), url = URL(fileURLWithPath: "/tmp/Fixture.spinnetplugin")
        let same = try fixture(version: "1.0.0"), next = try fixture(version: "2.0.0")
        let steps = HostUndoSteps(undo: {}, discard: {})

        store.onReview = { _ in PluginInstallationReview(manifest: same, requestedAccess: []) }
        assertFollowed("install") { installer.installPackage(at: url) }
        store.onReview = { _ in PluginInstallationReview(manifest: next, requestedAccess: []) }
        assertFollowed("update from a file") { installer.installPackage(at: url) }
        assertFollowed("offered update") {
            installer.installUpdate(PluginUpdateOffer(tag: "v2", manifest: next,
                                                      review: .init(manifest: next, requestedAccess: []), packageURL: url))
        }
        try assertFollowed("agreement") { try installer.agree(to: next) }
        store.onClearData = { _ in steps }
        var cleared: HostUndoSteps?
        try assertFollowed("cleared data") { cleared = try installer.clearData(of: id) }
        try assertFollowed("cleared data taken back") { try XCTUnwrap(cleared).undo() }
        store.onRemove = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        assertFollowed("failed removal") { installer.requestRemoval(of: id) }
        store.onRemove = { _, _ in steps }
        assertFollowed("removal") { installer.requestRemoval(of: id) }
        assertFollowed("removal taken back") { undo.undo() }
    }

    /// The saved Actions of the version before move at once, as they would at
    /// the next launch, and the Menu saves them.
    func testAnUpdateMovesAndSavesWhatItsEarlierVersionLeft() throws {
        let (update, moved) = try migratingUpdate()
        var saved: [HostConfiguration] = [], shown: [HostConfiguration] = [], outcome: PluginUpdateOutcome?
        menuEditor.persistConfiguration = { saved.append($0) }
        menuEditor.onConfigurationSaved = { shown.append($0) }
        installer.onUpdate = { outcome = $2 }

        installer.installUpdate(update)

        guard case .installed = outcome else { return XCTFail("The update is installed") }
        XCTAssertEqual(editor.configuration.actions.map(\.commandID), [moved])
        XCTAssertEqual(saved, [editor.configuration])
        XCTAssertEqual(shown, [editor.configuration])
        installer.installUpdate(update)
        XCTAssertEqual(saved.count, 1, "Nothing is left to move")
    }

    /// Undo and Redo return to whole Menus; an update moves the Actions in
    /// those too, or either would bring back a Command that is gone.
    func testUndoAndRedoAfterAnUpdateKeepTheMovedActions() throws {
        let (update, moved) = try migratingUpdate()
        let index = editor.configuration.menu.slots.count
        menuEditor.addEmptySlot()
        XCTAssertTrue(menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: index))
        menuEditor.editingMenuIndex = nil
        XCTAssertEqual(editor.configuration.actions.count, 2)

        installer.installUpdate(update)
        menuEditor.undoSlotEdit()

        XCTAssertNil(editor.configuration.menu.slots[index].item)
        XCTAssertEqual(editor.configuration.actions.map(\.commandID), [moved], "Undo")
        menuEditor.redoSlotEdit()
        XCTAssertEqual(editor.configuration.actions.map(\.commandID), [moved, moved], "Redo")
    }

    func testAnUpdateWhoseMovedActionsCannotBeSavedSaysSo() throws {
        let (update, moved) = try migratingUpdate()
        menuEditor.persistConfiguration = { _ in throw CocoaError(.fileWriteNoPermission) }
        var outcome: PluginUpdateOutcome?
        installer.onUpdate = { outcome = $2 }

        installer.installUpdate(update)

        guard case .installedWithoutSaving = outcome else { return XCTFail("It is installed, but not all of it is saved") }
        XCTAssertEqual(editor.configuration.actions.map(\.commandID), [moved], "The new version runs its own Command until then")
    }

    /// Fixture 2.0.0, whose `migrations` move Slot 1's Action to a new Command.
    private func migratingUpdate() throws -> (PluginUpdateOffer, CommandID) {
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.fixture"), name: "Fixture", version: "2.0.0", capabilities: [.openURL],
            commands: [CommandDeclaration(id: CommandID("fixture.visit"), title: "Visit", hostServiceID: "open.url")],
            migrations: PluginMigrations(renamedCommands: [CommandID("fixture.open"): CommandID("fixture.visit")])
        )
        return (PluginUpdateOffer(tag: "v2", manifest: manifest, review: .init(manifest: manifest, requestedAccess: []),
                                  packageURL: URL(fileURLWithPath: "/tmp/Fixture.spinnetplugin")), CommandID("fixture.visit"))
    }
}
