import SpinnetTestSupport
import AppKit
import Carbon
@testable import SpinnetCore
import UniformTypeIdentifiers
import XCTest
@testable import SpinnetHost

final class MenuEditorWorkflowTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    func testSetupRequiredPresetStaysEmptyUntilValidConfigurationIsSaved() throws {
        let registry = PluginRegistry()
        let packages = try OfficialPluginFixtures.hostCommandPlugins()
        for package in packages { try registry.register(package) }
        let configuration = try HostConfiguration(
            actions: [],
            menu: MenuConfiguration(slots: [.empty])
        )
        let model = SettingsWindowModel(
            editor: HostConfigurationEditor(registry: registry, configuration: configuration),
            metadata: .current,
            accessibilityPermissionCheck: { true },
            mouseInputConflictCheck: { _ in [] }
        )
        let applicationPreset = try XCTUnwrap(
            packages.first { $0.manifest.name == "Open Application" }
        )

        XCTAssertFalse(model.menuEditor.placePreset(pluginID: applicationPreset.manifest.id.rawValue, at: 0))
        XCTAssertEqual(
            model.menuEditor.pendingPresetSetup,
            PendingPresetSetup(
                pluginID: applicationPreset.manifest.id,
                slotIndex: 0,
                replacing: false
            )
        )
        XCTAssertNil(model.editor.configuration.menu.slots[0].item)

        let setup = try XCTUnwrap(model.menuEditor.pendingPresetSetup)
        let draft = MenuItemConfigurationDraft(editor: model.editor, slotIndex: setup.slotIndex,
                                               presetPluginID: setup.pluginID)
        let command = try XCTUnwrap(applicationPreset.manifest.commands.first)
        XCTAssertEqual(draft.primaryCommandID, command.id)
        draft.setInputText("", for: command.id)
        XCTAssertThrowsError(try model.saveMenuItem(draft.makeSaveDraft()))
        XCTAssertNotNil(model.menuEditor.pendingPresetSetup, "A refused save keeps the setup open")
        draft.setInputText("/Applications/TextEdit.app", for: command.id)
        try model.saveMenuItem(draft.makeSaveDraft())

        XCTAssertNotNil(model.editor.configuration.menu.slots[0].item)
        XCTAssertNil(model.menuEditor.pendingPresetSetup)
        XCTAssertNil(model.menuEditor.editingMenuIndex)
        XCTAssertTrue(model.menuEditor.canUndoSlotEdit)
    }

    func testCancellingSetupRequiredPresetLeavesItsSlotEmpty() throws {
        let registry = PluginRegistry()
        let packages = try OfficialPluginFixtures.hostCommandPlugins()
        for package in packages { try registry.register(package) }
        let model = SettingsWindowModel(
            editor: HostConfigurationEditor(
                registry: registry,
                configuration: try HostConfiguration(
                    actions: [],
                    menu: MenuConfiguration(slots: [.empty])
                )
            ),
            metadata: .current,
            accessibilityPermissionCheck: { true },
            mouseInputConflictCheck: { _ in [] }
        )
        let applicationPreset = try XCTUnwrap(
            packages.first { $0.manifest.name == "Open Application" }
        )

        XCTAssertFalse(model.menuEditor.placePreset(pluginID: applicationPreset.manifest.id.rawValue, at: 0))
        XCTAssertNotNil(model.menuEditor.pendingPresetSetup)

        model.menuEditor.cancelPresetSetup()

        XCTAssertNil(model.menuEditor.pendingPresetSetup)
        XCTAssertNil(model.menuEditor.editingMenuIndex)
        XCTAssertNil(model.editor.configuration.menu.slots[0].item)
        XCTAssertTrue(model.editor.configuration.actions.isEmpty)
    }

    func testDroppingAPresetAddsASlotForItThatOneUndoRemoves() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        let before = model.editor.configuration
        let idsBefore = model.menuEditor.slotIDs

        XCTAssertTrue(model.menuEditor.insertPreset(pluginID: "com.spinnet.fixture", at: 1))

        let slots = model.editor.configuration.menu.slots
        XCTAssertEqual(slots.count, before.menu.slots.count + 1)
        XCTAssertNotNil(slots[1].item)
        XCTAssertEqual(model.menuEditor.slotIDs.count, idsBefore.count + 1)
        XCTAssertEqual(model.menuEditor.selectedMenuIndex, 1)

        model.menuEditor.editingMenuIndex = nil
        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertEqual(model.menuEditor.slotIDs, idsBefore)
        XCTAssertFalse(model.menuEditor.canUndoSlotEdit)

        model.menuEditor.redoSlotEdit()
        XCTAssertEqual(model.editor.configuration.menu.slots.count, before.menu.slots.count + 1)
        XCTAssertEqual(model.menuEditor.slotIDs.count, idsBefore.count + 1)
    }

    private func dropPresetNeedingSetup(at index: Int, for app: AppBundleIdentifier? = nil,
                                        saved: @escaping (HostConfiguration) -> Void = { _ in })
        throws -> (model: SettingsWindowModel, draft: () throws -> MenuItemSaveDraft) {
        let registry = PluginRegistry()
        for package in try OfficialPluginFixtures.hostCommandPlugins() { try registry.register(package) }
        let editor = try MenuEditorModelTests.makeEditor(slots: 2, registry: registry)
        let model = SettingsWindowModel(editor: editor, metadata: .current,
                                        accessibilityPermissionCheck: { true }, mouseInputConflictCheck: { _ in [] })
        model.menuEditor.onConfigurationChanged = saved
        model.menuEditor.persistConfiguration = saved
        model.menuEditor.onConfigurationSaved = { _ in }
        model.menuEditor.editApp(app)
        let preset = try OfficialPluginFixtures.named("Open Application").manifest
        XCTAssertFalse(model.menuEditor.insertPreset(pluginID: preset.id.rawValue, at: index), "Its setup comes first")
        XCTAssertEqual(model.menuEditor.pendingPresetSetup?.slotIndex, index)
        return (model, {
            let setup = try XCTUnwrap(model.menuEditor.pendingPresetSetup)
            let draft = MenuItemConfigurationDraft(editor: model.editor, app: model.menuEditor.editedAppID, slotIndex: setup.slotIndex,
                                                   presetPluginID: setup.pluginID, addsSlot: setup.addedSlot != nil)
            draft.setInputText("/Applications/TextEdit.app", for: preset.commands[0].id)
            return try draft.makeSaveDraft()
        })
    }

    func testDroppingASetupRequiredPresetKeepsItsNewSlotOnlyIfTheSetupIsSaved() throws {
        for index in 0...2 {
            var saved: [HostConfiguration] = []
            let (model, _) = try dropPresetNeedingSetup(at: index) { saved.append($0) }
            let menu = model.menuEditor
            XCTAssertEqual(menu.editorSlots.count, 3, "The Menu Editor shows the new Slot")
            XCTAssertTrue(menu.editorSlots[index].presentation.isEmpty)
            XCTAssertEqual(menu.selectedMenuIndex, index)
            XCTAssertEqual(model.editor.configuration.menu.slots.count, 2)
            XCTAssertEqual(saved, [], "Nothing is saved before the setup is")

            menu.cancelPresetSetup()

            XCTAssertNil(menu.editingMenuIndex)
            XCTAssertEqual(menu.editorSlots.count, 2)
            XCTAssertEqual(menu.slotIDs.count, 2)
            XCTAssertEqual(menu.selectedMenuIndex, 0)
            XCTAssertFalse(menu.canUndoSlotEdit)
            XCTAssertEqual(saved, [])
        }
    }

    func testSavingTheSetupAddsTheSlotAsOneEdit() throws {
        for index in 0...2 {
            var saved: [HostConfiguration] = []
            let (model, draft) = try dropPresetNeedingSetup(at: index) { saved.append($0) }
            let menu = model.menuEditor, before = model.editor.configuration, idsBefore = menu.slotIDs
            let shown = menu.editorSlots.map(\.id)

            try model.saveMenuItem(draft())

            XCTAssertNil(menu.pendingPresetSetup)
            XCTAssertNil(menu.editingMenuIndex)
            XCTAssertEqual(saved, [model.editor.configuration])
            XCTAssertEqual(model.editor.configuration.menu.slots.count, 3)
            XCTAssertNotNil(model.editor.configuration.menu.slots[index].item)
            XCTAssertEqual(menu.slotIDs, shown, "The Slot shown is the one that stays")
            XCTAssertEqual(menu.selectedMenuIndex, index)

            menu.undoSlotEdit()
            XCTAssertEqual(model.editor.configuration, before)
            XCTAssertEqual(menu.slotIDs, idsBefore)
            XCTAssertEqual(menu.selectedMenuIndex, 0)
            XCTAssertFalse(menu.canUndoSlotEdit)
            menu.redoSlotEdit()
            XCTAssertEqual(menu.slotIDs, shown)
        }
    }

    func testAnAppSlotForASetupRequiredPresetOnlyPersistsAfterSavingForThatApp() throws {
        let app = try XCTUnwrap(AppBundleIdentifier(validating: "com.apple.Safari"))
        for index in 0...2 {
            for save in [true, false] {
                var saved: [HostConfiguration] = []
                let (model, draft) = try dropPresetNeedingSetup(at: index, for: app) { saved.append($0) }
                let menu = model.menuEditor, before = model.editor.configuration, ids = menu.slotIDs
                let shown = menu.editorSlots.map(\.id)
                XCTAssertEqual(menu.menuSlots[index].appOverride, .added)
                XCTAssertEqual(shown.count, 3)
                XCTAssertEqual(before.menu.slots(for: app).count, 2)
                XCTAssertTrue(saved.isEmpty)
                if save {
                    try model.saveMenuItem(draft())
                    XCTAssertEqual(saved, [model.editor.configuration])
                    XCTAssertEqual(menu.slotIDs, shown)
                    XCTAssertEqual(menu.editedSlots.count, 3)
                    XCTAssertNotNil(menu.editedSlots[index].item)
                    XCTAssertEqual(model.editor.configuration.menu.slots, before.menu.slots)
                    menu.undoSlotEdit()
                } else {
                    menu.cancelPresetSetup()
                    XCTAssertTrue(saved.isEmpty)
                }
                XCTAssertEqual(menu.editedAppID, app)
                XCTAssertEqual(menu.slotIDs, ids)
                XCTAssertEqual(model.editor.configuration, before)
                XCTAssertFalse(menu.canUndoSlotEdit)
            }
        }
    }

    func testAnUpdateDuringTheSetupSavesTheMovedActionsWithoutTheNewSlot() throws {
        let moved = CommandID("fixture.visit")
        let update = try PluginManifest(
            id: PluginID("com.spinnet.fixture"), name: "Fixture", version: "2.0.0", capabilities: [.openURL],
            commands: [CommandDeclaration(id: moved, title: "Visit", hostServiceID: "open.url")],
            migrations: PluginMigrations(renamedCommands: [CommandID("fixture.open"): moved]))
        for keeps in [true, false] {
            var saved: [HostConfiguration] = []
            let (model, draft) = try dropPresetNeedingSetup(at: 2) { saved.append($0) }
            model.pluginInstaller.store = FakePluginStore()

            model.pluginInstaller.installUpdate(PluginUpdateOffer(
                tag: "v2", manifest: update, review: .init(manifest: update, requestedAccess: []),
                packageURL: URL(fileURLWithPath: "/tmp/Fixture.spinnetplugin")))

            XCTAssertEqual(saved.map(\.menu.slots.count), [2])
            XCTAssertEqual(saved.last?.actions.map(\.commandID), [moved])
            XCTAssertEqual(model.menuEditor.editorSlots.count, 3, "The sheet's Slot stays shown")
            XCTAssertEqual(model.menuEditor.selectedMenuIndex, 2)

            if keeps { try model.saveMenuItem(draft()) } else { model.menuEditor.cancelPresetSetup() }

            XCTAssertEqual(model.editor.configuration.menu.slots.count, keeps ? 3 : 2)
            XCTAssertEqual(model.editor.configuration.actions.first?.commandID, moved)
            XCTAssertEqual(saved.last, model.editor.configuration)
        }
    }

    func testASetupThatCannotBeSavedPutsBackTheMenuWithoutTheNewSlot() throws {
        struct Failure: Error {}
        var saved: [HostConfiguration] = []
        let (model, draft) = try dropPresetNeedingSetup(at: 1) { saved.append($0) }
        let before = model.editor.configuration
        var save = try draft()
        save.consent = try EndpointConsentFixture.endpoint().consent
        save.allowedHosts = ["self.example"]
        model.privacy.persistPluginConsents = { _ in throw Failure() }

        XCTAssertThrowsError(try model.saveMenuItem(save))

        XCTAssertEqual(saved.map(\.menu.slots.count), [3, 2])
        XCTAssertEqual(saved.last, before)
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertNotNil(model.menuEditor.pendingPresetSetup, "The sheet stays open")
    }

    func testAddingTheSamePresetTwiceKeepsMenuItemActionsIndependent() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        model.menuEditor.addEmptySlot()

        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 1))
        let firstItem = try XCTUnwrap(model.editor.configuration.menu.slots[1].item)
        let firstPrimaryID = firstItem.primaryActionID

        let firstCandidate = try model.editor.configuredMenuItem(
            at: 1,
            pluginID: PluginID("com.spinnet.fixture"),
            primaryCommandID: CommandID("fixture.open"),
            inputs: [CommandID("fixture.open"): .string("https://first.example")]
        )
        var firstNamedSlots = firstCandidate.menu.slots
        firstNamedSlots[1] = .occupied(
            try XCTUnwrap(firstNamedSlots[1].item).withAlias("First Item")
        )
        let firstNamedCandidate = try HostConfiguration(
            actions: firstCandidate.actions,
            menu: MenuConfiguration(slots: firstNamedSlots)
        )
        model.menuEditor.saveMenuItemConfiguration(firstNamedCandidate)

        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 2))
        let secondItem = try XCTUnwrap(model.editor.configuration.menu.slots[2].item)
        let secondPrimaryID = secondItem.primaryActionID
        XCTAssertNotEqual(firstPrimaryID, secondPrimaryID)
        XCTAssertEqual(model.editor.configuration.menu.slots[1].item?.alias, "First Item")
        XCTAssertNil(model.editor.configuration.menu.slots[2].item?.alias)

        let firstAction = try XCTUnwrap(model.editor.configuration.actions.first {
            $0.id == firstPrimaryID
        })
        let secondAction = try XCTUnwrap(model.editor.configuration.actions.first {
            $0.id == secondPrimaryID
        })
        XCTAssertEqual(firstAction.input, .string("https://first.example"))
        XCTAssertEqual(secondAction.input, .string("https://example.com"))
    }

    func testSettingsPageSelectionIsBlockedWhileAConfigurationSheetIsOpen() throws {
        let model = SettingsWindowModel(
            editor: try makeEditor(),
            metadata: .current,
            accessibilityPermissionCheck: { true },
            mouseInputConflictCheck: { _ in [] }
        )
        model.menuEditor.requestEdit(at: 0)
        XCTAssertEqual(model.menuEditor.editingMenuIndex, 0)
        model.selectPage(.privacyAndPermissions)
        XCTAssertEqual(model.page, .menu)
        model.menuEditor.editingMenuIndex = nil
        model.selectPage(.privacyAndPermissions)
        XCTAssertEqual(model.page, .privacyAndPermissions)
    }

    func testMenuItemConfigurationSaveIsAtomicAndParticipatesInUndoRedo() throws {
        let model = SettingsWindowModel(
            editor: try makeEditor(),
            metadata: .current,
            accessibilityPermissionCheck: { true },
            mouseInputConflictCheck: { _ in [] }
        )
        let original = model.editor.configuration

        let draft = MenuItemConfigurationDraft(editor: model.editor, slotIndex: 0)
        XCTAssertEqual(draft.primaryCommandID, CommandID("fixture.open"))
        draft.setInputText("not a URL", for: CommandID("fixture.open"))
        XCTAssertThrowsError(try model.saveMenuItem(draft.makeSaveDraft()))
        XCTAssertEqual(model.editor.configuration, original)

        draft.setInputText("https://spinnet.dev", for: CommandID("fixture.open"))
        try model.saveMenuItem(draft.makeSaveDraft())
        XCTAssertEqual(
            model.editor.configuration.actions.first?.input,
            .string("https://spinnet.dev")
        )
        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration, original)
        model.menuEditor.redoSlotEdit()
        XCTAssertEqual(
            model.editor.configuration.actions.first?.input,
            .string("https://spinnet.dev")
        )
    }

    func testAddingAnEmptySlotAndPlacingALibraryPluginOpensThatSlotEditor() throws {
        let suiteName = TestDefaults.suite("SpinnetHostTests.SlotPlacement")
        let defaults = TestDefaults.open(suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = SettingsWindowModel(
            editor: try makeEditor(),
            metadata: .current,
            defaults: defaults
        )
        var savedConfiguration: HostConfiguration?
        model.menuEditor.onConfigurationChanged = { savedConfiguration = $0 }

        model.menuEditor.addEmptySlot()

        XCTAssertEqual(model.editor.configuration.menu.slots.count, 2)
        XCTAssertEqual(model.menuEditor.selectedMenuIndex, 1)
        XCTAssertNil(model.editor.configuration.menu.slots[1].item)

        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 1))
        XCTAssertNotNil(model.editor.configuration.menu.slots[1].item)
        XCTAssertEqual(model.menuEditor.editingMenuIndex, 1)
        XCTAssertEqual(savedConfiguration, model.editor.configuration)
    }

    func testPlacingAPluginPresetBindsItsDefaultAlternateActionToTheSlot() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()

        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 1))

        let item = try XCTUnwrap(model.editor.configuration.menu.slots[1].item)
        XCTAssertEqual(item.alternateActionIDs.count, 1)
        let transformAction = try XCTUnwrap(model.editor.configuration.actions.first {
            $0.commandID == CommandID("fixture.transform_text")
        })
        XCTAssertFalse(transformAction.isConfigurable)
        XCTAssertEqual(transformAction.input, .null)
        let runtimeSlots = MenuPresentationFactory.makeSlots(
            configuration: model.editor.configuration,
            plugins: model.editor.installedPlugins
        )
        XCTAssertEqual(runtimeSlots[1].item?.primaryAction.title, "Open URL")
        XCTAssertEqual(runtimeSlots[1].item?.alternateActions.map(\.title), ["Transform Text"])
    }

    func testLibraryGroupsOnePresetPerSourceAndSearchesPluginCommands() throws {
        let registry = PluginRegistry()
        let builtIn = try PluginManifest(
            id: PluginID("host.copy"),
            name: "Copy",
            version: "1.0.0",
            capabilities: [.openURL],
            commands: [CommandDeclaration(
                id: CommandID("host.copy.selection"),
                title: "Copy Selected Text",
                hostServiceID: "open.url"
            )],
            preset: MenuItemPresetDeclaration(
                readiness: .readyToUse,
                isConfigurable: false,
                defaultPrimaryCommandID: CommandID("host.copy.selection"),
                defaultInputs: [CommandID("host.copy.selection"): .string("https://example.com/copy")]
            )
        )
        let plugin = try PluginManifest(
            id: PluginID("com.spinnet.search"),
            name: "Search Tools",
            version: "1.0.0",
            commands: [
                CommandDeclaration(
                    id: CommandID("search.web"),
                    title: "Search the Web",
                    hostServiceID: "open.url"
                ),
                CommandDeclaration(
                    id: CommandID("search.docs"),
                    title: "Search Documentation",
                    hostServiceID: "open.url"
                )
            ],
            preset: MenuItemPresetDeclaration(
                readiness: .setupRequired,
                isConfigurable: true,
                defaultPrimaryCommandID: CommandID("search.web")
            )
        )
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/copy.spinnetplugin"),
            manifest: builtIn
        ))
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/search.spinnetplugin"),
            manifest: plugin
        ))
        let configuration = try HostConfiguration(
            actions: [],
            menu: MenuConfiguration(slots: [.empty])
        )
        let model = SettingsWindowModel(
            editor: HostConfigurationEditor(registry: registry, configuration: configuration),
            metadata: .current
        )

        let presets = model.menuEditor.libraryPresets(matching: "")

        XCTAssertEqual(presets.map(\.name), ["Copy", "Search Tools"], "One list, by name")
        XCTAssertEqual(presets[1].commands.count, 2)
        XCTAssertEqual(presets[0].stateLabel, "Ready to Use")
        XCTAssertEqual(presets[0].configurationLabel, "No Configuration")
        XCTAssertEqual(presets[1].stateLabel, "Setup Required")
        XCTAssertEqual(presets[1].configurationLabel, "Configurable")
        XCTAssertEqual(
            model.menuEditor.libraryPresets(matching: "documentation").map(\.name),
            ["Search Tools"]
        )
        let emptyConfiguration = model.editor.configuration
        XCTAssertFalse(model.menuEditor.placePreset(pluginID: plugin.id.rawValue, at: 0))
        XCTAssertEqual(model.editor.configuration, emptyConfiguration)
        XCTAssertNil(model.undo.shown, "the sheet says what is missing")
        let (window, view) = mountSettings(model)
        defer { window.close() }
        let cards = shownTexts(in: view)
        for accessibleName in [
            "Copy, Ready to Use, No Configuration, Commands: Copy Selected Text",
            "Search Tools, Setup Required, Configurable, Commands: Search the Web, Search Documentation"
        ] {
            XCTAssertTrue(cards.contains(accessibleName), "\(cards.sorted())")
        }

        try registry.setEnabled(false, for: plugin.id)
        let unavailablePreset = try XCTUnwrap(
            model.menuEditor.libraryPresets(matching: "Search Tools").first
        )
        XCTAssertEqual(unavailablePreset.stateLabel, "Unavailable")
        XCTAssertTrue(unavailablePreset.accessibilityLabel.contains("Plugin is disabled"))
    }

    func testAPresetReplacesAnOccupiedSlotAtOnceAndUndoRestoresIt() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        let originalConfiguration = model.editor.configuration

        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 0))

        XCTAssertNotEqual(model.editor.configuration, originalConfiguration)
        XCTAssertTrue(model.menuEditor.canUndoSlotEdit)
        XCTAssertNil(model.undo.shown, "It waits while the new Menu Item's sheet is open")
        model.menuEditor.editingMenuIndex = nil
        XCTAssertEqual(model.undo.shown?.title, "Replaced Fixture in Slot 1")

        model.undo.shownAction?.performClick(nil)

        XCTAssertEqual(model.editor.configuration, originalConfiguration)
        XCTAssertNil(model.undo.shown)
    }

    func testOccupiedAndEmptySlotsReorderAlongShortestArcAndUndoRestoresIdentity() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        model.menuEditor.addEmptySlot()
        let original = model.editor.configuration
        let ids = model.menuEditor.slotIDs
        XCTAssertTrue(model.menuEditor.moveSlot(from: 0, to: 2))
        XCTAssertEqual(model.menuEditor.slotIDs, [ids[2], ids[1], ids[0]])
        XCTAssertEqual(model.editor.configuration.menu.slots[2], original.menu.slots[0])
        XCTAssertTrue(model.menuEditor.moveSlot(from: 0, to: 1))
        XCTAssertEqual(model.menuEditor.slotIDs, [ids[1], ids[2], ids[0]])
        model.menuEditor.undoSlotEdit()
        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.menuEditor.slotIDs, ids)
        XCTAssertEqual(model.editor.configuration, original)
        model.menuEditor.redoSlotEdit()
        XCTAssertEqual(model.menuEditor.slotIDs, [ids[2], ids[1], ids[0]])
    }

    func testMenuItemAliasMovesWithTheMenuItem() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        model.editor.restore(try model.editor.presentedMenuItem(in: model.editor.configuration, at: 0, alias: "Pinned", icon: nil))

        XCTAssertTrue(model.menuEditor.moveSlot(from: 0, to: 1))
        XCTAssertNil(model.editor.configuration.menu.slots[0].item?.alias)
        XCTAssertEqual(model.editor.configuration.menu.slots[1].item?.alias, "Pinned")
        XCTAssertEqual(model.menuEditor.menuSlots[1].title, "Pinned")
    }

    func testALibraryPresetDragCarriesOnlyTheMenusOwnType() throws {
        let editor = try makeEditor()
        let model = MenuEditorModel(editor: editor)
        let preset = try XCTUnwrap(model.libraryPresets(matching: "", filter: .all).first)
        let row = PluginLibraryRowView(preset: preset, version: "1", place: "Not in Menu", source: "",
                                       updates: nil, help: "", canFillSelectedSlot: true,
                                       onFill: {}, onSettings: {}, onRemove: {})
        let writer = try XCTUnwrap(row.dragPasteboardWriter())
        XCTAssertEqual(writer.writableTypes(for: .general), [RadialMenuView.libraryPresetPasteboardType])
        let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(pasteboard.writeObjects([writer]))
        XCTAssertEqual(pasteboard.string(forType: RadialMenuView.libraryPresetPasteboardType), preset.id)
    }

    func testReadyPresetAutosavesAndProducesTheSameRuntimeMenuAfterRestart() throws {
        let registry = PluginRegistry()
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.ready"),
            name: "Ready Plugin",
            version: "1.0.0",
            capabilities: [.openURL],
            commands: [
                CommandDeclaration(
                    id: CommandID("ready.primary"),
                    title: "Primary",
                    hostServiceID: "open.url"
                ),
                CommandDeclaration(
                    id: CommandID("ready.alternate"),
                    title: "Alternate",
                    hostServiceID: "open.url"
                )
            ],
            preset: MenuItemPresetDeclaration(
                readiness: .readyToUse,
                isConfigurable: false,
                defaultPrimaryCommandID: CommandID("ready.primary"),
                defaultAlternateCommandIDs: [CommandID("ready.alternate")],
                defaultInputs: [
                    CommandID("ready.primary"): .string("https://example.com/primary"),
                    CommandID("ready.alternate"): .string("https://example.com/alternate")
                ]
            )
        )
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/ready.spinnetplugin"),
            manifest: manifest
        ))
        let configuration = try HostConfiguration(
            actions: [],
            menu: MenuConfiguration(slots: [.empty])
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetPresetWorkflow-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HostConfigurationStore(
            fileURL: directory.appendingPathComponent("configuration.json")
        )
        let model = SettingsWindowModel(
            editor: HostConfigurationEditor(registry: registry, configuration: configuration),
            metadata: .current
        )
        model.menuEditor.onConfigurationChanged = { try? store.save($0) }

        XCTAssertTrue(model.menuEditor.placePreset(pluginID: manifest.id.rawValue, at: 0))

        let restartedConfiguration = try XCTUnwrap(store.load())
        let item = try XCTUnwrap(restartedConfiguration.menu.slots[0].item)
        XCTAssertEqual(item.alternateActionIDs.count, 1)
        XCTAssertEqual(
            restartedConfiguration.actions.map(\.input),
            [
                .string("https://example.com/primary"),
                .string("https://example.com/alternate")
            ]
        )
        let runtimeSlots = MenuPresentationFactory.makeSlots(
            configuration: restartedConfiguration,
            plugins: model.editor.installedPlugins
        )
        XCTAssertEqual(runtimeSlots[0].item?.primaryAction.title, "Primary")
        XCTAssertEqual(runtimeSlots[0].item?.alternateActions.map(\.title), ["Alternate"])
        XCTAssertNil(model.menuEditor.editingMenuIndex)
    }

    func testReadyPresetRejectsADefaultThatCannotRunImmediately() {
        XCTAssertThrowsError(try PluginManifest(
            id: PluginID("com.spinnet.invalid-ready"),
            name: "Invalid Ready Preset",
            version: "1.0.0",
            commands: [CommandDeclaration(
                id: CommandID("invalid.open"),
                title: "Open",
                hostServiceID: "open.url"
            )],
            preset: MenuItemPresetDeclaration(
                readiness: .readyToUse,
                isConfigurable: false,
                defaultPrimaryCommandID: CommandID("invalid.open"),
                defaultInputs: [CommandID("invalid.open"): .null]
            )
        )) { error in
            XCTAssertEqual(
                error as? ConfigurationError,
                .invalidManifest("Ready-to-Use Preset input is invalid for Command invalid.open")
            )
        }
    }

    func testDeleteKeyDoesNotClearSlotContent() throws {
        let occupiedEditor = try makeEditor()
        let occupiedController = SettingsWindowController(editor: occupiedEditor)
        defer { occupiedController.close() }
        let occupiedContent = try XCTUnwrap(occupiedController.window?.contentView)
        occupiedController.present()
        occupiedContent.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        let shown = shownTexts(in: occupiedContent)

        for label in [
            "Slot 1",
            "Undo Slot edit",
            "Redo Slot edit"
        ] {
            XCTAssertTrue(shown.contains(label), "\(shown.sorted())")
        }

        let deleteEvent = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: occupiedController.window?.windowNumber ?? 0,
            context: nil,
            characters: "\u{7f}",
            charactersIgnoringModifiers: "\u{7f}",
            isARepeat: false,
            keyCode: UInt16(kVK_Delete)
        ))
        NSApp.sendEvent(deleteEvent)
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        XCTAssertNotNil(occupiedEditor.configuration.menu.slots[0].item)
    }

    func testPluginPresetOnlyExposesAddForAnEmptyFocusedSlot() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        let (window, view) = mountSettings(model)
        defer { window.close() }
        XCTAssertTrue(shownTexts(in: view).contains("Add Fixture to selected Slot"))

        model.menuEditor.selectMenuItem(at: 0)

        XCTAssertFalse(shownTexts(in: view).contains("Add Fixture to selected Slot"))
    }

    func testDeleteSelectedContentRemovesAnEmptySlotAtTheSettingsWorkflowSeam() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        model.menuEditor.selectMenuItem(at: 1)
        var savedConfiguration: HostConfiguration?
        model.menuEditor.onConfigurationChanged = { savedConfiguration = $0 }

        XCTAssertTrue(model.menuEditor.deleteSlot(at: 1))

        XCTAssertEqual(model.editor.configuration.menu.slots.count, 1)
        XCTAssertEqual(savedConfiguration, model.editor.configuration)
    }

    func testASlotIsDeletedAtOnceAndTheToastOffersUndo() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        let editor = model.menuEditor
        let occupiedID = editor.slotIDs[0]
        let before = model.editor.configuration

        XCTAssertTrue(editor.deleteSlot(at: 0))
        XCTAssertEqual(model.editor.configuration.menu.slots.count, 1)
        XCTAssertEqual(model.undo.shown?.title, "Removed Slot 1, Fixture")
        model.undo.shownAction?.performClick(nil)
        XCTAssertNil(model.undo.shown)
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertEqual(editor.slotIDs[0], occupiedID)

        XCTAssertTrue(editor.deleteSlot(at: 1))
        XCTAssertEqual(model.undo.shown?.title, "Removed Slot 2")
        editor.addEmptySlot()
        XCTAssertNil(model.undo.shown, "Another edit takes the offer away")

        model.undo.offer("Fixture removed", HostUndoSteps(undo: {}))
        editor.addEmptySlot()
        XCTAssertEqual(model.undo.shown?.title, "Fixture removed")
        model.undo.end()

        XCTAssertTrue(editor.deleteSlot(at: 2))
        editor.requestEdit(at: 0)
        XCTAssertNil(model.undo.shown)
    }

    func testDeletionAfterAReorderRemovesTheMovedSlotAndRejectsStaleDrags() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        let occupiedID = model.menuEditor.slotIDs[0]
        XCTAssertTrue(model.menuEditor.moveSlot(from: 0, to: 1))
        XCTAssertTrue(model.menuEditor.deleteSlot(at: 1))
        XCTAssertEqual(model.editor.configuration.menu.slots.count, 1)
        XCTAssertNil(model.editor.configuration.menu.slots[0].item)
        XCTAssertFalse(model.menuEditor.moveSlot(id: occupiedID, to: 0))
        XCTAssertFalse(model.menuEditor.deleteSlot(at: 0))
        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.menuEditor.slotIDs[1], occupiedID)
        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.menuEditor.slotIDs[0], occupiedID)
    }

    func testSlotEditsUndoRedoAndPersistThroughTheSettingsWorkflowSeam() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetSlotWorkflow-\(UUID().uuidString)")
        let store = HostConfigurationStore(
            fileURL: directory.appendingPathComponent("configuration.json")
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.onConfigurationChanged = { try? store.save($0) }

        model.menuEditor.addEmptySlot()
        XCTAssertTrue(model.menuEditor.canUndoSlotEdit)
        XCTAssertEqual(try store.load()?.menu.slots.count, 2)

        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration.menu.slots.count, 1)
        XCTAssertEqual(try store.load()?.menu.slots.count, 1)
        XCTAssertTrue(model.menuEditor.canRedoSlotEdit)

        model.menuEditor.redoSlotEdit()
        XCTAssertEqual(model.editor.configuration.menu.slots.count, 2)
        XCTAssertNil(model.editor.configuration.menu.slots[1].item)
        XCTAssertEqual(try store.load(), model.editor.configuration)
    }

    func testUndoRestoresTheExactOccupiedSlotAfterDeletion() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        XCTAssertTrue(model.menuEditor.deleteSlot(at: 0))

        XCTAssertEqual(model.editor.configuration.menu.slots.count, 1)
        XCTAssertNil(model.editor.configuration.menu.slots[0].item)

        model.menuEditor.undoSlotEdit()

        XCTAssertEqual(model.editor.configuration.menu.slots.count, 2)
        XCTAssertEqual(
            model.editor.configuration.menu.slots[0].item?.primaryActionID,
            ActionID("open-url")
        )
        XCTAssertNil(model.editor.configuration.menu.slots[1].item)
    }

    func testSettingsWorkflowStopsAddingEmptySlotsAtTwelve() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)

        for _ in 1..<13 {
            model.menuEditor.addEmptySlot()
        }

        XCTAssertEqual(model.editor.configuration.menu.slots.count, 12)
        XCTAssertTrue(model.editor.configuration.menu.slots.dropFirst().allSatisfy { $0.item == nil })
    }

    func testPlacementAndSlotAdditionUndoAsSeparateCompositionEdits() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.addEmptySlot()
        model.menuEditor.addEmptySlot()
        XCTAssertTrue(model.menuEditor.canUndoSlotEdit)

        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 2))

        XCTAssertTrue(model.menuEditor.canUndoSlotEdit)
        model.menuEditor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration.menu.slots.count, 3)
        XCTAssertNotNil(model.editor.configuration.menu.slots[0].item)
        XCTAssertNil(model.editor.configuration.menu.slots[1].item)
        XCTAssertNil(model.editor.configuration.menu.slots[2].item)

        model.menuEditor.undoSlotEdit()

        XCTAssertEqual(model.editor.configuration.menu.slots.count, 2)
        XCTAssertNotNil(model.editor.configuration.menu.slots[0].item)
        XCTAssertNil(model.editor.configuration.menu.slots[1].item)
    }
}
