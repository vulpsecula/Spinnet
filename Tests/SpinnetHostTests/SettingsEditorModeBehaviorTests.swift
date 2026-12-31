import AppKit
import Combine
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
        let count = editor.menuSlots.count
        menu.onEditorSlotDeleteRequested?(2)
        XCTAssertEqual(editor.menuSlots.count, count - 1)
        editor.undoSlotEdit()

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
        page.layoutSubtreeIfNeeded()
        let occupied = try XCTUnwrap(editor.menuSlots.firstIndex { !$0.isEmpty })
        menu.onEditorSlotEmptyRequested?(occupied)
        XCTAssertTrue(editor.menuSlots[occupied].isEmpty)
        menu.onEditorSlotResetRequested?(occupied)
        XCTAssertFalse(editor.menuSlots[occupied].isEmpty)
        editor.editApp(nil)
        page.layoutSubtreeIfNeeded()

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
        XCTAssertTrue(model.undo.isOffering)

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

    func testAnAppDragCanReturnFromRemovalToSwapOrDeleteOnlyTheDraggedSlot() throws {
        let model = try makeEditorModeTestModel(), editor = model.menuEditor
        editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        XCTAssertTrue(menuPreset(in: editor, fill: 2))
        editor.editingMenuIndex = nil
        let before = model.editor.configuration, original = editor.editorSlots
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        let board = NSPasteboard(name: .init(UUID().uuidString))
        defer { board.releaseGlobally() }
        XCTAssertTrue(board.setString(original[0].id.uuidString, forType: RadialMenuView.slotPasteboardType))
        let location = slotCentre(2, in: menu)
        let drag = SlotDraggingInfo(source: menu, pasteboard: board, location: location)
        let expected = [2, 1, 0, 3].map { original[$0].id }
        menu.onSlotDragPhase?(.moving)
        XCTAssertEqual(menu.draggingEntered(drag), .move)
        XCTAssertEqual(menu.editorSlots.map(\.id), expected)
        XCTAssertEqual(menu.editorSlots.map(\.presentation.appOverride), [.overridden, .inherited, .overridden, .inherited])
        XCTAssertEqual(menu.slotDragPlaceholderIndex, 2)
        page.applyModelState()
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(menu.editorSlots.map(\.id), expected, "A refresh while dragging must keep the preview")
        let well = try XCTUnwrap(find(SlotRemoveWellView.self, in: page))
        XCTAssertFalse(well.isHidden)
        let off = window.convertPoint(toScreen: menu.convert(NSPoint(x: -40, y: -40), to: nil))
        menu.slotDragMoved(toScreen: off)
        XCTAssertTrue(menu.dragRemovalArmed)
        XCTAssertTrue(well.isHot)
        XCTAssertEqual(menu.editorSlots, Array(original.dropFirst()))
        menu.slotDragMoved(toScreen: window.convertPoint(toScreen: location))
        XCTAssertFalse(menu.dragRemovalArmed)
        XCTAssertEqual(menu.editorSlots.map(\.id), expected)
        XCTAssertEqual(model.editor.configuration, before)

        XCTAssertEqual(menu.draggingEntered(drag), .move)
        XCTAssertTrue(menu.performDragOperation(drag))
        XCTAssertNil(menu.slotDragPlaceholderIndex)
        XCTAssertEqual(menu.editorSlots.map(\.id), editor.slotIDs)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(menu.editorSlots, editor.editorSlots)
        XCTAssertEqual(menu.selectedIndex, 2)
        XCTAssertEqual(editor.menuSlots[0].item, original[2].presentation.item)
        XCTAssertEqual(editor.menuSlots[2].item?.title, original[0].presentation.item?.title)
        XCTAssertEqual(editor.menuSlots.map(\.appOverride), [.overridden, .inherited, .overridden, .inherited])
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil), before.menu.slots(for: nil))
        editor.undoSlotEdit()
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.editor.configuration, before)

        XCTAssertEqual(menu.draggingEntered(drag), .move)
        menu.slotDragMoved(toScreen: off)
        menu.slotDragEnded(atScreen: off, operation: [])
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.editorSlots, Array(original.dropFirst()))
        XCTAssertEqual(menu.editorSlots, editor.editorSlots)
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil), before.menu.slots(for: nil))
        XCTAssertEqual(model.editor.configuration.menu.slots(for: AppBundleIdentifier(validating: "com.apple.finder")),
                       before.menu.slots(for: nil))
        editor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration, before)
    }

    func testDuplicateOnlyUsesTheContextMenuAndInsertsBesideTheSourceInTheChosenMenu() throws {
        let model = try makeEditorModeTestModel(), editor = model.menuEditor
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        let before = model.editor.configuration
        let copy = try XCTUnwrap(contextMenu(at: 0, in: menu).item(withTitle: "Duplicate Slot"))
        XCTAssertEqual(copy.keyEquivalent, "")
        XCTAssertNil(copy.submenu)
        let shortcut = try duplicateShortcut(in: window)
        XCTAssertFalse(page.performKeyEquivalent(with: shortcut))
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(copy.action), to: copy.target, from: copy))
        XCTAssertEqual(editor.menuSlots.count, before.menu.slots.count + 1)
        XCTAssertEqual(editor.selectedMenuIndex, 1)
        XCTAssertFalse(editor.menuSlots[1].isEmpty)
        editor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration, before)

        editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(find(StageHintChipView.self, in: page)?.text, "Drag to swap Slots · Drag off the Menu to remove")
        XCTAssertFalse(page.performKeyEquivalent(with: shortcut))
        XCTAssertFalse(try page.performKeyEquivalent(with: duplicateShortcut(in: window, repeating: true)))
        XCTAssertEqual(model.editor.configuration, before)
        let appCopy = try XCTUnwrap(contextMenu(at: 0, in: menu).item(withTitle: "Duplicate Slot"))
        XCTAssertEqual(appCopy.keyEquivalent, "")
        XCTAssertNil(appCopy.submenu)
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(appCopy.action), to: appCopy.target, from: appCopy))
        XCTAssertEqual(editor.menuSlots.map(\.appOverride), [.inherited, .added, .inherited, .inherited, .inherited])
        XCTAssertEqual(editor.selectedMenuIndex, 1)
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil), before.menu.slots)
        page.layoutSubtreeIfNeeded()
        XCTAssertNil(try contextMenu(at: 2, in: menu).item(withTitle: "Duplicate Slot"))
        let added = try contextMenu(at: 1, in: menu)
        XCTAssertNil(added.item(withTitle: "Reset to Default"))
        let delete = try XCTUnwrap(added.item(withTitle: "Delete Slot"))
        XCTAssertTrue(delete.isEnabled)
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(delete.action), to: delete.target, from: delete))
        XCTAssertEqual(model.editor.configuration, before)
    }

    func testASlotCommandFromAnotherAppCannotEditTheCurrentMenu() throws {
        let model = try makeEditorModeTestModel(), editor = model.menuEditor
        editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        let context = try contextMenu(at: 0, in: menu)
        let copy = try XCTUnwrap(context.item(withTitle: "Duplicate Slot"))
        let removeItem = try XCTUnwrap(context.item(withTitle: "Delete Slot"))
        let empty = try XCTUnwrap(context.item(withTitle: "Empty Slot for This App"))
        let drop = try XCTUnwrap(menu.onSlotDrop)
        let delete = try XCTUnwrap(menu.onEditorSlotDeleteRequested)
        let remove = try XCTUnwrap(menu.onEditorSlotRemove)
        let insert = try XCTUnwrap(menu.onPresetInsert)
        let before = model.editor.configuration

        editor.addApp(bundleIdentifier: "com.apple.finder", name: "Finder")
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(empty.action), to: empty.target, from: empty))
        XCTAssertEqual(model.editor.configuration, before)
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(copy.action), to: copy.target, from: copy))
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(removeItem.action), to: removeItem.target, from: removeItem))
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(empty.action), to: empty.target, from: empty))
        XCTAssertFalse(drop(editor.slotIDs.reversed(), editor.slotIDs[0]))
        delete(0)
        XCTAssertFalse(remove(0))
        XCTAssertFalse(insert("com.spinnet.fixture", 1))
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertFalse(editor.canUndoSlotEdit)
    }

    func testAnOccupiedAppMenuInsertsWithoutReplacingAndDisablesDuplicateAtTheLimit() throws {
        let model = try makeEditorModeTestModel(), editor = model.menuEditor
        for index in 1..<editor.menuSlots.count {
            XCTAssertTrue(menuPreset(in: editor, fill: index))
            editor.editingMenuIndex = nil
        }
        editor.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        let before = model.editor.configuration
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        let context = try contextMenu(at: 0, in: menu)
        context.update()
        XCTAssertTrue(try XCTUnwrap(context.item(withTitle: "Delete Slot")).isEnabled)
        let copy = try XCTUnwrap(context.item(withTitle: "Duplicate Slot"))
        XCTAssertNil(copy.submenu)
        XCTAssertEqual(copy.keyEquivalent, "")
        assertFollowsTheIconRule(context)
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(copy.action), to: copy.target, from: copy))
        XCTAssertEqual(editor.selectedMenuIndex, 1)
        XCTAssertEqual(editor.menuSlots.map(\.appOverride), [.inherited, .added, .inherited, .inherited, .inherited])
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil), before.menu.slots)
        editor.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration, before)

        let tools = try XCTUnwrap(find(SettingsStageActionsView.self, in: page))
        XCTAssertTrue(tools.primary.isEnabled)
        tools.primary.performClick(nil)
        XCTAssertEqual(editor.menuSlots.count, 5)
        for _ in editor.menuSlots.count..<MenuConfiguration.maximumSlotCount { editor.addEmptySlot() }
        page.layoutSubtreeIfNeeded()
        XCTAssertFalse(tools.primary.isEnabled)
        let full = try contextMenu(at: 0, in: menu)
        full.update()
        let disabled = try XCTUnwrap(full.item(withTitle: "Duplicate Slot"))
        XCTAssertNil(disabled.submenu)
        XCTAssertFalse(disabled.isEnabled)
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil), before.menu.slots)
    }

    private func duplicateShortcut(in window: NSWindow, repeating: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "d", charactersIgnoringModifiers: "d", isARepeat: repeating, keyCode: 2
        ))
    }

    private func slotCentre(_ index: Int, in menu: RadialMenuView) -> NSPoint {
        let centre = NSPoint(x: menu.bounds.midX, y: menu.bounds.midY)
        return menu.convert(menu.geometryLayout.itemCenter(index: index, center: centre), to: nil)
    }

    private func contextMenu(at index: Int, in menu: RadialMenuView) throws -> NSMenu {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: slotCentre(index, in: menu), modifierFlags: [], timestamp: 0,
            windowNumber: try XCTUnwrap(menu.window).windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        return try XCTUnwrap(menu.menu(for: event))
    }

    func testHubSizeFollowsTheSliderLiveAndStaysInTheMenuEditor() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.appearance)
        model.appearance.menuSize = "Large"
        let (window, page) = mount(model)
        defer { window.close() }
        page.layoutSubtreeIfNeeded()
        let preview = try XCTUnwrap(page.stage?.menuView)
        let radius = preview.geometryLayout.outerRadius, hub = preview.hubRadius
        let slider = try XCTUnwrap(findAll(MenuSizeSliderView.self, in: page.column).first {
            $0.nativeSlider.accessibilityLabel() == "Hub Size"
        })
        slider.onEditingChanged?(true)
        slider.onValueChanged?(125)
        XCTAssertEqual(preview.hubRadius, hub * 1.25, accuracy: 0.01)
        XCTAssertEqual(preview.geometryLayout.outerRadius, radius)
        XCTAssertEqual(model.appearance.hubSize, 100)
        slider.onEditingChanged?(false)
        XCTAssertEqual(model.appearance.hubSize, 125)
        model.selectPage(.menu)
        page.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(page.stage?.menuView)
        XCTAssertEqual(editor.hubRadius / editor.geometryLayout.outerRadius, 63 * 1.25 / 213, accuracy: 0.001)
    }

    func testADragOnMenuSizeLaysOutNothingButTheMenu() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.appearance)
        let (window, page) = mount(model)
        defer { window.close() }
        page.layoutSubtreeIfNeeded()
        let menu = try XCTUnwrap(page.stage?.menuView), slider = try XCTUnwrap(find(MenuSizeSliderView.self, in: page.column))
        let field = try XCTUnwrap(find(MenuSizeControlView.self, in: page.column)?.subviews.compactMap { $0 as? NSTextField }.first { $0.isEditable })
        let radius = menu.geometryLayout.outerRadius

        func shown(_ percentage: CGFloat) -> CGFloat { radius * percentage / 100 }

        slider.onEditingChanged?(true)
        for size in [120.0, 140] {
            slider.nativeSlider.doubleValue = size
            slider.nativeSlider.sendAction(slider.nativeSlider.action, to: slider.nativeSlider.target)
            XCTAssertEqual(menu.geometryLayout.outerRadius, shown(size), accuracy: 0.01)
            XCTAssertEqual(field.stringValue, "\(Int(size))")
            XCTAssertFalse(page.needsLayout || page.column.needsLayout, "The page waits for the end of the drag")
            XCTAssertEqual(model.appearance.menuSize, "Medium")
        }
        slider.onEditingChanged?(false)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.appearance.menuSize, "140")
        XCTAssertEqual(menu.geometryLayout.outerRadius, shown(140), accuracy: 0.01)
        XCTAssertTrue(page.stage?.menuView === menu)
        model.appearance.undo()
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(menu.geometryLayout.outerRadius, radius, accuracy: 0.01)
    }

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

    func testAHoverOverTheMenuStaysInTheMenu() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        let editor = model.menuEditor
        let menu = try XCTUnwrap(page.stage?.menuView)
        func all<V: NSView>(_ type: V.Type, _ view: NSView) -> [V] {
            ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { all(type, $0) }
        }
        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        let slots = [0, 1].map { index -> Int in
            if editor.menuSlots[index].isEmpty { XCTAssertTrue(menuPreset(in: editor, fill: index)) }
            editor.editingMenuIndex = nil
            return index
        }
        let empty = try XCTUnwrap(editor.menuSlots.firstIndex { $0.isEmpty })
        settle()
        let cards = all(PluginLibraryRowView.self, page.column)
        XCTAssertFalse(cards.isEmpty)
        var announced = 0
        let observation = editor.objectWillChange.sink { announced += 1 }
        defer { observation.cancel() }
        func outOfDate() -> [NSView] { window.contentView.map { all(NSView.self, $0) }?.filter(\.needsLayout) ?? [] }

        menu.onEditorSelection?(slots[0])
        settle()
        XCTAssertEqual(all(PluginLibraryRowView.self, page.column).map(ObjectIdentifier.init), cards.map(ObjectIdentifier.init))

        menu.onEditorSelection?(slots[1])
        XCTAssertEqual(editor.selectedMenuIndex, slots[1])
        XCTAssertEqual(outOfDate(), [], "between two filled Slots nothing is laid out")
        XCTAssertTrue(cards.contains { $0.toolTip == "Drag this Preset to an empty Slot to add it" })

        menu.onEditorSelection?(empty)
        XCTAssertEqual(outOfDate(), [], "onto an empty Slot only help and Add change")
        XCTAssertTrue(cards.contains { $0.toolTip == "Add to selected empty Slot or drag it to a Slot" })
        XCTAssertEqual(announced, 0, "a hover is no change of the editor's model")

        let card = try XCTUnwrap(cards.first { $0.toolTip == "Add to selected empty Slot or drag it to a Slot" })
        let add = try XCTUnwrap(card.contextMenu().items.first { $0.isEnabled && $0.title.hasPrefix("Add") })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(add.action), to: add.target, from: add))
        XCTAssertFalse(editor.menuSlots[empty].isEmpty)
        XCTAssertGreaterThan(announced, 0)
    }

    func testTheSettingsWindowDoesNotFollowEveryModel() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.general)
        let root = SettingsRootViewController(model: model, openURL: { _ in true })
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = root
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        root.view.layoutSubtreeIfNeeded()
        XCTAssertFalse(root.view.needsLayout)

        model.appearance.menuSize = "Large"
        model.menuEditor.selectedMenuIndex = 1
        model.trigger.objectWillChange.send()
        XCTAssertFalse(root.view.needsLayout)
        model.appearance.textScale = try XCTUnwrap(HostTextScale.options.last)
        XCTAssertTrue(root.view.needsLayout)
        root.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(root.view.hostEnvironment.textScale, CGFloat(try XCTUnwrap(HostTextScale.options.last)))
        model.appearance.textScale = 1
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
        XCTAssertEqual(model.editor.configuration.menu.slots.filter { $0.item != nil }.count, filled + 1)
    }

    func testAppearanceResetsAtOnceWithUndo() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.appearance)
        let (window, page) = mount(model)
        defer { window.close() }
        func reset() throws -> SettingsStageActionsView {
            page.layoutSubtreeIfNeeded()
            return try XCTUnwrap(find(SettingsStageActionsView.self, in: page))
        }
        XCTAssertFalse(try reset().primary.isEnabled, "Nothing to put back")

        model.appearance.menuSize = "Large"
        XCTAssertTrue(try reset().primary.isEnabled)
        try reset().primary.performClick(nil)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.appearance.configuration, .defaultConfiguration)
        XCTAssertEqual(model.undo.shown?.title, "Appearance reset")
        model.undo.shownAction?.performClick(nil)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.appearance.menuSize, "Large")
        XCTAssertNil(model.undo.shown)

        try reset().primary.performClick(nil)
        model.appearance.theme = MenuAppearanceConfiguration.themeOptions[1]
        page.layoutSubtreeIfNeeded()
        XCTAssertNil(model.undo.shown, "Another change takes the offer away")
    }

    func testAppearancePreviewsOnlyConfiguredAlternatesAndNeverRunsThem() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.appearance)
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        model.trigger.alternateActionMode = .alternateRing
        page.layoutSubtreeIfNeeded()
        XCTAssertNil(menu.alternateRingItemIndex)
        let hint = try XCTUnwrap(find(StageHintChipView.self, in: page))
        XCTAssertEqual(hint.text, "Add Alternate Actions to a Slot to preview the ring.")
        let editor = model.menuEditor
        for index in [1, 2] {
            XCTAssertTrue(editor.placePreset(pluginID: "com.spinnet.fixture", at: index))
            editor.editingMenuIndex = nil
        }
        editor.selectMenuItem(at: 0)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(menu.alternateRingItemIndex, 1)
        XCTAssertFalse(hint.text.contains("Add Alternate Actions"))
        XCTAssertEqual(menu.alternateKeyPaths.count, 1)
        menu.onPrimarySelection = { _ in XCTFail("A preview cannot run the Primary Action") }
        menu.onAlternateActionSelection = { _, _ in XCTFail("A preview cannot run an Alternate Action") }
        func event(_ point: CGPoint, _ type: NSEvent.EventType = .mouseMoved) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: menu.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        }
        for size in [NSSize(width: 622, height: 658), NSSize(width: 622, height: 778)] {
            page.frame.size = size
            var previous: CGFloat = 0
            for percentage in [50, 100, 150] {
                model.appearance.menuSize = String(percentage)
                page.layoutSubtreeIfNeeded()
                let layout = menu.geometryLayout
                XCTAssertGreaterThan(layout.outerRadius, previous)
                previous = layout.outerRadius
                let centre = CGPoint(x: menu.bounds.midX, y: menu.bounds.midY)
                menu.mouseMoved(with: try event(layout.itemCenter(index: 2, center: centre)))
                XCTAssertEqual(menu.alternateRingItemIndex, 2)
                let ring = try XCTUnwrap(layout.alternateRing(itemIndex: 2, actionCount: 1))
                let point = ring.actionCenter(index: 0, center: centre)
                menu.mouseMoved(with: try event(point))
                XCTAssertEqual(menu.selectedAlternateIndex, 0)
                XCTAssertTrue(menu.bounds.contains(menu.glassShape.boundingBoxOfPath))
                menu.mouseDown(with: try event(point, .leftMouseDown))
                menu.mouseUp(with: try event(point, .leftMouseUp))
                menu.mouseMoved(with: try event(layout.itemCenter(index: 0, center: centre)))
                XCTAssertNil(menu.alternateRingItemIndex)
                menu.mouseExited(with: try event(.zero))
                XCTAssertEqual(menu.alternateRingItemIndex, 1)
                XCTAssertNil(menu.selectedAlternateIndex)
                XCTAssertEqual(editor.selectedMenuIndex, 0)
            }
        }
        model.trigger.alternateActionMode = .rightClick
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(menu.alternateKeyPaths.isEmpty)
        model.trigger.alternateActionMode = .alternateRing
        editor.selectMenuItem(at: 2)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(menu.alternateRingItemIndex, 2)
        model.selectPage(.menu)
        page.layoutSubtreeIfNeeded()
        XCTAssertNil(try XCTUnwrap(page.stage?.menuView).alternateRingItemIndex)
    }

    func testAppearanceUsesTheRuntimeGeometryIndependentlyOfWindowSize() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.appearance)
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        let screen = try XCTUnwrap(window.screen ?? NSScreen.main).usableFrame
        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 2))
        model.menuEditor.editingMenuIndex = nil
        for size in [NSSize(width: 622, height: 658), NSSize(width: 622, height: 738), NSSize(width: 1_142, height: 1_038)] {
            page.frame.size = size
            for mode in AlternateActionMode.allCases {
                model.trigger.alternateActionMode = mode
                for percentage in [50, 85.5, 100, 118, 140, 150] {
                    model.appearance.menuSize = "\(percentage)"
                    page.layoutSubtreeIfNeeded()
                    let layout = model.appearance.configuration.layout(slotCount: menu.slots.count)
                    let expected = mode == .alternateRing ? layout.fittingAlternateRing(in: screen) : layout
                    XCTAssertEqual(menu.geometryLayout, expected, "\(percentage)% in \(size), \(mode)")
                    XCTAssertEqual(menu.convert(menu.discPath.boundingBoxOfPath, to: page).width, 2 * expected.outerRadius, accuracy: 0.01)
                    XCTAssertEqual(menu.hubRadius, RadialMenuView.hubRadius(expected), accuracy: 0.01)
                }
            }
        }
    }

    func testAppearancePansOnlyOverflowAndRecentresWhenTheMenuFits() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.appearance)
        model.appearance.menuSize = "150"
        let (window, page) = mount(model)
        defer { window.close() }
        page.frame.size = NSSize(width: 622, height: 658)
        page.layoutSubtreeIfNeeded()
        let stage = try XCTUnwrap(page.stage)
        let viewport = try XCTUnwrap(stage.superview as? MenuStageViewport)
        let original = stage.frame
        let layout = stage.menuView.geometryLayout
        XCTAssertEqual(layout.outerRadius, 319.5, accuracy: 0.01)
        XCTAssertTrue(viewport.canPan)
        XCTAssertEqual(find(StageHintChipView.self, in: page)?.text, "Actual size · Drag to see more")
        let centre = NSPoint(x: viewport.bounds.midX, y: viewport.bounds.midY)
        let hit = try XCTUnwrap(viewport.hitTest(centre))
        XCTAssertTrue(hit === viewport)
        func mouse(_ type: NSEvent.EventType, dx: CGFloat, dy: CGFloat) throws -> NSEvent {
            let location = viewport.convert(NSPoint(x: centre.x + dx, y: centre.y + dy), to: nil)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        }
        hit.mouseDown(with: try mouse(.leftMouseDown, dx: 0, dy: 0))
        hit.mouseDragged(with: try mouse(.leftMouseDragged, dx: 12, dy: -20))
        XCTAssertEqual(stage.frame, original.offsetBy(dx: 12, dy: -20))
        hit.mouseDragged(with: try mouse(.leftMouseDragged, dx: 500, dy: 500))
        XCTAssertEqual(stage.frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(stage.frame.minY, 0, accuracy: 0.5)
        hit.mouseDragged(with: try mouse(.leftMouseDragged, dx: -500, dy: -500))
        hit.mouseUp(with: try mouse(.leftMouseUp, dx: -500, dy: -500))
        XCTAssertEqual(stage.frame.maxX, viewport.bounds.maxX, accuracy: 0.5)
        XCTAssertEqual(stage.frame.maxY, viewport.bounds.maxY - 52, accuracy: 0.5)
        XCTAssertEqual(stage.menuView.geometryLayout, layout)
        XCTAssertEqual(stage.backdrop?.origin.x, -stage.frame.minX)
        page.frame.size = NSSize(width: 960, height: 900)
        page.layoutSubtreeIfNeeded()
        XCTAssertFalse(viewport.canPan)
        XCTAssertEqual(stage.frame.midX, viewport.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(stage.frame.midY, viewport.bounds.midY + 18, accuracy: 0.5)
        XCTAssertEqual(stage.menuView.geometryLayout, layout)
        XCTAssertEqual(find(StageHintChipView.self, in: page)?.text, "Preview in Editor Mode")
    }

    func testRingPreviewTracksScreenLimitsEvenWithNoAlternates() throws {
        let model = try makeEditorModeTestModel()
        model.selectPage(.appearance)
        model.appearance.menuSize = "150"
        let (window, page) = mount(model)
        defer { window.close() }
        let menu = try XCTUnwrap(page.stage?.menuView)
        let nominal = model.appearance.configuration.layout(slotCount: menu.slots.count)
        for height: CGFloat in [720, 1_200, 860] {
            let screen = CGRect(x: 100, y: 30, width: 1_440, height: height)
            menu.previewAtActualSize(in: screen, mode: .alternateRing, ringSlot: nil)
            XCTAssertEqual(menu.geometryLayout, nominal.fittingAlternateRing(in: screen))
            XCTAssertNil(menu.alternateRingItemIndex)
            menu.previewAtActualSize(in: screen, mode: .rightClick, ringSlot: nil)
            XCTAssertEqual(menu.geometryLayout, nominal)
        }
    }

    func testARaisedSlotsHintClearsTheMenuAtEveryStageSize() throws {
        let model = try makeEditorModeTestModel(), editor = model.menuEditor
        let (window, page) = mount(model)
        defer { window.close() }
        while editor.menuSlots.count > 1 { XCTAssertTrue(editor.deleteSlot(at: 0)) }
        while editor.menuSlots.count < 12 {
            XCTAssertTrue(editor.insertPreset(pluginID: "com.spinnet.fixture", at: 0))
            editor.editingMenuIndex = nil
            for size in [NSSize(width: 622, height: 658), NSSize(width: 622, height: 738), NSSize(width: 1_142, height: 1_038),
                         NSSize(width: 520, height: 480)] {
                page.frame.size = size
                page.layoutSubtreeIfNeeded()
                let stage = try XCTUnwrap(page.stage), menu = stage.menuView, layout = menu.geometryLayout
                XCTAssertTrue(page.bounds.contains(page.convert(stage.bounds, from: stage)))
                let centre = CGPoint(x: menu.bounds.midX, y: menu.bounds.midY)
                for index in editor.menuSlots.indices {
                    for width in [90, 200, 330] as [CGFloat] {
                        let chip = menu.hintRect(size: NSSize(width: width, height: 32), at: index, using: layout, in: menu.bounds)
                        let reach = RadialMenuView.hintShadowReach, name = "Slot \(index) of \(editor.menuSlots.count), \(width) in \(size)"
                        XCTAssertTrue(menu.bounds.contains(chip.insetBy(dx: -reach, dy: -reach)), name)
                        let gap = hypot(max(chip.minX - centre.x, 0, centre.x - chip.maxX), max(chip.minY - centre.y, 0, centre.y - chip.maxY))
                        XCTAssertGreaterThan(gap, layout.outerRadius + menu.raise(for: layout), name)
                    }
                }
            }
        }
    }

    func testALongNameTakesTwoLinesOnTheStageAsOnTheMenu() throws {
        let model = try makeEditorModeTestModel()
        let (window, page) = mount(model)
        defer { window.close() }
        let id = ActionID("fixture"), names = ["OCR", "Window Position", "Clipboard History", "Translate Selection"]
        for count in 5...11 {
            let slots = try (0..<count).map { index in
                EditorMenuSlot(id: UUID(), presentation: .occupied(MenuItemPresentation(
                    configuration: try MenuItemConfiguration(primaryActionID: id),
                    primaryAction: MenuActionPresentation(actionID: id, title: names[index % 4], availability: .available),
                    alternateActions: [], defaultTitle: names[index % 4], icon: MenuItemIcon(symbolName: "star"))))
            }
            for look in ["Regular", "Semibold"] {
                let appearance = MenuAppearanceConfiguration(menuSize: "90", fontWeight: look).atMediumSize
                let menu = try XCTUnwrap(page.stage).menuView
                menu.updateEditorSlots(slots, appearance: appearance)
                let runtime = RadialMenuView(slots: slots.map(\.presentation), mode: .runtime)
                runtime.update(slots: slots.map(\.presentation), appearance: appearance)
                for index in slots.indices {
                    menu.selectEditorItem(at: index)
                    let name = "\(names[index % 4]), Slot \(index) of \(count), \(look)"
                    let height = menu.menuTitleRect(at: index).height
                    XCTAssertEqual(height, runtime.menuTitleRect(at: index).height, name)
                    if count >= 10 { XCTAssertEqual(height, menu.menuTitleRect(at: 0).height, name) }
                    if count == 7 { XCTAssertEqual(height, menu.menuTitleRect(at: 0).height * (index % 4 == 0 ? 1 : 2), name) }
                    let key = menu.at(.infinity) { menu.keyPath(at: index) }, edit = menu.editorEditButtonRect(at: index)
                    XCTAssertFalse(edit.isEmpty, name)
                    for corner in [CGPoint(x: edit.minX, y: edit.minY), CGPoint(x: edit.maxX, y: edit.minY)] {
                        XCTAssertTrue(key.contains(corner), "Edit lies on \(name)")
                    }
                }
            }
        }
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

        func list() throws -> AppListView {
            switcher.list.present(under: switcher)
            return try XCTUnwrap(switcher.list.listView)
        }
        func choose(_ name: String, in view: AppListView) throws {
            let row = try XCTUnwrap(view.model.rows.first { $0.app?.name == name })
            view.onChoose(try XCTUnwrap(row.app))
        }
        var open = try list()
        XCTAssertEqual(open.model.highlightedApp?.name, "Safari", "opens on the App whose Menu is shown")
        XCTAssertEqual(open.model.content.leading.map(\.title), [nil, "Have their own Menu"])
        XCTAssertEqual(open.model.content.leading.last?.items.first?.detail, "4 Slots")
        XCTAssertEqual(open.model.content.removal?.title, "Remove Safari’s Menu")
        try choose("Default Menu", in: open)
        page.layoutSubtreeIfNeeded()
        XCTAssertNil(editor.editedApp)
        open = try list()
        XCTAssertNil(open.model.content.removal, "the default Menu cannot be removed")
        try choose("Safari", in: open)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.editedApp?.name, "Safari")

        editor.requestEdit(at: 0)
        page.layoutSubtreeIfNeeded()
        XCTAssertFalse(switcher.isEnabled)
        editor.editingMenuIndex = nil
        page.layoutSubtreeIfNeeded()
        XCTAssertTrue(switcher.isEnabled)

        editor.addEmptySlot()
        XCTAssertEqual(try list().model.content.leading.last?.items.first?.detail, "5 Slots")
        try list().onRemoval()
        XCTAssertNil(editor.editedApp)
        XCTAssertTrue(editor.switcherApps.isEmpty)
    }

    private func mount(_ model: SettingsWindowModel) -> (NSWindow, SettingsEditorModeView) {
        // Off the screen, where the user's own pointer never crosses the Menu.
        let frame = NSRect(x: -4000, y: 0, width: 1060, height: 800)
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
