import Foundation
import XCTest
@testable import SpinnetCore

final class ConfigurationEditorTests: XCTestCase {
    func testConfigurationSurvivesAStoreRecreation() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetTests-\(UUID().uuidString)")
        let url = directory.appendingPathComponent("configuration.json")
        defer { try? FileManager.default.removeItem(at: directory) }

        let action = try ActionConfiguration(
            id: ActionID("persisted"),
            pluginID: PluginID("com.spinnet.fixture"),
            command: CommandDeclaration(
                id: CommandID("fixture.open"),
                title: "Open",
                hostServiceID: "open.url"
            ),
            input: .string("https://example.com")
        )
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [
                try MenuItemConfiguration(primaryActionID: action.id)
            ])
        )

        try HostConfigurationStore(fileURL: url).save(configuration)
        let restored = try HostConfigurationStore(fileURL: url).load()

        XCTAssertEqual(restored, configuration)
    }

    func testEditorReportsUnavailableActionWithoutRemovingItFromConfiguration() throws {
        let registry = try makeRegistry()
        let command = try XCTUnwrap(registry.command(
            for: PluginID("com.spinnet.fixture"),
            commandID: CommandID("fixture.open")
        ))
        let action = try ActionConfiguration(
            id: ActionID("stale"),
            pluginID: PluginID("com.spinnet.fixture"),
            command: command,
            input: .string("https://example.com")
        )
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [
                try MenuItemConfiguration(primaryActionID: action.id)
            ])
        )
        let editor = HostConfigurationEditor(registry: registry, configuration: configuration)

        try registry.setEnabled(false, for: action.pluginID)

        XCTAssertEqual(editor.availability(for: action.id), .unavailable(.pluginDisabled))
        XCTAssertEqual(editor.configuration.actions, [action])
    }

    func testEditorDisablesOnlyTheActionWhoseResourceIsMissing() throws {
        let registry = try makeResourceRegistry()
        let fileCommand = try XCTUnwrap(registry.command(
            for: PluginID("com.spinnet.resource-test"),
            commandID: CommandID("resource.file")
        ))
        let folderCommand = try XCTUnwrap(registry.command(
            for: PluginID("com.spinnet.resource-test"),
            commandID: CommandID("resource.folder")
        ))
        let missingFile = try ActionConfiguration(
            id: ActionID("missing-file"),
            pluginID: PluginID("com.spinnet.resource-test"),
            command: fileCommand,
            input: .object(["path": .string("/tmp/spinnet-resource-missing")])
        )
        let existingFolder = try ActionConfiguration(
            id: ActionID("existing-folder"),
            pluginID: PluginID("com.spinnet.resource-test"),
            command: folderCommand,
            input: .object(["path": .string("/tmp")])
        )
        let editor = HostConfigurationEditor(
            registry: registry,
            configuration: try HostConfiguration(
                actions: [missingFile, existingFolder],
                menu: MenuConfiguration(items: [try MenuItemConfiguration(
                    primaryActionID: missingFile.id,
                    alternateActionIDs: [existingFolder.id]
                )])
            )
        )

        XCTAssertEqual(
            editor.availability(for: missingFile.id),
            .unavailable(.resourceMissing)
        )
        XCTAssertEqual(editor.availability(for: existingFolder.id), .available)
        XCTAssertEqual(editor.configuration.actions.count, 2)
    }

    func testEmptySlotsRoundTripAndPresetPlacementTargetsTheExactSlot() throws {
        let registry = try makeRegistry()
        let command = try XCTUnwrap(registry.command(
            for: PluginID("com.spinnet.fixture"),
            commandID: CommandID("fixture.open")
        ))
        let action = try ActionConfiguration(
            id: ActionID("existing"),
            pluginID: PluginID("com.spinnet.fixture"),
            command: command,
            input: .string("https://example.com")
        )
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(slots: [
                .occupied(try MenuItemConfiguration(primaryActionID: action.id)),
                .empty,
                .empty
            ])
        )
        let editor = HostConfigurationEditor(registry: registry, configuration: configuration)

        editor.restore(try editor.configuredMenuItem(
            at: 2,
            pluginID: PluginID("com.spinnet.fixture"),
            primaryCommandID: CommandID("fixture.copy"),
            inputs: [CommandID("fixture.copy"): .string("https://spinnet.dev")],
            replacingEmptySlot: true
        ))

        XCTAssertNil(editor.configuration.menu.slots[1].item)
        let placed = try XCTUnwrap(editor.configuration.menu.slots[2].item?.primaryActionID)
        XCTAssertEqual(editor.configuration.actions.first { $0.id == placed }?.commandID, CommandID("fixture.copy"))

        let data = try JSONEncoder().encode(editor.configuration)
        let restored = try JSONDecoder().decode(HostConfiguration.self, from: data)
        XCTAssertEqual(restored, editor.configuration)
        XCTAssertEqual(restored.menu.slots.count, 3)
        XCTAssertNil(restored.menu.slots[1].item)
    }

    func testEditorAddsAndRemovesTheExactEmptySlot() throws {
        let registry = try makeRegistry()
        let command = try XCTUnwrap(registry.command(
            for: PluginID("com.spinnet.fixture"),
            commandID: CommandID("fixture.open")
        ))
        let action = try ActionConfiguration(
            id: ActionID("existing"),
            pluginID: PluginID("com.spinnet.fixture"),
            command: command,
            input: .string("https://example.com")
        )
        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [
                try MenuItemConfiguration(primaryActionID: action.id)
            ])
        )
        let editor = HostConfigurationEditor(registry: registry, configuration: configuration)

        try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count)
        try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count)
        XCTAssertEqual(editor.configuration.menu.slots.count, 3)
        XCTAssertNil(editor.configuration.menu.slots[1].item)

        try editor.removeSlot(at: 1)
        XCTAssertEqual(editor.configuration.menu.slots.count, 2)
        XCTAssertNotNil(editor.configuration.menu.slots[0].item)
        XCTAssertNil(editor.configuration.menu.slots[1].item)
    }

    func testEditorReconfiguresASlotFromPluginCommandsAndClearsNoParameterInput() throws {
        let registry = try makeRegistry()
        let openCommand = try XCTUnwrap(registry.command(
            for: PluginID("com.spinnet.fixture"),
            commandID: CommandID("fixture.open")
        ))
        let openAction = try ActionConfiguration(
            id: ActionID("open"),
            pluginID: PluginID("com.spinnet.fixture"),
            command: openCommand,
            input: .string("https://example.com")
        )
        let editor = HostConfigurationEditor(
            registry: registry,
            configuration: try HostConfiguration(
                actions: [openAction],
                menu: MenuConfiguration(items: [
                    try MenuItemConfiguration(primaryActionID: openAction.id)
                ])
            )
        )

        editor.restore(try editor.configuredMenuItem(
            at: 0,
            pluginID: PluginID("com.spinnet.fixture"),
            primaryCommandID: CommandID("fixture.open"),
            alternateCommandIDs: [CommandID("fixture.transform_text")],
            inputs: [CommandID("fixture.open"): .string("https://spinnet.dev")]
        ))

        let item = try XCTUnwrap(editor.configuration.menu.items.first)
        let alternateAction = try XCTUnwrap(editor.configuration.actions.first {
            $0.id == item.alternateActionIDs.first
        })
        XCTAssertEqual(alternateAction.commandID, CommandID("fixture.transform_text"))
        XCTAssertFalse(alternateAction.isConfigurable)
        XCTAssertEqual(alternateAction.input, .null)
        XCTAssertEqual(
            editor.configuration.actions.first(where: { $0.id == item.primaryActionID })?.input,
            .string("https://spinnet.dev")
        )
    }

    func testConfigurationSheetCanHideAnAlternateWithoutLosingItsInputOrOrder() throws {
        let registry = try makeRegistry()
        let commands = try [
            XCTUnwrap(registry.command(
                for: PluginID("com.spinnet.fixture"),
                commandID: CommandID("fixture.open")
            )),
            XCTUnwrap(registry.command(
                for: PluginID("com.spinnet.fixture"),
                commandID: CommandID("fixture.copy")
            )),
            XCTUnwrap(registry.command(
                for: PluginID("com.spinnet.fixture"),
                commandID: CommandID("fixture.transform_text")
            ))
        ]
        let actions = try [
            ActionConfiguration(
                id: ActionID("primary"),
                pluginID: PluginID("com.spinnet.fixture"),
                command: commands[2],
                input: .null
            ),
            ActionConfiguration(
                id: ActionID("enabled"),
                pluginID: PluginID("com.spinnet.fixture"),
                command: commands[0],
                input: .string("https://enabled.example")
            ),
            ActionConfiguration(
                id: ActionID("hidden"),
                pluginID: PluginID("com.spinnet.fixture"),
                command: commands[1],
                input: .string("https://hidden.example")
            )
        ]
        let initial = try HostConfiguration(
            actions: actions,
            menu: MenuConfiguration(items: [try MenuItemConfiguration(
                primaryActionID: actions[0].id,
                alternateActionIDs: [actions[1].id],
                disabledAlternateActionIDs: [actions[2].id],
                alternateActionOrder: [actions[2].id, actions[1].id]
            )])
        )
        let editor = HostConfigurationEditor(registry: registry, configuration: initial)

        let candidate = try editor.configuredMenuItem(
            at: 0,
            pluginID: PluginID("com.spinnet.fixture"),
            primaryCommandID: commands[2].id,
            alternateCommandIDs: [commands[0].id],
            inputs: [commands[0].id: .string("https://updated.example")],
            alternateCommandOrder: [commands[1].id, commands[0].id],
            preserveUnselectedAlternates: true
        )

        let item = try XCTUnwrap(candidate.menu.items.first)
        XCTAssertEqual(item.alternateActionIDs, [actions[1].id])
        XCTAssertEqual(item.disabledAlternateActionIDs, [actions[2].id])
        XCTAssertEqual(item.alternateActionOrder, [actions[2].id, actions[1].id])
        XCTAssertEqual(
            candidate.actions.first(where: { $0.id == actions[2].id })?.input,
            .string("https://hidden.example")
        )
        XCTAssertEqual(
            candidate.actions.first(where: { $0.id == actions[1].id })?.input,
            .string("https://updated.example")
        )
    }

    func testMenuItemAliasIsPreservedByActionEditsAndBlankRestoresAutomaticNaming() throws {
        let registry = try makeRegistry()
        let openCommand = try XCTUnwrap(registry.command(
            for: PluginID("com.spinnet.fixture"),
            commandID: CommandID("fixture.open")
        ))
        let openAction = try ActionConfiguration(
            id: ActionID("open"),
            pluginID: PluginID("com.spinnet.fixture"),
            command: openCommand,
            input: .string("https://example.com")
        )
        let editor = HostConfigurationEditor(
            registry: registry,
            configuration: try HostConfiguration(
                actions: [openAction],
                menu: MenuConfiguration(slots: [
                    .occupied(
                        try MenuItemConfiguration(
                            primaryActionID: openAction.id,
                            alias: "Research"
                        )
                    )
                ])
            )
        )

        XCTAssertEqual(editor.configuration.menu.slots[0].item?.alias, "Research")

        editor.restore(try editor.configuredMenuItem(
            at: 0,
            pluginID: PluginID("com.spinnet.fixture"),
            primaryCommandID: CommandID("fixture.open"),
            inputs: [CommandID("fixture.open"): .string("https://spinnet.dev")]
        ))
        XCTAssertEqual(editor.configuration.menu.slots[0].item?.alias, "Research")

        editor.restore(try editor.presentedMenuItem(in: editor.configuration, at: 0, alias: "  ", icon: nil))
        XCTAssertNil(editor.configuration.menu.slots[0].item?.alias)
    }

    /// An Action an earlier Spinnet stored under its own name for an
    /// operation stops working alone: the rest of the configuration loads,
    /// its Menu Item keeps its place, and it is never sent elsewhere.
    func testAStoredActionWithAnOldNameKeepsItsPlaceAndAsksForRepair() throws {
        let registry = try makeRegistry()
        let stored = Data(#"""
        {
          "actions": [
            {"id": "old", "pluginID": "com.spinnet.fixture", "commandID": "fixture.open", "title": "Open",
             "execution": "host", "isConfigurable": true, "hostCommand": "url.open", "input": "https://old.example"},
            {"id": "current", "pluginID": "com.spinnet.fixture", "commandID": "fixture.open", "title": "Open",
             "execution": "host", "isConfigurable": true, "hostServiceID": "open.url", "input": "https://spinnet.dev"}
          ],
          "menu": {"slots": [
            {"item": {"primary_action_id": "old", "alias": "Mine"}}, {"item": {"primary_action_id": "current"}}
          ]}
        }
        """#.utf8)

        let configuration = try JSONDecoder().decode(HostConfiguration.self, from: stored)
        let manifest = try XCTUnwrap(registry.package(for: PluginID("com.spinnet.fixture"))?.manifest)

        XCTAssertNil(try manifest.migrate(configuration), "An old name is not matched to a current operation")
        XCTAssertEqual(configuration.menu.slots[0].item?.alias, "Mine")
        XCTAssertEqual(configuration.actions[0].input, .string("https://old.example"))
        let editor = HostConfigurationEditor(registry: registry, configuration: configuration)
        XCTAssertEqual(editor.availability(for: ActionID("old")), .unavailable(.commandChanged))
        XCTAssertEqual(editor.availability(for: ActionID("current")), .available)
        XCTAssertEqual(try JSONDecoder().decode(HostConfiguration.self, from: JSONEncoder().encode(configuration)), configuration)

        let executor = RecordingCatalogueExecutor()
        guard case .failed(let failure) = HostActionRunner(executor: executor)
            .invoke(configuration.actions[0], using: registry).terminal else { return XCTFail("An old Action must not run") }
        XCTAssertEqual(failure.category, .commandUnavailable)
        XCTAssertTrue(executor.performed.isEmpty)

        // Giving an App its own copy, and configuring the Menu Item again,
        // both still work.
        let safari = try XCTUnwrap(AppBundleIdentifier(validating: "com.apple.Safari"))
        XCTAssertNoThrow(try editor.presentedMenuItem(in: configuration, at: 0, alias: "Safari", icon: nil, for: safari))
        editor.restore(try editor.configuredMenuItem(at: 0, pluginID: PluginID("com.spinnet.fixture"),
                                                     primaryCommandID: CommandID("fixture.open")))
        XCTAssertEqual(editor.availability(for: ActionID("old")), .available)
        XCTAssertEqual(editor.configuration.menu.slots[0].item?.alias, "Mine")
    }

    private func makeRegistry() throws -> PluginRegistry {
        let registry = PluginRegistry()
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [
                CommandDeclaration(
                    id: CommandID("fixture.open"),
                    title: "Open",
                    hostServiceID: "open.url"
                ),
                CommandDeclaration(
                    id: CommandID("fixture.copy"),
                    title: "Copy",
                    hostServiceID: "open.url"
                ),
                CommandDeclaration(
                    id: CommandID("fixture.transform_text"),
                    title: "Transform Text",
                    execution: .javascript,
                    isConfigurable: false,
                    script: "transform-text.js"
                )
            ]
        )
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        ))
        return registry
    }

    private func makeResourceRegistry() throws -> PluginRegistry {
        let registry = PluginRegistry()
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.resource-test"),
            name: "Resource Test",
            version: "1.0.0",
            commands: [
                CommandDeclaration(
                    id: CommandID("resource.file"),
                    title: "Open File",
                    hostServiceID: "open.path"
                ),
                CommandDeclaration(
                    id: CommandID("resource.folder"),
                    title: "Open Folder",
                    hostServiceID: "open.path"
                )
            ]
        )
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/resource-test.spinnetplugin"),
            manifest: manifest
        ))
        return registry
    }
}
