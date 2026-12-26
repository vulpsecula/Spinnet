import XCTest
import SpinnetCore
@testable import SpinnetHost

/// The Menu Editor is reachable with a HostConfigurationEditor and nothing
/// else. Before the split it came bundled with Appearance, the Menu Trigger,
/// Clipboard History settings and Privacy & Permissions, so exercising a Slot
/// drag meant standing all of those up first.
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

    /// The Configuration Sheet comes first, so the report has what the user
    /// kept, and a Menu Item is reported once.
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

    /// Slot identity is the point of this model. A reorder renumbers indices,
    /// so anything holding an index would follow the position rather than the
    /// Slot the user was pointing at.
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

    /// A Menu must keep at least one Slot, so the last one cannot be deleted.
    func testTheLastSlotCannotBeDeleted() throws {
        let model = try makeModel(slots: 1)
        let toast = HostUndoPresenter()
        model.undo = toast
        XCTAssertFalse(model.deleteSlot(at: 0))
        XCTAssertEqual(toast.shown?.title, "A Menu must contain at least one Slot.")
    }

    /// Edits are refused while another page is showing, so a stale view cannot
    /// mutate the Menu behind the user's back.
    func testEditsAreRefusedWhileTheMenuPageIsNotActive() throws {
        let model = try makeModel(slots: 3)
        let ids = model.slotIDs
        model.acceptsEdits = false

        XCTAssertFalse(model.deleteSlot(at: 0))
        XCTAssertFalse(model.moveSlot(id: ids[0], to: 2))
        XCTAssertFalse(model.reorderSlots(ids: ids.reversed()))
        XCTAssertEqual(model.slotIDs, ids)
    }

    func testAddingASlotExtendsTheMenuAndIsUndoable() throws {
        let model = try makeModel(slots: 2)
        model.addEmptySlot()

        XCTAssertEqual(model.slotIDs.count, 3)
        XCTAssertEqual(model.menuSlots.count, 3)

        model.undoSlotEdit()
        XCTAssertEqual(model.slotIDs.count, 2)
    }

    /// However many Slots an edit adds, moves or removes, each keeps its
    /// identity through Undo and Redo, and the Slot it touched is selected.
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
