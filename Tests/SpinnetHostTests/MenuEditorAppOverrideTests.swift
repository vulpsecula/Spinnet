import AppKit
import XCTest
import SpinnetCore
@testable import SpinnetHost

final class MenuEditorAppOverrideTests: XCTestCase {
    private let safari = AppBundleIdentifier(validating: "com.apple.Safari")!
    private let finder = AppBundleIdentifier(validating: "com.apple.finder")!
    private let fixture = "com.spinnet.fixture"
    private let other = "com.spinnet.other"

    func testTheSwitcherStartsAtTheDefaultMenuAndAddsOnlyAppsWithABundleIdentifier() throws {
        let model = try makeModel()
        let toast = HostUndoPresenter()
        model.undo = toast

        XCTAssertNil(model.editedApp)
        XCTAssertEqual(model.switcherApps, [])
        XCTAssertFalse(model.addApp(bundleIdentifier: nil, name: "Unbundled"))
        XCTAssertNil(model.editedApp)
        XCTAssertEqual(toast.shown?.title, "Apps without a bundle identifier cannot be added.")

        XCTAssertTrue(model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari"))

        XCTAssertEqual(model.editedApp, MenuEditorApp(bundleIdentifier: safari, name: "Safari"))
        XCTAssertEqual(model.switcherApps.map(\.name), ["Safari"])
    }

    func testAnAppsUnoverriddenSlotsShowTheDefaultMenuItemsAsInherited() throws {
        let model = try makeModel()
        let defaultTitles = model.menuSlots.map(\.title)

        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")

        XCTAssertEqual(model.menuSlots.map(\.title), defaultTitles)
        XCTAssertEqual(model.menuSlots.map(\.appOverride), [.inherited, .inherited, .inherited])
        model.editApp(nil)
        XCTAssertEqual(model.menuSlots.map(\.appOverride), [nil, nil, nil])
    }

    func testAddingAPresetForAnAppOverridesOnlyThatAppsSlotAndIsSaved() throws {
        let model = try makeModel()
        var saved: [HostConfiguration] = []
        model.onConfigurationChanged = { saved.append($0) }
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")

        XCTAssertTrue(model.placePreset(pluginID: fixture, at: 1))

        XCTAssertEqual(model.menuSlots[1].appOverride, .overridden)
        XCTAssertFalse(model.menuSlots[1].isEmpty)
        let configuration = try XCTUnwrap(saved.last)
        XCTAssertNotNil(configuration.menu.slots(for: safari)[1].item)
        XCTAssertNil(configuration.menu.slots(for: nil)[1].item)
        XCTAssertNil(configuration.menu.slots(for: finder)[1].item)

        model.undoSlotEdit()
        XCTAssertEqual(model.menuSlots[1].appOverride, .inherited)
        XCTAssertEqual(saved.last?.menu.overriddenApps, [])
    }

    func testReplacingAnInheritedMenuItemForAnAppNamesTheAppAndKeepsTheDefault() throws {
        let model = try makeModel()
        let toast = HostUndoPresenter()
        model.undo = toast
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        let defaultItem = model.editor.configuration.menu.slots(for: nil)[0].item

        XCTAssertTrue(model.placePreset(pluginID: fixture, at: 0))

        model.editingMenuIndex = nil
        XCTAssertEqual(toast.shown?.title, "Replaced Fixture in Slot 1 for Safari")
        XCTAssertEqual(model.menuSlots[0].appOverride, .overridden)
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil)[0].item, defaultItem)
        XCTAssertNotEqual(model.editor.configuration.menu.slots(for: safari)[0].item, defaultItem)
    }

    func testAnAppCanEmptyASlotAndResetItToTheDefault() throws {
        let model = try makeModel()
        let toast = HostUndoPresenter()
        model.undo = toast
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")

        model.emptySlot(at: 0)
        XCTAssertEqual(toast.shown?.title, "Emptied Slot 1 for Safari")
        XCTAssertTrue(model.menuSlots[0].isEmpty)
        XCTAssertEqual(model.menuSlots[0].appOverride, .overridden)
        XCTAssertEqual(model.editor.configuration.menu.slots(for: safari)[0].item, nil)

        model.resetSlotToDefault(at: 0)
        XCTAssertFalse(model.menuSlots[0].isEmpty)
        XCTAssertEqual(model.menuSlots[0].appOverride, .inherited)
        XCTAssertEqual(model.editor.configuration.menu.overriddenApps, [])
        XCTAssertEqual(toast.shown?.title, "Reset Slot 1 for Safari")
        toast.shownAction?.performClick(nil)
        XCTAssertEqual(model.menuSlots[0].appOverride, .overridden)
    }

    func testRemovingAnAppRemovesItsOverridesAndReturnsToTheDefaultMenu() throws {
        let model = try makeModel()
        var saved: [HostConfiguration] = []
        model.onConfigurationChanged = { saved.append($0) }
        let toast = HostUndoPresenter()
        model.undo = toast
        model.addApp(bundleIdentifier: "com.apple.finder", name: "Finder")
        model.emptySlot(at: 0)
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        model.emptySlot(at: 0)

        model.removeEditedApp()

        XCTAssertNil(model.editedApp)
        XCTAssertEqual(model.switcherApps.map(\.name), ["Finder"])
        XCTAssertEqual(saved.last?.menu.overriddenApps, [finder])
        XCTAssertEqual(toast.shown?.title, "Removed Safari and its App Overrides")
        model.undoSlotEdit()
        XCTAssertEqual(Set(model.editor.configuration.menu.overriddenApps), [finder, safari])
    }

    func testAppsWithSavedOverridesAreListedByName() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 2, for: safari)

        let model = MenuEditorModel(editor: editor, appName: { $0 == self.safari ? "Safari" : nil })

        XCTAssertNil(model.editedApp)
        XCTAssertEqual(model.switcherApps, [MenuEditorApp(bundleIdentifier: safari, name: "Safari")])
    }

    func testAddingAndDeletingSlotsOnlyResizesTheChosenAppsMenu() throws {
        let model = try makeModel()
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        let before = model.editor.configuration
        let originalIDs = model.slotIDs

        model.addEmptySlot()
        XCTAssertEqual(model.menuSlots.count, 4)
        XCTAssertEqual(model.selectedMenuIndex, 3)
        XCTAssertTrue(model.placePreset(pluginID: other, at: 3))
        XCTAssertTrue(model.deleteSlot(at: 0))
        XCTAssertEqual(model.menuSlots.map { $0.item?.title }, [nil, nil, "Other"])
        XCTAssertTrue(model.insertPreset(pluginID: fixture, at: 1))
        XCTAssertEqual(model.menuSlots.map { $0.item?.title }, [nil, "Fixture", nil, "Other"])
        let appIDs = model.slotIDs
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil), before.menu.slots)
        XCTAssertEqual(model.editor.configuration.menu.slots(for: finder), before.menu.slots)
        XCTAssertEqual(model.editor.configuration.action(with: ActionID("open-url")), before.actions.first)

        model.editApp(nil)
        XCTAssertEqual(model.slotIDs, originalIDs)
        model.editApp(finder)
        XCTAssertEqual(model.menuSlots.count, 3)
        model.editApp(safari)
        XCTAssertEqual(model.slotIDs, appIDs)
        XCTAssertEqual(model.menuSlots.count, 4)
        model.undoSlotEdit()
        XCTAssertEqual(model.menuSlots.map { $0.item?.title }, [nil, nil, "Other"])
        model.redoSlotEdit()
        XCTAssertEqual(model.slotIDs, appIDs)
        model.removeEditedApp()
        XCTAssertEqual(model.slotIDs, originalIDs)
        XCTAssertEqual(model.editor.configuration, before)
        model.undoSlotEdit()
        XCTAssertEqual(model.editedAppID, safari)
        XCTAssertEqual(model.slotIDs, appIDs)
    }

    func testAppDuplicateAlwaysInsertsBesideTheSourceEvenWhenEverySlotIsOccupied() throws {
        let model = try makeModel()
        model.editApp(safari)
        XCTAssertTrue(model.placePreset(pluginID: other, at: 1))
        XCTAssertTrue(model.placePreset(pluginID: fixture, at: 2))
        let before = model.editor.configuration, ids = model.slotIDs
        XCTAssertTrue(model.duplicateSlot(at: 1))
        XCTAssertEqual(model.menuSlots.map { $0.item?.title }, ["Fixture", "Other", "Other", "Fixture"])
        XCTAssertEqual(model.selectedMenuIndex, 2)
        XCTAssertEqual(model.slotIDs.enumerated().filter { $0.offset != 2 }.map(\.element), ids)
        XCTAssertEqual(model.editor.configuration.menu.slots(for: nil), before.menu.slots(for: nil))
        XCTAssertEqual(model.editor.configuration.menu.slots(for: finder), before.menu.slots(for: finder))
        model.undoSlotEdit()
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertEqual(model.slotIDs, ids)
    }

    func testIndependentSlotsRemainAttachedToTheirAppAcrossDefaultEditsAndUndo() throws {
        let model = try makeModel()
        let original = model.editor.configuration
        model.editApp(safari)
        XCTAssertTrue(model.deleteSlot(at: 2))
        let smaller = model.slotIDs
        model.editApp(finder)
        XCTAssertTrue(model.duplicateSlot(at: 0))
        let larger = model.slotIDs
        model.editApp(nil)
        XCTAssertTrue(model.deleteSlot(at: 2))
        model.editApp(safari)
        model.emptySlot(at: 0)
        model.editApp(nil)
        model.addEmptySlot()
        XCTAssertEqual(model.slotIDs.count, 3)
        model.editApp(safari)
        XCTAssertEqual(model.slotIDs, smaller)
        XCTAssertEqual(model.editorSlots.count, 2)
        XCTAssertTrue(model.menuSlots[0].isEmpty)
        model.editApp(finder)
        XCTAssertEqual(model.slotIDs, larger)
        XCTAssertEqual(model.editorSlots.count, 4)
        XCTAssertEqual(model.menuSlots[1].appOverride, .added)
        for _ in 0..<5 { model.undoSlotEdit() }
        XCTAssertEqual(model.editor.configuration, original)
        XCTAssertEqual(model.editedAppID, safari)
        for _ in 0..<5 { model.redoSlotEdit() }
        XCTAssertNil(model.editedAppID)
        model.editApp(safari)
        XCTAssertEqual(model.slotIDs, smaller)
        model.editApp(finder)
        XCTAssertEqual(model.slotIDs, larger)
    }

    func testAnAppSwapsOnlyTheTwoChosenSlotsInOneUndoableEdit() throws {
        let editor = try makeEditor()
        try editor.insertSlot(.empty, at: 3)
        try editor.placePreset(pluginID: PluginID(other), inSlotAt: 2, for: safari)
        try editor.emptySlot(at: 0, for: finder)
        let model = MenuEditorModel(editor: editor, appName: { _ in nil })
        model.editApp(safari)
        let before = editor.configuration
        let ids = model.slotIDs
        var saves: [HostConfiguration] = []
        model.onConfigurationChanged = { saves.append($0) }

        XCTAssertTrue(model.moveSlot(id: ids[0], to: 2))

        let after = editor.configuration
        XCTAssertEqual(saves, [after])
        XCTAssertEqual(model.slotIDs, ids)
        XCTAssertEqual(model.selectedMenuIndex, 2)
        XCTAssertEqual(model.menuSlots.map(\.appOverride), [.overridden, .inherited, .overridden, .inherited])
        XCTAssertEqual(model.menuSlots.map { $0.item?.title }, ["Other", nil, "Fixture", nil])
        XCTAssertEqual(after.menu.slots(for: safari)[0], before.menu.slots(for: safari)[2])
        XCTAssertNotEqual(after.menu.slots(for: safari)[2].item?.primaryActionID, before.menu.slots[0].item?.primaryActionID)
        XCTAssertEqual(after.menu.slots(for: nil), before.menu.slots(for: nil))
        XCTAssertEqual(after.menu.slots(for: finder), before.menu.slots(for: finder))

        model.editApp(finder)
        model.undoSlotEdit()
        XCTAssertEqual(model.editedAppID, safari)
        XCTAssertEqual(model.selectedMenuIndex, 0)
        XCTAssertEqual(editor.configuration, before)
        XCTAssertFalse(model.canUndoSlotEdit)
        model.redoSlotEdit()
        XCTAssertEqual(editor.configuration, after)
        XCTAssertEqual(model.selectedMenuIndex, 2)
    }

    func testAnAppCanDragAnEmptySlotAndResetTheResult() throws {
        let model = try makeModel()
        model.editApp(safari)
        let before = model.editor.configuration
        XCTAssertTrue(model.moveSlot(from: 1, to: 2))
        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertFalse(model.canUndoSlotEdit)
        XCTAssertEqual(model.selectedMenuIndex, 0)
        XCTAssertTrue(model.moveSlot(from: 1, to: 0))
        XCTAssertTrue(model.menuSlots[0].isEmpty)
        XCTAssertEqual(model.menuSlots[1].item?.title, "Fixture")
        XCTAssertEqual(model.menuSlots.map(\.appOverride), [.overridden, .overridden, .inherited])

        model.resetSlotToDefault(at: 0)
        model.resetSlotToDefault(at: 1)
        XCTAssertEqual(model.editor.configuration, before)
    }

    func testAnAppSwapAndDuplicateSurviveReopeningTheMenu() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Spinnet-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = HostConfigurationStore(fileURL: url)
        let model = try makeModel()
        let before = model.editor.configuration
        model.onConfigurationChanged = { configuration in
            do { try store.save(configuration) } catch { XCTFail(error.localizedDescription) }
        }
        model.editApp(safari)
        XCTAssertTrue(model.moveSlot(from: 0, to: 2))
        XCTAssertTrue(model.duplicateSlot(at: 2))
        XCTAssertEqual(model.selectedMenuIndex, 3)

        let editor = try makeEditor()
        editor.restore(try XCTUnwrap(HostConfigurationStore(fileURL: url).load()))
        let reopened = MenuEditorModel(editor: editor, appName: { _ in nil })
        XCTAssertEqual(editor.configuration.menu.slots(for: nil), before.menu.slots)
        XCTAssertEqual(editor.configuration.menu.slots(for: finder), before.menu.slots)
        reopened.showSlot(at: 3, for: safari)
        XCTAssertEqual(reopened.selectedMenuIndex, 3)
        XCTAssertEqual(reopened.menuSlots.map { $0.item?.title }, [nil, nil, "Fixture", "Fixture"])
        XCTAssertEqual(reopened.menuSlots.map(\.appOverride), [.overridden, .inherited, .overridden, .added])
        reopened.editApp(nil)
        XCTAssertEqual(reopened.selectedMenuIndex, 2)
        reopened.showSlot(at: 1, for: safari)
        XCTAssertEqual(reopened.editedAppID, safari)
        XCTAssertEqual(editor.configuration, model.editor.configuration)
    }

    func testSavingAnInheritedMenuItemUnchangedIsNotAnEdit() throws {
        let model = try makeModel()
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        let before = model.editor.configuration
        let app = model.editedAppID

        let draft = MenuItemConfigurationDraft(editor: model.editor, app: app, slotIndex: 0)
        model.saveMenuItemConfiguration(try draft.makeConfiguration())

        XCTAssertEqual(model.editor.configuration, before)
        XCTAssertEqual(model.menuSlots[0].appOverride, .inherited)
        XCTAssertFalse(model.canUndoSlotEdit)
    }

    func testPluginRemovalNamesTheAppOverridesThatUseThePlugin() throws {
        let model = try makeModel()
        let installer = PluginInstaller(menuEditor: model)
        installer.keptData = { _ in PluginKeptData(hasSettings: true) }
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        XCTAssertTrue(model.placePreset(pluginID: other, at: 2))
        model.addApp(bundleIdentifier: "com.apple.finder", name: "Finder")
        XCTAssertTrue(model.placePreset(pluginID: other, at: 1))
        XCTAssertTrue(model.placePreset(pluginID: other, at: 2))

        installer.requestRemoval(of: PluginID(other))

        XCTAssertEqual(
            installer.removalConsequence, "Slots 2 and 3 for Finder and Slot 3 for Safari become unavailable"
        )
    }

    func testPluginUsageNamesTheResizedMenusCurrentSlotNumbers() throws {
        let model = try makeModel()
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        XCTAssertTrue(model.placePreset(pluginID: other, at: 2))
        XCTAssertTrue(model.duplicateSlot(at: 2))
        XCTAssertTrue(model.deleteSlot(at: 1))
        XCTAssertEqual(model.usedSlots(of: PluginID(other)), "Slots 2 and 3 for Safari")
        XCTAssertTrue(model.moveSlot(from: 2, to: 0))
        XCTAssertEqual(model.usedSlots(of: PluginID(other)), "Slots 1 and 2 for Safari")
        XCTAssertEqual(model.usedSlots(of: PluginID(fixture)), "Slot 1 and Slot 3 for Safari")
    }

    func testPluginRemovalNamesDefaultSlotsAndAppOverridesTogether() throws {
        let model = try makeModel()
        let installer = PluginInstaller(menuEditor: model)
        installer.keptData = { _ in PluginKeptData(hasSettings: true) }
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        XCTAssertTrue(model.placePreset(pluginID: fixture, at: 1))

        installer.requestRemoval(of: PluginID(fixture))

        XCTAssertEqual(
            installer.removalConsequence, "Slot 1 and Slot 2 for Safari become unavailable"
        )
    }

    func testUndoingAnOverrideEditShowsTheAppItWasMadeFor() throws {
        let model = try makeModel()
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        model.emptySlot(at: 0)
        model.editApp(nil)

        model.undoSlotEdit()

        XCTAssertEqual(model.editedAppID, safari)
        XCTAssertEqual(model.menuSlots[0].appOverride, .inherited)

        model.editApp(nil)
        model.redoSlotEdit()

        XCTAssertEqual(model.editedAppID, safari)
        XCTAssertTrue(model.menuSlots[0].isEmpty)
        XCTAssertEqual(model.menuSlots[0].appOverride, .overridden)
    }

    func testUndoingAnArrangementShowsTheDefaultMenu() throws {
        let model = try makeModel()
        model.addEmptySlot()
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")

        model.undoSlotEdit()

        XCTAssertNil(model.editedAppID)
        XCTAssertEqual(model.menuSlots.count, 3)
    }

    func testTheEditedAppStaysInTheSwitcherWhenItsLastOverrideIsReset() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 2, for: safari)
        let model = MenuEditorModel(editor: editor, appName: { $0 == self.safari ? "Safari" : nil })
        model.editApp(safari)

        model.resetSlotToDefault(at: 2)

        XCTAssertEqual(model.editedAppID, safari)
        XCTAssertEqual(model.switcherApps, [MenuEditorApp(bundleIdentifier: safari, name: "Safari")])
    }

    func testShowingASlotOpensTheAppsMenuOnlyWhereTheAppHasItsOwn() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 0, for: safari)
        let model = MenuEditorModel(editor: editor, appName: { _ in "Safari" })

        model.showSlot(at: 0, for: safari)
        XCTAssertEqual(model.editedAppID, safari)
        XCTAssertEqual(model.selectedMenuIndex, 0)

        model.showSlot(at: 1, for: safari)
        XCTAssertNil(model.editedAppID)
        XCTAssertEqual(model.selectedMenuIndex, 1)
    }

    func testAppNamesAreLookedUpOncePerApp() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 2, for: safari)
        var lookups = 0
        let model = MenuEditorModel(editor: editor, appName: { _ in lookups += 1; return "Safari" })

        _ = model.switcherApps
        _ = model.switcherApps

        XCTAssertEqual(lookups, 1)
    }

    func testDeletingADefaultSlotWithAppOverridesNamesTheApps() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 0, for: safari)
        try editor.emptySlot(at: 0, for: finder)
        try editor.emptySlot(at: 2, for: finder)
        let model = MenuEditorModel(editor: editor, appName: { $0 == self.safari ? "Safari" : "Finder" })
        var saved: [HostConfiguration] = []
        model.onConfigurationChanged = { saved.append($0) }
        let toast = HostUndoPresenter()
        model.undo = toast

        XCTAssertTrue(model.deleteSlot(at: 0))

        XCTAssertEqual(toast.shown?.title, "Removed Slot 1 and its App Overrides for Finder and Safari")
        XCTAssertEqual(saved.last?.menu.slots.count, 2)
        XCTAssertEqual(saved.last?.menu.overriddenApps, [finder])
        model.undoSlotEdit()
        XCTAssertEqual(Set(model.editor.configuration.menu.overriddenApps), [finder, safari])
        XCTAssertTrue(model.editor.isOverridden(slotAt: 0, for: safari))
    }

    func testDeletingADefaultSlotWithoutAppOverridesDoesNotMentionThem() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 2, for: safari)
        let model = MenuEditorModel(editor: editor, appName: { _ in "Safari" })

        let toast = HostUndoPresenter()
        model.undo = toast
        XCTAssertTrue(model.deleteSlot(at: 1))

        XCTAssertEqual(toast.shown?.title, "Removed Slot 2")
        XCTAssertEqual(model.editor.configuration.menu.overriddenApps, [safari])
    }

    func testTheEditorCentreShowsMenuForTheDefaultAndTheEditedAppsIcon() throws {
        let icon = NSImage(size: NSSize(width: 8, height: 8))
        let safariURL = URL(fileURLWithPath: "/Applications/Safari.app")
        var loaded: [URL] = []
        let icons = CurrentAppIcons(environment: .init(
            load: { _, _ in nil },
            loadBundle: { url, _ in loaded.append(url); return url == safariURL ? icon : nil },
            background: { $0() }, main: { $0() }
        ))
        let model = MenuEditorModel(
            editor: try makeEditor(), appName: { _ in nil },
            appURL: { $0 == self.safari ? safariURL : URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") },
            appIcons: icons
        )

        XCTAssertNil(model.centre.label)
        XCTAssertNil(model.editedAppIcon)

        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        XCTAssertTrue(model.editedAppIcon === icon)
        XCTAssertNil(model.centre.label)

        model.addApp(bundleIdentifier: "com.apple.finder", name: "Finder")
        XCTAssertNil(model.editedAppIcon)
        XCTAssertEqual(model.centre.label, "Finder")

        model.editApp(safari)
        XCTAssertTrue(model.editedAppIcon === icon)
        model.editApp(nil)
        XCTAssertNil(model.editedAppIcon)
        XCTAssertNil(model.centre.label)
        XCTAssertEqual(loaded.count, 2)
    }

    func testAnEditedAppsIconArrivingAfterAnotherAppIsChosenIsNotShown() throws {
        var pending: [() -> Void] = []
        let icons = CurrentAppIcons(environment: .init(
            load: { _, _ in nil },
            loadBundle: { _, _ in NSImage(size: NSSize(width: 8, height: 8)) },
            background: { pending.append($0) }, main: { $0() }
        ))
        let model = MenuEditorModel(
            editor: try makeEditor(), appName: { _ in nil },
            appURL: { URL(fileURLWithPath: "/Applications/\($0.rawValue).app") },
            appIcons: icons
        )

        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        XCTAssertNil(model.editedAppIcon)
        XCTAssertEqual(model.centre.label, "Safari")
        model.editApp(nil)
        pending.forEach { $0() }

        XCTAssertNil(model.editedAppIcon)
        XCTAssertNil(model.centre.label)

        model.editApp(safari)
        XCTAssertNotNil(model.editedAppIcon)
    }

    func testRemovingTheEditedAppReturnsTheCentreToMenu() throws {
        let model = MenuEditorModel(
            editor: try makeEditor(), appName: { _ in nil },
            appURL: { _ in URL(fileURLWithPath: "/Applications/Safari.app") },
            appIcons: CurrentAppIcons(environment: .init(
                load: { _, _ in nil },
                loadBundle: { _, _ in NSImage(size: NSSize(width: 8, height: 8)) },
                background: { $0() }, main: { $0() }
            ))
        )
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        model.emptySlot(at: 0)

        model.removeEditedApp()

        XCTAssertNil(model.editedAppIcon)
        XCTAssertNil(model.centre.label)
    }

    func testAnEditedAppsBundleIsLookedUpOncePerApp() throws {
        var lookups: [AppBundleIdentifier] = []
        let model = MenuEditorModel(
            editor: try makeEditor(), appName: { _ in nil },
            appURL: { lookups.append($0); return URL(fileURLWithPath: "/Applications/\($0.rawValue).app") },
            appIcons: CurrentAppIcons(environment: .init(
                load: { _, _ in nil }, loadBundle: { _, _ in nil }, background: { $0() }, main: { $0() }
            ))
        )
        model.addApp(bundleIdentifier: "com.apple.Safari", name: "Safari")
        model.editApp(nil)
        model.editApp(safari)
        model.editApp(nil)
        model.editApp(safari)

        XCTAssertEqual(lookups, [safari])
    }

    func testTheEditorKeepsOnlyAFewEditedAppsIcons() throws {
        var reads: [String] = []
        let editorModel = MenuEditorModel(
            editor: try makeEditor(), appName: { _ in nil },
            appURL: { URL(fileURLWithPath: "/Applications/\($0.rawValue).app") },
            appIcons: CurrentAppIcons(environment: .init(
                load: { _, _ in nil },
                loadBundle: { url, side in
                    reads.append(url.lastPathComponent)
                    return NSImage(size: NSSize(width: side, height: side))
                },
                background: { $0() }, main: { $0() }
            ), capacity: MenuEditorModel.editedAppIconCapacity)
        )
        let apps = (0...MenuEditorModel.editedAppIconCapacity).map { "com.example.app\($0)" }
        apps.forEach { editorModel.addApp(bundleIdentifier: $0, name: $0) }
        reads = []

        editorModel.editApp(try XCTUnwrap(AppBundleIdentifier(validating: apps[0])))

        XCTAssertEqual(MenuEditorModel.editedAppIconCapacity, 4)
        XCTAssertEqual(reads, ["com.example.app0.app"])
    }

    func testTheEditedAppsIconIsReadLargeEnoughForTheEditorsCentre() throws {
        let view = RadialMenuView(
            slots: [.empty, .empty, .empty], mode: .editor,
            previewScale: MenuEditorModel.previewScale, previewCanvasDiameter: MenuEditorModel.previewCanvasDiameter
        )
        view.applyAppearance(MenuAppearanceConfiguration(menuSize: MenuAppearanceConfiguration.Size.large.rawValue,
                                                         hubSize: MenuAppearanceConfiguration.hubSizeRange.upperBound))
        view.showEditorCentre(MenuEditorCentre(appName: "Safari", appIcon: NSImage(size: NSSize(width: 8, height: 8))))
        let drawn = try XCTUnwrap(view.hubIconRect)
        let backing = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2

        XCTAssertGreaterThanOrEqual(CGFloat(MenuEditorModel.editedAppIconPixelSide), drawn.width * backing)
        XCTAssertLessThan(CGFloat(MenuEditorModel.editedAppIconPixelSide), drawn.width * backing + 2)
    }

    private func makeEditor() throws -> HostConfigurationEditor {
        let registry = PluginRegistry()
        let manifest = try PluginManifest(
            id: PluginID(fixture), name: "Fixture", version: "1.0.0", capabilities: [.openURL],
            commands: [CommandDeclaration(id: CommandID("fixture.open"), title: "Open URL", hostServiceID: "open.url")],
            preset: MenuItemPresetDeclaration(
                readiness: .readyToUse, isConfigurable: false,
                defaultPrimaryCommandID: CommandID("fixture.open"),
                defaultInputs: [CommandID("fixture.open"): .string("https://example.com")]
            )
        )
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
                                            manifest: manifest))
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/other.spinnetplugin"),
            manifest: PluginManifest(
                id: PluginID(other), name: "Other", version: "1.0.0", capabilities: [.openURL],
                commands: [CommandDeclaration(id: CommandID("other.open"), title: "Open Other", hostServiceID: "open.url")],
                preset: MenuItemPresetDeclaration(
                    readiness: .readyToUse, isConfigurable: false,
                    defaultInputs: [CommandID("other.open"): .string("https://example.org")]
                )
            )
        ))
        let action = try ActionConfiguration(id: ActionID("open-url"), pluginID: manifest.id,
                                             command: manifest.commands[0], input: .string("https://example.com"))
        let configuration = try HostConfiguration(actions: [action], menu: MenuConfiguration(slots: [
            .occupied(try MenuItemConfiguration(primaryActionID: action.id)), .empty, .empty
        ]))
        return HostConfigurationEditor(registry: registry, configuration: configuration)
    }

    private func makeModel() throws -> MenuEditorModel {
        MenuEditorModel(editor: try makeEditor(), appName: { _ in nil })
    }
}
