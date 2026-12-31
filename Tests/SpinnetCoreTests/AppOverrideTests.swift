import Foundation
import XCTest
@testable import SpinnetCore

final class AppOverrideTests: XCTestCase {
    private let safari = AppBundleIdentifier(validating: "com.apple.Safari")!
    private let finder = AppBundleIdentifier(validating: "com.apple.finder")!

    func testCurrentAppOverridesReplaceOrEmptyTheirSlotsAndOtherAppsGetTheDefaultMenu() throws {
        let configuration = try HostConfiguration(
            actions: [action("open"), action("copy"), action("safari-copy")],
            menu: MenuConfiguration(slots: [
                MenuSlotConfiguration(
                    item: item("open"),
                    appOverrides: [safari: .item(item("safari-copy"))]
                ),
                MenuSlotConfiguration(item: item("copy"), appOverrides: [finder: .empty]),
                .empty
            ])
        )

        XCTAssertEqual(presented(configuration, for: safari), ["safari-copy", "copy", nil])
        XCTAssertEqual(presented(configuration, for: finder), ["open", nil, nil])
        XCTAssertEqual(presented(configuration, for: AppBundleIdentifier(validating: "com.example.other")!), ["open", "copy", nil])
        XCTAssertEqual(presented(configuration, for: nil), ["open", "copy", nil])
    }

    func testConfigurationSavedBeforeAppOverridesLoadsUnchangedAndSavesInTheSameShape() throws {
        let saved = """
        {
          "actions": [
            {"id": "open", "pluginID": "com.spinnet.fixture", "commandID": "fixture.copy",
             "title": "Copy", "execution": "host", "hostServiceID": "open.url", "input": ""}
          ],
          "menu": {
            "slots": [
              {"item": {"primary_action_id": "open", "alternate_action_ids": [], "alias": "Mine"}},
              {"item": null}
            ]
          }
        }
        """
        let configuration = try JSONDecoder().decode(HostConfiguration.self, from: Data(saved.utf8))

        XCTAssertEqual(configuration.menu.slots.map(\.appOverrides), [[:], [:]])
        XCTAssertEqual(configuration.menu.slots[0].item?.alias, "Mine")
        XCTAssertEqual(configuration.menu.overriddenApps, [])
        XCTAssertEqual(presented(configuration, for: safari), ["open", nil])

        let resaved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any]
        let slots = try XCTUnwrap((resaved?["menu"] as? [String: Any])?["slots"] as? [[String: Any]])
        XCTAssertEqual(slots.map { $0.keys.sorted() }, [["item"], ["item"]])
    }

    func testAppOverridesSurviveAStoreRecreation() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetTests-\(UUID().uuidString)")
        let url = directory.appendingPathComponent("configuration.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = try HostConfiguration(
            actions: [action("open"), action("safari-copy")],
            menu: MenuConfiguration(slots: [
                MenuSlotConfiguration(item: item("open"), appOverrides: [safari: .item(item("safari-copy"))]),
                MenuSlotConfiguration(item: nil, appOverrides: [finder: .empty])
            ])
        )

        try HostConfigurationStore(fileURL: url).save(configuration)
        let restored = try XCTUnwrap(HostConfigurationStore(fileURL: url).load())

        XCTAssertEqual(restored, configuration)
        XCTAssertEqual(Set(restored.menu.overriddenApps), [finder, safari])
        XCTAssertEqual(presented(restored, for: safari), ["safari-copy", nil])
    }

    func testAnOverrideMenuItemMustBindItsOwnKnownActions() throws {
        XCTAssertThrowsError(try MenuConfiguration(slots: [
            MenuSlotConfiguration(item: item("open"), appOverrides: [safari: .item(item("open"))])
        ]))
        XCTAssertThrowsError(try HostConfiguration(
            actions: [action("open")],
            menu: MenuConfiguration(slots: [
                MenuSlotConfiguration(item: item("open"), appOverrides: [safari: .item(item("missing"))])
            ])
        ))
        XCTAssertNil(AppBundleIdentifier(validating: " "))
        XCTAssertNil(AppBundleIdentifier(rawValue: ""))
    }

    func testAddingALibraryPresetWhileAnAppIsEditedOverridesOnlyThatAppsSlot() throws {
        let editor = try makeEditor()

        try editor.placePreset(pluginID: other, inSlotAt: 1, for: safari)
        try editor.placePreset(pluginID: other, inSlotAt: 0, replacing: true, for: safari)

        let configuration = editor.configuration
        XCTAssertEqual(presented(configuration, for: nil), ["open", nil])
        XCTAssertEqual(presented(configuration, for: finder), ["open", nil])
        let safariSlots = configuration.menu.slots(for: safari)
        XCTAssertEqual(safariSlots.compactMap(\.item).count, 2)
        XCTAssertEqual(pluginIDs(of: safariSlots, in: configuration), [other, other])
        XCTAssertTrue(editor.isOverridden(slotAt: 0, for: safari))
        XCTAssertTrue(editor.isOverridden(slotAt: 1, for: safari))
        XCTAssertFalse(editor.isOverridden(slotAt: 0, for: finder))
        XCTAssertNotNil(configuration.actions.first { $0.id == ActionID("open") })
    }

    func testEditingAnInheritedMenuItemForAnAppGivesItsOverrideItsOwnActions() throws {
        let editor = try makeEditor()

        XCTAssertFalse(editor.isOverridden(slotAt: 0, for: safari))
        editor.restore(try editor.configuredMenuItem(
            at: 0, pluginID: fixture, primaryCommandID: CommandID("fixture.copy"),
            inputs: [CommandID("fixture.copy"): .string("https://safari.example")], for: safari
        ))
        editor.restore(try editor.presentedMenuItem(in: editor.configuration, at: 0, alias: "Safari Copy", icon: nil, for: safari))

        let configuration = editor.configuration
        XCTAssertTrue(editor.isOverridden(slotAt: 0, for: safari))
        let override = try XCTUnwrap(configuration.menu.slots(for: safari)[0].item)
        XCTAssertNotEqual(override.primaryActionID, ActionID("open"))
        XCTAssertEqual(override.alias, "Safari Copy")
        XCTAssertEqual(input(of: override.primaryActionID, in: configuration), .string("https://safari.example"))
        let defaultItem = try XCTUnwrap(configuration.menu.slots(for: nil)[0].item)
        XCTAssertEqual(defaultItem.primaryActionID, ActionID("open"))
        XCTAssertNil(defaultItem.alias)
        XCTAssertEqual(input(of: ActionID("open"), in: configuration), .string("https://example.com"))
    }

    func testAConfigurationSheetCandidateForAnAppLeavesTheEditorUnchanged() throws {
        let editor = try makeEditor()
        let before = editor.configuration

        let candidate = try editor.configuredMenuItem(
            at: 0, pluginID: fixture, primaryCommandID: CommandID("fixture.copy"),
            inputs: [CommandID("fixture.copy"): .string("https://safari.example")], for: safari
        )
        let named = try editor.presentedMenuItem(in: candidate, at: 0, alias: "Named", icon: nil, for: safari)

        XCTAssertEqual(editor.configuration, before)
        XCTAssertEqual(named.menu.slots(for: safari)[0].item?.alias, "Named")
        XCTAssertNil(named.menu.slots(for: nil)[0].item?.alias)
        XCTAssertEqual(named.menu.slots(for: safari)[0].item.map { input(of: $0.primaryActionID, in: named) },
                       .string("https://safari.example"))
    }

    func testAnAppCanEmptyASlotAndResetItToTheDefault() throws {
        let editor = try makeEditor()
        editor.restore(try editor.configuredMenuItem(
            at: 0, pluginID: fixture, primaryCommandID: CommandID("fixture.copy"),
            inputs: [CommandID("fixture.copy"): .string("https://safari.example")], for: safari
        ))
        let overrideActionID = try XCTUnwrap(editor.configuration.menu.slots(for: safari)[0].item?.primaryActionID)

        try editor.emptySlot(at: 0, for: safari)
        XCTAssertEqual(presented(editor.configuration, for: safari), [nil, nil])
        XCTAssertTrue(editor.isOverridden(slotAt: 0, for: safari))
        XCTAssertFalse(editor.configuration.actions.contains { $0.id == overrideActionID })

        try editor.resetSlotToDefault(at: 0, for: safari)
        XCTAssertEqual(presented(editor.configuration, for: safari), ["open", nil])
        XCTAssertFalse(editor.isOverridden(slotAt: 0, for: safari))
        XCTAssertEqual(editor.configuration.menu.overriddenApps, [])
    }

    func testResettingAnOverriddenMenuItemForgetsItsActions() throws {
        let editor = try makeEditor()
        try editor.placePreset(pluginID: other, inSlotAt: 1, for: safari)
        let overrideActionIDs = try XCTUnwrap(editor.configuration.menu.slots(for: safari)[1].item?.boundActionIDs)

        try editor.resetSlotToDefault(at: 1, for: safari)

        XCTAssertEqual(editor.configuration.actions.map(\.id), [ActionID("open")])
        XCTAssertFalse(overrideActionIDs.isEmpty)
    }

    func testRemovingAnAppRemovesAllItsOverridesAndKeepsOtherApps() throws {
        let editor = try makeEditor()
        try editor.placePreset(pluginID: other, inSlotAt: 1, for: safari)
        try editor.emptySlot(at: 0, for: safari)
        try editor.emptySlot(at: 0, for: finder)

        try editor.removeApp(safari)

        XCTAssertEqual(editor.configuration.menu.overriddenApps, [finder])
        XCTAssertEqual(presented(editor.configuration, for: safari), ["open", nil])
        XCTAssertEqual(presented(editor.configuration, for: finder), [nil, nil])
        XCTAssertEqual(editor.configuration.actions.map(\.id), [ActionID("open")])
    }

    func testOnlyAnOverriddenSlotCanBeResetToTheDefault() throws {
        let editor = try makeEditor()

        XCTAssertThrowsError(try editor.resetSlotToDefault(at: 0, for: safari))
        XCTAssertThrowsError(try editor.emptySlot(at: 5, for: safari))
    }

    func testArrangingSlotsCarriesTheirAppOverrides() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 0, for: safari)

        try editor.reorderSlots(order: [1, 0])

        XCTAssertEqual(presented(editor.configuration, for: nil), [nil, "open"])
        XCTAssertEqual(presented(editor.configuration, for: safari), [nil, nil])
        XCTAssertTrue(editor.isOverridden(slotAt: 1, for: safari))
    }

    func testAppOnlyReorderingPreservesExistingBindingsAndCopiesOnlyMovedDefaults() throws {
        let editor = try makeEditor()
        try editor.insertSlot(.empty, at: 2)
        try editor.placePreset(pluginID: other, inSlotAt: 1)
        try editor.placePreset(pluginID: other, inSlotAt: 2, for: safari)
        try editor.emptySlot(at: 0, for: finder)
        let before = editor.configuration
        let safariItem = try XCTUnwrap(before.menu.slots[2].appOverrides[safari]?.item)

        try editor.reorderSlots(order: [2, 1, 0], for: safari)

        let after = editor.configuration
        XCTAssertEqual(after.menu.slots(for: nil), before.menu.slots(for: nil))
        XCTAssertEqual(after.menu.slots(for: finder), before.menu.slots(for: finder))
        XCTAssertEqual(after.menu.slots[0].appOverrides[safari], .item(safariItem))
        XCTAssertEqual(after.menu.slots[1], before.menu.slots[1])
        XCTAssertEqual(after.actions.count, before.actions.count + 1)
        let copy = try XCTUnwrap(after.menu.slots[2].appOverrides[safari]?.item)
        XCTAssertNotEqual(copy.primaryActionID, ActionID("open"))
        XCTAssertTrue(try XCTUnwrap(after.action(with: copy.primaryActionID))
            .doesTheSame(as: XCTUnwrap(before.action(with: ActionID("open")))))

        try editor.reorderSlots(order: [2, 1, 0], for: safari)
        try editor.reorderSlots(order: [2, 1, 0], for: safari)
        XCTAssertEqual(editor.configuration.actions.count, after.actions.count)
        try editor.removeApp(safari)
        XCTAssertEqual(editor.configuration.actions, before.actions.filter { $0.id != safariItem.primaryActionID })
    }

    func testDuplicatingKeepsTheCompleteConfigurationEvenWithoutThePlugin() throws {
        let actions = [action("primary"), action("one", command: "first"), action("two", command: "second")]
        let original = try MenuItemConfiguration(
            primaryActionID: actions[0].id, alternateActionIDs: [actions[1].id],
            disabledAlternateActionIDs: [actions[2].id], alternateActionOrder: [actions[2].id, actions[1].id],
            alias: "Saved", icon: .lucide("bookmark"), iconColor: .ochre
        )
        let source = MenuSlotConfiguration(item: original, appOverrides: [finder: .empty])
        let configuration = try HostConfiguration(actions: actions, menu: MenuConfiguration(slots: [source, .empty]))
        let editor = HostConfigurationEditor(registry: PluginRegistry(), configuration: configuration)
        XCTAssertEqual(try editor.duplicateSlot(at: 0), 1)
        XCTAssertEqual(try editor.duplicateSlot(at: 0, for: safari), 1)

        let data = try JSONEncoder().encode(editor.configuration)
        let saved = try JSONDecoder().decode(HostConfiguration.self, from: data)
        XCTAssertEqual(saved, editor.configuration)
        XCTAssertEqual(saved.menu.slots[0], source)
        XCTAssertEqual(saved.menu.slots[1].appOverrides, [:])
        XCTAssertNil(saved.menu.slots[2].item)
        XCTAssertEqual(saved.actions.count, 9)
        XCTAssertEqual(saved.menu.slots(for: safari).count, 4)
        XCTAssertEqual(saved.menu.slots(for: finder).count, 3)
        let copies = try [XCTUnwrap(saved.menu.slots[1].item), XCTUnwrap(saved.menu.slots(for: safari)[1].item)]
        for copy in copies {
            XCTAssertTrue(Set(copy.boundActionIDs).isDisjoint(with: original.boundActionIDs))
            XCTAssertEqual(copy.alias, original.alias)
            XCTAssertEqual(copy.icon, original.icon)
            XCTAssertEqual(copy.iconColor, original.iconColor)
            XCTAssertEqual(copy.alternateActionOrder, copy.disabledAlternateActionIDs + copy.alternateActionIDs)
            XCTAssertEqual(copy.alternateActionIDs.count, 1)
            XCTAssertEqual(copy.disabledAlternateActionIDs.count, 1)
            for (oldID, newID) in zip(original.boundActionIDs, copy.boundActionIDs) {
                let old = try XCTUnwrap(saved.action(with: oldID))
                XCTAssertEqual(saved.action(with: newID), try old.with(id: newID))
            }
        }
    }

    func testAddingOrRemovingAnAppSlotPreservesOverridesAndLinksAfterTheInsertionPoint() throws {
        let editor = try makeEditor()
        try editor.placePreset(pluginID: other, inSlotAt: 1, for: safari)
        try editor.emptySlot(at: 0, for: finder)
        let before = editor.configuration
        let owned = try XCTUnwrap(before.menu.slots(for: safari)[1].item)
        let inserted = try editor.duplicateSlot(at: 0, for: safari)
        let after = editor.configuration
        XCTAssertEqual(inserted, 1)
        XCTAssertEqual(after.menu.slots(for: nil), before.menu.slots(for: nil))
        XCTAssertEqual(after.menu.slots(for: finder), before.menu.slots(for: finder))
        XCTAssertEqual(after.menu.slots(for: safari)[2].item, owned)
        XCTAssertEqual(after.menu.appSlots(for: safari).map(\.defaultIndex), [0, nil, 1])
        XCTAssertThrowsError(try editor.resetSlotToDefault(at: inserted, for: safari))
        XCTAssertEqual(editor.configuration, after)
        try editor.removeSlot(at: inserted, for: safari)
        XCTAssertEqual(editor.configuration, before)

        try editor.removeSlot(at: 0, for: safari)
        XCTAssertEqual(editor.configuration.menu.slots(for: safari).map(\.item), [owned])
        XCTAssertEqual(editor.configuration.actions, before.actions)
        XCTAssertThrowsError(try editor.removeSlot(at: 0, for: safari))
        try editor.resetSlotToDefault(at: 0, for: safari)
        XCTAssertNil(editor.configuration.action(with: owned.primaryActionID))
        XCTAssertEqual(editor.configuration.menu.slots(for: safari), [.empty])
        XCTAssertEqual(editor.configuration.menu.slots(for: finder), before.menu.slots(for: finder))
        try editor.removeApp(safari)
        XCTAssertEqual(editor.configuration.menu.overriddenApps, [finder])
        XCTAssertEqual(editor.configuration.menu.slots(for: safari), before.menu.slots(for: nil))
    }

    func testDefaultEditsPreserveIndependentSlotOrderAndKeepInheritedItemsCurrent() throws {
        let editor = try makeEditor()
        try editor.insertSlot(.empty, at: 0, for: safari)
        try editor.insertSlot(.empty, at: 2, for: finder)
        try editor.emptySlot(at: 0, for: finder)
        try editor.insertSlot(.empty, at: 0)
        try editor.reorderSlots(order: [2, 0, 1])
        XCTAssertEqual(editor.configuration.menu.appSlots(for: safari).map(\.defaultIndex), [nil, 2, 0])
        editor.restore(try editor.presentedMenuItem(in: editor.configuration, at: 2, alias: "Updated", icon: nil))
        XCTAssertEqual(editor.configuration.menu.slots(for: safari)[1].item?.alias, "Updated")
        try editor.removeSlot(at: 2)
        let saved = try JSONDecoder().decode(HostConfiguration.self, from: JSONEncoder().encode(editor.configuration))
        XCTAssertEqual(saved, editor.configuration)
        XCTAssertEqual(saved.menu.slots(for: nil), [.empty, .empty])
        XCTAssertEqual(saved.menu.slots(for: finder), [.empty, .empty, .empty])
        XCTAssertEqual(saved.menu.appSlots(for: safari).map(\.defaultIndex), [nil, nil, 0])
        let kept = try XCTUnwrap(saved.menu.slots(for: safari)[1].item)
        XCTAssertEqual(kept.alias, "Updated")
        XCTAssertNotEqual(kept.primaryActionID, ActionID("open"))
        XCTAssertEqual(saved.actions.map(\.id), [kept.primaryActionID])
        try editor.removeApp(safari)
        XCTAssertTrue(editor.configuration.actions.isEmpty)
    }

    func testIndependentLayoutRejectsInvalidSlotLinksAndActionOwnership() throws {
        func decode(_ layout: String) throws -> MenuConfiguration {
            let data = Data(#"{"slots":[{"item":null}],"app_layouts":{"com.apple.Safari":\#(layout)}}"#.utf8)
            return try JSONDecoder().decode(MenuConfiguration.self, from: data)
        }
        let link = #"{"default_slot_index":0}"#
        let local = #"{"replacement":{"item":null}}"#
        XCTAssertEqual(try decode("[\(link),\(local)]").slots(for: safari), [.empty, .empty])
        XCTAssertThrowsError(try decode("[]"))
        XCTAssertThrowsError(try decode("[{}]"))
        XCTAssertThrowsError(try decode("[\(link),\(link)]"))
        XCTAssertThrowsError(try decode(#"[{"default_slot_index":1}]"#))
        XCTAssertThrowsError(try decode("[" + Array(repeating: local, count: 13).joined(separator: ",") + "]"))
        XCTAssertThrowsError(try MenuConfiguration(slots: [.init(item: nil, appOverrides: [safari: .empty])],
                                                   appLayouts: [safari: [.added(nil)]]))
        XCTAssertThrowsError(try MenuConfiguration(slots: [.occupied(item("open"))],
                                                   appLayouts: [safari: [.added(item("open"))]]))
        let unknown = try MenuConfiguration(slots: [.empty], appLayouts: [safari: [.added(item("missing"))]])
        XCTAssertThrowsError(try HostConfiguration(actions: [], menu: unknown))
    }

    func testInvalidSlotEditsDoNotChangeTheConfiguration() throws {
        let editor = try makeEditor()
        let before = editor.configuration
        XCTAssertThrowsError(try editor.reorderSlots(order: [1, 1], for: safari))
        XCTAssertThrowsError(try editor.reorderSlots(order: [1], for: safari))
        XCTAssertThrowsError(try editor.duplicateSlot(at: -1))
        XCTAssertThrowsError(try editor.duplicateSlot(at: 1))
        XCTAssertThrowsError(try editor.duplicateSlot(at: 1, for: safari))
        XCTAssertThrowsError(try editor.insertSlot(.empty, at: 3, for: safari))
        XCTAssertThrowsError(try editor.removeSlot(at: 2, for: safari))
        XCTAssertEqual(editor.configuration, before)
        for _ in before.menu.slots.count..<MenuConfiguration.maximumSlotCount { try editor.insertSlot(.empty, at: 1) }
        let atLimit = editor.configuration
        XCTAssertThrowsError(try editor.duplicateSlot(at: 0))
        XCTAssertThrowsError(try editor.duplicateSlot(at: 0, for: safari))
        XCTAssertThrowsError(try editor.insertSlot(.empty, at: 0, for: safari))
        XCTAssertEqual(editor.configuration, atLimit)
        try editor.removeSlot(at: 1, for: safari)
        XCTAssertEqual(try editor.duplicateSlot(at: 0, for: safari), 1)
        XCTAssertEqual(editor.configuration.menu.slots.count, MenuConfiguration.maximumSlotCount)
        XCTAssertEqual(editor.configuration.menu.slots(for: safari).count, MenuConfiguration.maximumSlotCount)
    }

    func testDeletingADuplicateAlsoRemovesItsActionsAndAppOverrides() throws {
        let editor = try makeEditor()
        try editor.placePreset(pluginID: other, inSlotAt: 1, for: finder)
        let before = editor.configuration
        let copy = try editor.duplicateSlot(at: 0)
        try editor.placePreset(pluginID: other, inSlotAt: copy, replacing: true, for: safari)
        try editor.removeSlot(at: copy)
        XCTAssertEqual(editor.configuration, before)
    }

    func testReorderingTheDefaultMenuMovesEachAppsOverridesWithTheirSlot() throws {
        let editor = try makeEditor()
        try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count)
        try editor.placePreset(pluginID: other, inSlotAt: 1, for: safari)
        try editor.emptySlot(at: 0, for: finder)
        let safariItem = try XCTUnwrap(editor.configuration.menu.slots(for: safari)[1].item?.primaryActionID.rawValue)

        try editor.reorderSlots(order: [2, 0, 1])

        XCTAssertEqual(presented(editor.configuration, for: nil), [nil, "open", nil])
        XCTAssertEqual(presented(editor.configuration, for: safari), [nil, "open", safariItem])
        XCTAssertEqual(presented(editor.configuration, for: finder), [nil, nil, nil])
        XCTAssertTrue(editor.isOverridden(slotAt: 1, for: finder))
        XCTAssertTrue(editor.isOverridden(slotAt: 2, for: safari))
        XCTAssertFalse(editor.isOverridden(slotAt: 1, for: safari))
    }

    func testAddingADefaultSlotAddsAnInheritedSlotForEveryApp() throws {
        let editor = try makeEditor()
        try editor.placePreset(pluginID: other, inSlotAt: 1, for: safari)
        try editor.emptySlot(at: 0, for: finder)
        let safariItem = try XCTUnwrap(editor.configuration.menu.slots(for: safari)[1].item?.primaryActionID.rawValue)

        try editor.insertSlot(.empty, at: 1)
        try editor.placePreset(pluginID: fixture, inSlotAt: 1)
        try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count)
        let added = try XCTUnwrap(editor.configuration.menu.slots[1].item?.primaryActionID.rawValue)

        XCTAssertEqual(presented(editor.configuration, for: nil), ["open", added, nil, nil])
        XCTAssertEqual(presented(editor.configuration, for: safari), ["open", added, safariItem, nil])
        XCTAssertEqual(presented(editor.configuration, for: finder), [nil, added, nil, nil])
        for app in [safari, finder] {
            XCTAssertFalse(editor.isOverridden(slotAt: 1, for: app))
            XCTAssertFalse(editor.isOverridden(slotAt: 3, for: app))
        }
    }

    func testRemovingADefaultSlotRemovesItsOverridesAndKeepsTheOthers() throws {
        let editor = try makeEditor()
        try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count)
        try editor.emptySlot(at: 0, for: safari)
        try editor.emptySlot(at: 0, for: finder)
        try editor.placePreset(pluginID: other, inSlotAt: 2, for: safari)
        let safariItem = try XCTUnwrap(editor.configuration.menu.slots(for: safari)[2].item?.primaryActionID.rawValue)

        try editor.removeSlot(at: 0)

        XCTAssertEqual(presented(editor.configuration, for: nil), [nil, nil])
        XCTAssertEqual(presented(editor.configuration, for: safari), [nil, safariItem])
        XCTAssertEqual(presented(editor.configuration, for: finder), [nil, nil])
        XCTAssertEqual(editor.configuration.menu.overriddenApps, [safari])
        XCTAssertFalse(editor.isOverridden(slotAt: 0, for: safari))
    }

    func testDefaultMenuEditsKeepAppOverrides() throws {
        let editor = try makeEditor()
        try editor.emptySlot(at: 1, for: safari)

        try editor.placePreset(pluginID: other, inSlotAt: 1)
        editor.restore(try editor.presentedMenuItem(in: editor.configuration, at: 0, alias: "Everywhere", icon: nil))

        XCTAssertEqual(presented(editor.configuration, for: safari)[1], nil)
        XCTAssertEqual(editor.configuration.menu.slots(for: safari)[0].item?.alias, "Everywhere")
        XCTAssertNotNil(editor.configuration.menu.slots(for: finder)[1].item)
    }

    func testSavingAnInheritedMenuItemUnchangedCreatesNoOverride() throws {
        let editor = try makeEditor()
        let before = editor.configuration

        let candidate = try editor.configuredMenuItem(
            at: 0, pluginID: fixture, primaryCommandID: CommandID("fixture.copy"),
            inputs: [CommandID("fixture.copy"): .string("https://example.com")],
            preserveUnselectedAlternates: true, for: safari
        )
        let saved = try editor.presentedMenuItem(in: candidate, at: 0, alias: nil, icon: nil, for: safari)

        XCTAssertEqual(saved, before)
        editor.restore(try editor.presentedMenuItem(in: editor.configuration, at: 0, alias: nil, icon: nil, for: safari))
        XCTAssertEqual(editor.configuration, before)
        XCTAssertFalse(editor.isOverridden(slotAt: 0, for: safari))
    }

    func testASavedAppOverrideMustSayWhichMenuItemItHolds() throws {
        func decode(_ override: String) throws -> AppSlotOverride {
            try JSONDecoder().decode(AppSlotOverride.self, from: Data(override.utf8))
        }
        XCTAssertEqual(try decode(#"{"item": null}"#), .empty)
        XCTAssertEqual(try decode(#"{"item": {"primary_action_id": "open", "alternate_action_ids": []}}"#),
                       .item(item("open")))
        XCTAssertThrowsError(try decode("{}"))
        XCTAssertThrowsError(try decode(#"{"empty": true}"#))
        XCTAssertThrowsError(try decode(#"{"item": null, "extra": 1}"#))
        XCTAssertThrowsError(try decode(#"{"item": 3}"#))
    }

    private let fixture = PluginID("com.spinnet.fixture")
    private let other = PluginID("com.spinnet.other")

    private func makeEditor() throws -> HostConfigurationEditor {
        let registry = PluginRegistry()
        for (id, name) in [(fixture, "Fixture"), (other, "Other")] {
            let command = id == fixture ? "fixture.copy" : "other.copy"
            try registry.register(PluginPackage(
                rootURL: URL(fileURLWithPath: "/tmp/\(name).spinnetplugin"),
                manifest: PluginManifest(
                    id: id, name: name, version: "1.0.0", capabilities: [.openURL],
                    commands: [CommandDeclaration(id: CommandID(command), title: "Copy", hostServiceID: "open.url")],
                    preset: MenuItemPresetDeclaration(
                        readiness: .readyToUse,
                        defaultInputs: [CommandID(command): .string("https://example.com")]
                    )
                )
            ))
        }
        let configuration = try HostConfiguration(
            actions: [action("open")],
            menu: MenuConfiguration(slots: [.occupied(item("open")), .empty])
        )
        return HostConfigurationEditor(registry: registry, configuration: configuration)
    }

    private func pluginIDs(of slots: [MenuSlotConfiguration], in configuration: HostConfiguration) -> [PluginID] {
        slots.compactMap(\.item).compactMap { item in
            configuration.actions.first { $0.id == item.primaryActionID }?.pluginID
        }
    }

    private func input(of actionID: ActionID, in configuration: HostConfiguration) -> JSONValue? {
        configuration.actions.first { $0.id == actionID }?.input
    }

    private func presented(_ configuration: HostConfiguration, for app: AppBundleIdentifier?) -> [String?] {
        configuration.menu.slots(for: app).map { $0.item?.primaryActionID.rawValue }
    }

    private func item(_ id: String) -> MenuItemConfiguration {
        try! MenuItemConfiguration(primaryActionID: ActionID(id))
    }

    private func action(_ id: String, command: String = "fixture.copy") -> ActionConfiguration {
        try! ActionConfiguration(
            id: ActionID(id),
            pluginID: PluginID("com.spinnet.fixture"),
            command: CommandDeclaration(id: CommandID(command), title: "Copy", hostServiceID: "open.url"),
            input: .string("https://example.com")
        )
    }
}
