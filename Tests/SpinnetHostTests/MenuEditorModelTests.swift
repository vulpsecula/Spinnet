import XCTest
import SpinnetCore
@testable import SpinnetHost

final class MenuEditorModelTests: XCTestCase {

    static func makeEditor(slots: Int = 3, registry: PluginRegistry = PluginRegistry()) throws -> HostConfigurationEditor {
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.fixture"),
            name: "Fixture",
            version: "1.0.0",
            capabilities: [.openURL],
            commands: [CommandDeclaration(id: CommandID("fixture.open"), title: "Open URL",
                                          hostServiceID: "open.url")],
            preset: MenuItemPresetDeclaration(
                readiness: .readyToUse,
                isConfigurable: true,
                defaultPrimaryCommandID: CommandID("fixture.open"),
                defaultInputs: [CommandID("fixture.open"): .string("https://example.com")]
            )
        )
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
                                            manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("open-url"), pluginID: manifest.id,
                                             command: manifest.commands[0],
                                             input: .string("https://example.com"))
        var items: [MenuItemConfiguration?] = [try MenuItemConfiguration(primaryActionID: action.id)]
        items.append(contentsOf: Array(repeating: nil, count: max(0, slots - 1)))
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(slots: items.map { MenuSlotConfiguration(item: $0) })
        )
        return HostConfigurationEditor(registry: registry, configuration: configuration)
    }

    private func makeModel(slots: Int = 3) throws -> MenuEditorModel {
        MenuEditorModel(editor: try Self.makeEditor(slots: slots))
    }

    func testAPlacedMenuItemIsReportedOnceItsConfigurationSheetCloses() throws {
        let model = try makeModel()
        var placed: [[ActionConfiguration]] = []
        model.onMenuItemPlaced = { id, actions in
            XCTAssertEqual(id, PluginID("com.spinnet.fixture"))
            placed.append(actions)
        }
        XCTAssertTrue(model.placePreset(pluginID: "com.spinnet.fixture", at: 1))
        XCTAssertEqual(model.editingMenuIndex, 1)
        XCTAssertEqual(placed.count, 0)
        model.editingMenuIndex = nil
        XCTAssertEqual(placed.map { $0.map(\.commandID.rawValue) }, [["fixture.open"]])

        XCTAssertTrue(model.insertPreset(pluginID: "com.spinnet.fixture", at: 0))
        model.editingMenuIndex = nil
        XCTAssertTrue(model.placePreset(pluginID: "com.spinnet.fixture", at: 0))
        model.editingMenuIndex = nil
        XCTAssertEqual(placed.count, 3)

        model.editingMenuIndex = 0
        model.editingMenuIndex = nil
        XCTAssertEqual(placed.count, 3, "Editing a Menu Item does not add one")
    }

    func testSlotsArePresentedForTheWholeMenu() throws {
        let model = try makeModel(slots: 3)
        XCTAssertEqual(model.menuSlots.count, 3)
        XCTAssertEqual(model.editorSlots.count, 3)
        XCTAssertFalse(model.editorSlots[0].presentation.isEmpty)
        XCTAssertTrue(model.editorSlots[1].presentation.isEmpty)
    }

    func testIdentityFollowsTheSlotThroughAReorder() throws {
        let model = try makeModel(slots: 3)
        let originalIDs = model.slotIDs
        let occupied = originalIDs[0]

        XCTAssertTrue(model.moveSlot(id: occupied, to: 2))

        XCTAssertEqual(Set(model.slotIDs), Set(originalIDs), "A reorder moves Slots, it does not replace them")
        XCTAssertEqual(model.slotIDs.firstIndex(of: occupied), 2)
        XCTAssertFalse(model.editorSlots[2].presentation.isEmpty, "The occupied Slot travelled with its identity")
    }

    func testAReorderIsUndoneAsOneStep() throws {
        let model = try makeModel(slots: 3)
        let before = model.slotIDs
        XCTAssertTrue(model.moveSlot(id: before[0], to: 2))
        XCTAssertTrue(model.canUndoSlotEdit)

        model.undoSlotEdit()
        XCTAssertEqual(model.slotIDs, before)
        XCTAssertFalse(model.canUndoSlotEdit)
        XCTAssertTrue(model.canRedoSlotEdit)

        model.redoSlotEdit()
        XCTAssertEqual(model.slotIDs.firstIndex(of: before[0]), 2)
    }

    func testTheLastSlotCannotBeDeleted() throws {
        let model = try makeModel(slots: 1)
        let toast = HostUndoPresenter()
        model.undo = toast
        XCTAssertFalse(model.deleteSlot(at: 0))
        XCTAssertEqual(toast.shown?.title, "A Menu must contain at least one Slot.")
    }

    func testEditsAreRefusedWhileTheMenuPageIsNotActive() throws {
        let model = try makeModel(slots: 3)
        let ids = model.slotIDs
        model.acceptsEdits = false

        XCTAssertFalse(model.deleteSlot(at: 0))
        XCTAssertFalse(model.duplicateSlot(at: 0))
        XCTAssertFalse(model.moveSlot(id: ids[0], to: 2))
        XCTAssertFalse(model.reorderSlots(ids: ids.reversed()))
        XCTAssertEqual(model.slotIDs, ids)
    }

    func testDuplicateInsertsAnIndependentSlotBesideItsSourceAndUndoesInOneStep() throws {
        let model = try makeModel()
        let safari = try XCTUnwrap(AppBundleIdentifier(validating: "com.apple.Safari"))
        try model.editor.emptySlot(at: 0, for: safari)
        let ids = model.slotIDs, before = model.editor.configuration
        var saves: [HostConfiguration] = []
        model.onConfigurationChanged = { saves.append($0) }
        XCTAssertTrue(model.duplicateSlot(at: 0))
        let after = model.editor.configuration, newIDs = model.slotIDs
        XCTAssertEqual(saves, [after])
        XCTAssertEqual(model.selectedMenuIndex, 1)
        XCTAssertNil(model.editingMenuIndex)
        XCTAssertFalse(ids.contains(newIDs[1]))
        XCTAssertEqual(newIDs.filter { $0 != newIDs[1] }, ids)
        XCTAssertEqual(after.menu.slots[0], before.menu.slots[0])
        XCTAssertEqual(after.menu.slots[1].appOverrides, [:])
        XCTAssertNotEqual(after.menu.slots[0].item?.primaryActionID, after.menu.slots[1].item?.primaryActionID)

        model.undoSlotEdit()
        XCTAssertFalse(model.canUndoSlotEdit)
        XCTAssertEqual(model.selectedMenuIndex, 0)
        XCTAssertEqual(model.slotIDs, ids)
        XCTAssertEqual(model.editor.configuration, before)
        model.redoSlotEdit()
        XCTAssertEqual(model.slotIDs, newIDs)
        XCTAssertEqual(model.selectedMenuIndex, 1)
        XCTAssertEqual(model.editor.configuration, after)

        let draft = MenuItemConfigurationDraft(editor: model.editor, slotIndex: 1)
        draft.alias = "Independent"
        draft.setInputText("https://copy.example", for: CommandID("fixture.open"))
        model.saveMenuItemConfiguration(try draft.makeConfiguration())
        let changed = model.editor.configuration
        XCTAssertEqual(changed.menu.slots[0], before.menu.slots[0])
        XCTAssertEqual(changed.action(with: ActionID("open-url")), before.actions[0])
        let copy = try XCTUnwrap(changed.menu.slots[1].item)
        XCTAssertEqual(copy.alias, "Independent")
        XCTAssertEqual(changed.action(with: copy.primaryActionID)?.input, .string("https://copy.example"))
    }

    func testDuplicationRequiresAnOccupiedSlotAndRoomInTheSelectedMenu() throws {
        let model = try makeModel(slots: MenuConfiguration.maximumSlotCount)
        let before = model.editor.configuration
        XCTAssertFalse(model.duplicateSlot(at: 0))
        XCTAssertTrue(model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))
        XCTAssertFalse(model.duplicateSlot(at: 1))
        XCTAssertFalse(model.duplicateSlot(at: -1))
        model.requestEdit(at: 0)
        XCTAssertFalse(model.duplicateSlot(at: 0))
        XCTAssertFalse(model.moveSlot(from: 0, to: 2))
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertFalse(model.canUndoSlotEdit)
        model.editingMenuIndex = nil
        XCTAssertFalse(model.duplicateSlot(at: 0))
        XCTAssertTrue(model.deleteSlot(at: 1))
        XCTAssertTrue(model.duplicateSlot(at: 0))
        XCTAssertEqual(model.menuSlots.count, MenuConfiguration.maximumSlotCount)
        XCTAssertEqual(model.menuSlots[1].appOverride, .added)
        XCTAssertEqual(model.editor.configuration.menu.slots, before.menu.slots)
    }

    func testAddingASlotExtendsTheMenuAndIsUndoable() throws {
        let model = try makeModel(slots: 2)
        model.addEmptySlot()

        XCTAssertEqual(model.slotIDs.count, 3)
        XCTAssertEqual(model.menuSlots.count, 3)

        model.undoSlotEdit()
        XCTAssertEqual(model.slotIDs.count, 2)
    }

    func testUndoAndRedoReturnToTheSameSlotsAndSelection() throws {
        let model = try makeModel(slots: 3)
        let start = model.slotIDs
        model.addEmptySlot()
        let added = model.slotIDs
        XCTAssertTrue(model.moveSlot(from: 0, to: 2))
        let moved = model.slotIDs
        XCTAssertTrue(model.deleteSlot(at: 1))
        let deleted = model.slotIDs
        model.selectMenuItem(at: 0)

        model.undoSlotEdit()
        XCTAssertEqual(model.slotIDs, moved)
        XCTAssertEqual(model.selectedMenuIndex, 1, "The Slot that came back")
        model.undoSlotEdit()
        XCTAssertEqual(model.slotIDs, added)
        XCTAssertEqual(model.selectedMenuIndex, 0, "The Slot that moved back")
        model.undoSlotEdit()
        XCTAssertEqual(model.slotIDs, start)
        XCTAssertFalse(model.canUndoSlotEdit)

        for expected in [added, moved, deleted] {
            model.redoSlotEdit()
            XCTAssertEqual(model.slotIDs, expected)
            XCTAssertEqual(model.menuSlots.count, expected.count)
        }
        XCTAssertFalse(model.canRedoSlotEdit)
    }

    func testSelectionIgnoresAnIndexOutsideTheMenu() throws {
        let model = try makeModel(slots: 2)
        model.selectMenuItem(at: 1)
        XCTAssertEqual(model.selectedMenuIndex, 1)

        model.selectMenuItem(at: 9)
        XCTAssertEqual(model.selectedMenuIndex, 1, "An out-of-range selection is ignored, not clamped")
    }

    func testAConfigurationChangeReportsOutward() throws {
        let model = try makeModel(slots: 2)
        var reported: [HostConfiguration] = []
        model.onConfigurationChanged = { reported.append($0) }

        model.addEmptySlot()
        XCTAssertEqual(reported, [model.editor.configuration])

        model.undoSlotEdit()
        XCTAssertEqual(reported.count, 2)
        XCTAssertEqual(reported.last, model.editor.configuration)
    }

    func testLibrarySearchMatchesPresetAndCommandTitles() throws {
        let model = try makeModel()
        XCTAssertFalse(model.libraryPresets(matching: "").isEmpty)
        XCTAssertFalse(model.libraryPresets(matching: "fixture").isEmpty, "Matches the Preset name")
        XCTAssertFalse(model.libraryPresets(matching: "open url").isEmpty, "Matches a Command title")
        XCTAssertTrue(model.libraryPresets(matching: "no such preset").isEmpty)
    }
}
