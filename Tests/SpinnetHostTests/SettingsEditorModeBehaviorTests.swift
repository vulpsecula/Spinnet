import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class SettingsEditorModeBehaviorTests: XCTestCase {
    func testStageCallbacksAndPageIdentity() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        let editor = model.menuEditor

        menu.onEditorSelection?(2)
        XCTAssertEqual(editor.selectedMenuIndex, 2)
        menu.onEditorEditRequested?(0)
        XCTAssertEqual(editor.editingMenuIndex, 0)
        editor.editingMenuIndex = nil
        menu.onEditorSlotDeleteRequested?(2)
        XCTAssertEqual(editor.slotPendingDeletion, editor.slotIDs[2])
        editor.cancelSlotDeletion()

        XCTAssertEqual(menu.presetPreview?("com.spinnet.fixture")?.title, "Fixture")
        XCTAssertTrue(menu.onPresetDrop?("com.spinnet.fixture", 1) == true)
        XCTAssertFalse(editor.menuSlots[1].isEmpty)
        editor.editingMenuIndex = nil
        XCTAssertTrue(menu.onPresetInsert?("com.spinnet.fixture", 2) == true)
        XCTAssertFalse(editor.menuSlots[2].isEmpty)
        editor.editingMenuIndex = nil

        let order = Array(editor.slotIDs.reversed())
        XCTAssertTrue(menu.onSlotDrop?(order, order[0]) == true)
        XCTAssertEqual(editor.slotIDs, order)
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(page.stage?.menuView === menu)

        XCTAssertTrue(editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))
        let occupied = try XCTUnwrap(editor.menuSlots.firstIndex { !$0.isEmpty })
        menu.onEditorSlotEmptyRequested?(occupied)
        XCTAssertTrue(editor.menuSlots[occupied].isEmpty)
        menu.onEditorSlotResetRequested?(occupied)
        XCTAssertFalse(editor.menuSlots[occupied].isEmpty)
        editor.editApp(nil)

        let well = try XCTUnwrap(find(SlotRemoveWellView.self, in: page))
        menu.onSlotDragPhase?(.moving)
        XCTAssertFalse(well.isHidden)
        XCTAssertFalse(well.isHot)
        menu.onSlotDragPhase?(.removing)
        XCTAssertTrue(well.isHot)
        XCTAssertTrue(menu.onEditorSlotRemove?(1) == true)
        menu.onSlotDragPhase?(nil)
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(well.isHidden)
        XCTAssertNotNil(editor.removalNotice)
        XCTAssertFalse(try XCTUnwrap(find(SlotRemovalToastView.self, in: page)).isHidden)

        model.selectPage(.appearance)
        page.layoutSubtreeIfNeeded()
        let preview = try XCTUnwrap(page.stage?.menuView)
        XCTAssertFalse(preview === menu)
        XCTAssertNil(preview.onEditorEditRequested)
        model.appearance.menuSize = "Large"
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(page.stage?.menuView === preview)
        model.selectPage(.menu)
        page.layoutSubtreeIfNeeded()
        XCTAssertFalse(page.stage?.menuView === menu)
        XCTAssertFalse(page.stage?.menuView === preview)
    }

    /// Moving the selection over the Menu changes only each card's help and
    /// Add: the Library keeps its cards rather than building them again.
    func testSelectingAnotherSlotKeepsTheLibraryCardsAndUpdatesTheirHelp() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        func cards() -> [PluginLibraryRowView] {
            func all(_ view: NSView) -> [PluginLibraryRowView] {
                ((view as? PluginLibraryRowView).map { [$0] } ?? []) + view.subviews.flatMap(all)
            }
            return all(page.column)
        }
        let editor = model.menuEditor
        let empty = try XCTUnwrap(editor.menuSlots.firstIndex { $0.isEmpty })
        editor.selectedMenuIndex = empty
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        page.column.layoutSubtreeIfNeeded()
        let before = cards()
        XCTAssertFalse(before.isEmpty)
        XCTAssertEqual(before.first?.toolTip, "Add to selected empty Slot or drag it to a Slot")

        XCTAssertTrue(menuPreset(in: editor, fill: empty))
        let occupied = empty
        editor.editingMenuIndex = nil
        editor.selectedMenuIndex = occupied
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        page.column.layoutSubtreeIfNeeded()
        // Filling a Slot changes where its Plugin sits, so that card is new.
        let filled = cards()

        let other = try XCTUnwrap(editor.menuSlots.firstIndex { $0.isEmpty })
        editor.selectedMenuIndex = other
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        page.column.layoutSubtreeIfNeeded()
        let after = cards()
        XCTAssertEqual(after.map(ObjectIdentifier.init), filled.map(ObjectIdentifier.init))
        editor.selectedMenuIndex = occupied
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        page.column.layoutSubtreeIfNeeded()
        XCTAssertEqual(cards().map(ObjectIdentifier.init), filled.map(ObjectIdentifier.init))
        XCTAssertEqual(cards().first { $0.preset.isAvailable && $0.preset.readiness == .readyToUse }?.toolTip,
                       "Drag this Preset to an empty Slot to add it")
    }

    private func menuPreset(in editor: MenuEditorModel, fill index: Int) -> Bool {
        editor.placePreset(pluginID: "com.spinnet.fixture", at: index)
    }

    func testPresetDropFromTheMountedLibrary() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        let row = try XCTUnwrap(find(PluginLibraryRowView.self, in: page.column))
        let menu = try XCTUnwrap(page.stage?.menuView)
        let board = NSPasteboard(name: .init(UUID().uuidString))
        defer { board.releaseGlobally() }
        // Probe the service independently of the Library writer and the Menu drop.
        let probe = UUID().uuidString
        guard board.setString(probe, forType: .string), board.string(forType: .string) == probe else {
            throw XCTSkip("The sandbox cannot write to the pasteboard.")
        }
        board.clearContents()
        let filled = model.editor.configuration.menu.slots.filter { $0.item != nil }.count
        XCTAssertTrue(board.writeObjects([try XCTUnwrap(row.dragPasteboardWriter())]))
        let hub = menu.convert(NSPoint(x: menu.bounds.midX, y: menu.bounds.midY), to: nil)
        let drag = SlotDraggingInfo(source: row, pasteboard: board, location: hub)
        XCTAssertEqual(menu.draggingEntered(drag), .copy)
        XCTAssertTrue(menu.performDragOperation(drag))
        // The hub drop fills the first empty Slot.
        XCTAssertEqual(model.editor.configuration.menu.slots.filter { $0.item != nil }.count, filled + 1)
    }

    func testRemovalNoticeUndoAndTimeoutRestart() async throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        let editor = model.menuEditor
        let toast = try XCTUnwrap(find(SlotRemovalToastView.self, in: page))
        let undo = try XCTUnwrap(find(NSButton.self, in: toast))
        let count = editor.menuSlots.count

        XCTAssertTrue(editor.removeSlotNow(at: 1))
        page.layoutSubtreeIfNeeded()
        XCTAssertFalse(toast.isHidden)
        undo.performClick(nil)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.menuSlots.count, count)
        XCTAssertTrue(toast.isHidden)

        XCTAssertTrue(editor.removeSlotNow(at: 1))
        page.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(1_500))
        XCTAssertTrue(editor.removeSlotNow(at: 1))
        page.layoutSubtreeIfNeeded()
        let newer = try XCTUnwrap(editor.removalNotice?.id)
        try await Task.sleep(for: .milliseconds(1_900))
        XCTAssertEqual(editor.removalNotice?.id, newer)
        XCTAssertFalse(toast.isHidden)
        try await Task.sleep(for: .milliseconds(1_600))
        page.layoutSubtreeIfNeeded()
        XCTAssertNil(editor.removalNotice)
        XCTAssertTrue(toast.isHidden)
    }

    func testStageActionsAndShortcuts() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        let editor = model.menuEditor
        let actions = try XCTUnwrap(find(SettingsStageActionsView.self, in: page))
        XCTAssertTrue(actions.primary.isEnabled)
        XCTAssertFalse(actions.undo.isEnabled)
        XCTAssertFalse(actions.redo.isEnabled)
        actions.primary.performClick(nil)
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(actions.undo.isEnabled)
        let count = editor.menuSlots.count

        let undo = try key(.command, in: window)
        let redo = try key([.command, .shift], in: window)
        XCTAssertTrue(page.performKeyEquivalent(with: undo))
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.menuSlots.count, count - 1)
        XCTAssertFalse(actions.undo.isEnabled)
        XCTAssertTrue(actions.redo.isEnabled)
        XCTAssertTrue(page.performKeyEquivalent(with: redo))
        XCTAssertEqual(editor.menuSlots.count, count)

        let textEditor = NSTextView(frame: NSRect(x: 0, y: 0, width: 80, height: 24))
        page.addSubview(textEditor)
        XCTAssertTrue(window.makeFirstResponder(textEditor))
        _ = page.performKeyEquivalent(with: undo)
        XCTAssertEqual(editor.menuSlots.count, count)
        window.makeFirstResponder(nil)
        textEditor.removeFromSuperview()

        for _ in editor.menuSlots.count..<12 { editor.addEmptySlot() }
        page.layoutSubtreeIfNeeded()
        XCTAssertFalse(actions.primary.isEnabled)
    }

    /// The controls at the top of the stage are a translucent neutral veil
    /// with a visible edge, on both stage pages: not a pale blue fill, and
    /// not bare text either.
    func testStageControlsAreTranslucentWithAnEdge() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        for (settingsPage, count) in [(SettingsPage.menu, 3), (.appearance, 2)] {
            model.selectPage(settingsPage)
            page.layoutSubtreeIfNeeded()
            let controls = [find(MenuAppSwitcherButton.self, in: page), find(SettingsStageActionsView.self, in: page)]
                .compactMap { $0 as NSView? }
            let shapes = controls.flatMap { findAll(SettingsStageControlShape.self, in: $0) }
            XCTAssertEqual(shapes.count, count)
            XCTAssertTrue(controls.allSatisfy { find(StageGlassView.self, in: $0) == nil })
            for shape in shapes where !HostStyle.reduceTransparency {
                shape.updateLayerColors()
                let layer = try XCTUnwrap(shape.layer)
                let fill = try XCTUnwrap(NSColor(cgColor: XCTUnwrap(layer.backgroundColor))?.usingColorSpace(.sRGB))
                XCTAssertEqual(fill.saturationComponent, 0, accuracy: 0.01)
                XCTAssertGreaterThan(fill.alphaComponent, 0.05)
                XCTAssertLessThan(fill.alphaComponent, 0.4)
                XCTAssertGreaterThan(layer.borderWidth, 0)
                XCTAssertGreaterThan(try XCTUnwrap(layer.borderColor).alpha, fill.alphaComponent)
            }
        }
    }

    func testAppSwitcherMenuAndEditingState() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        let editor = model.menuEditor
        let switcher = try XCTUnwrap(find(MenuAppSwitcherButton.self, in: page))
        XCTAssertTrue(editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))
        page.layoutSubtreeIfNeeded()

        let menu = switcher.makeMenu()
        XCTAssertEqual(menu.items.first { $0.title == "Safari" }?.state, .on)
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.map(\.title),
                       ["Default Menu", "Safari", "Add App", "Remove Safari…"])
        XCTAssertEqual(menu.items.first(where: { $0.title == "Add App" })?.submenu?.items.last?.title,
                       "Choose from Applications…")
        menu.performActionForItem(at: 0)
        page.layoutSubtreeIfNeeded()
        XCTAssertNil(editor.editedApp)
        switcher.makeMenu().performActionForItem(at: 2)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.editedApp?.name, "Safari")

        editor.requestEdit(at: 0)
        page.layoutSubtreeIfNeeded()
        XCTAssertFalse(switcher.isEnabled)
        editor.editingMenuIndex = nil
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(switcher.isEnabled)

        let current = switcher.makeMenu()
        let remove = try XCTUnwrap(current.items.firstIndex { $0.title == "Remove Safari…" })
        current.performActionForItem(at: remove)
        XCTAssertNil(editor.editedApp)
        XCTAssertTrue(editor.switcherApps.isEmpty)
    }

    private func mount(_ model: SettingsWindowModel) -> (NSWindow, SettingsEditorModeView) {
        let frame = NSRect(x: 0, y: 0, width: 1060, height: 800)
        let window = HostWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let page = SettingsEditorModeView(model: model)
        window.contentView?.addSubview(page)
        window.contentView?.addSubview(page.column)
        page.column.frame = NSRect(x: 648, y: 10, width: 392, height: 778)
        page.frame = NSRect(x: 10, y: 10, width: 622, height: 738)
        window.contentView?.layoutSubtreeIfNeeded()
        return (window, page)
    }

    private func findAll<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
        ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { findAll(type, in: $0) }
    }

    private func find<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        (view as? View) ?? view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func key(_ modifiers: NSEvent.ModifierFlags, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                     timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                     characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
    }
}
