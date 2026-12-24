import XCTest
@testable import SpinnetCore

final class ManifestAndConfigurationTests: XCTestCase {
    func testManifestLoadsHostURLCommandAndCreatesMenuBinding() throws {
        let data = Data(#"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.fixture",
          "name": "Fixture",
          "version": "1.0.0",
          "commands": [
            {"id": "fixture.open", "title": "Open", "execution": "host", "host_command": "open.url"}
          ]
        }
        """#.utf8)

        let manifest = try PluginManifestLoader.decode(data)
        XCTAssertEqual(manifest.id, PluginID("com.example.fixture"))
        XCTAssertEqual(manifest.commands.count, 1)
        XCTAssertEqual(manifest.commands[0].execution, .host)
        XCTAssertEqual(manifest.commands[0].hostServiceID, "open.url")

        let action = try ActionConfiguration(
            id: ActionID("action-1"),
            pluginID: manifest.id,
            command: manifest.commands[0],
            input: .string("https://example.com")
        )
        let menu = try MenuConfiguration(
            items: [try MenuItemConfiguration(primaryActionID: action.id)]
        )
        let configuration = try HostConfiguration(actions: [action], menu: menu)

        XCTAssertEqual(configuration.actions[0].title, "Open")
        XCTAssertEqual(configuration.menu.items[0].primaryActionID, action.id)
    }

    func testManifestRejectsUnsupportedProtocolAndDuplicateCommandIDs() {
        let unsupported = Data(#"""
        {
          "protocol_version": "9.0", "id": "fixture", "name": "Fixture", "version": "1",
          "commands": [{"id": "open", "title": "Open", "execution": "host", "host_command": "open.url"}]
        }
        """#.utf8)
        XCTAssertThrowsError(try PluginManifestLoader.decode(unsupported))

        let duplicate = Data(#"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"}, "id": "fixture", "name": "Fixture", "version": "1",
          "commands": [
            {"id": "same", "title": "One", "execution": "host", "host_command": "open.url"},
            {"id": "same", "title": "Two", "execution": "host", "host_command": "open.url"}
          ]
        }
        """#.utf8)
        XCTAssertThrowsError(try PluginManifestLoader.decode(duplicate))
    }

    func testAPluginDescriptionIsOptionalRoundTripsAndFollowsTheNamesRule() throws {
        func manifest(_ explanation: String?) throws -> PluginManifest {
            try PluginManifest(id: PluginID("com.example.described"), name: "Described", explanation: explanation, version: "1.0.0",
                               commands: [.init(id: CommandID("run"), title: "Run", execution: .javascript, script: "run.js")])
        }
        let described = try manifest("Says what it does.")
        let encoded = try JSONEncoder().encode(described)
        XCTAssertEqual(try JSONDecoder().decode(PluginManifest.self, from: encoded), described)
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("\"description\":\"Says what it does.\""))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(manifest(nil)), as: UTF8.self).contains("description"))
        XCTAssertThrowsError(try manifest(" "))
        XCTAssertThrowsError(try manifest(String(repeating: "d", count: 257)))
        XCTAssertNoThrow(try manifest(String(repeating: "d", count: 256)))
    }

    func testHostCommandCatalogueExposesInputContractsAndAuthority() throws {
        let manifest = try PluginManifestLoader.decode(Data(#"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.fixture",
          "name": "Fixture",
          "version": "1.0.0",
          "capabilities": ["write_clipboard"],
          "commands": [
            {"id": "fixture.open_app", "title": "Open Application", "execution": "host", "host_command": "open.application"},
            {"id": "fixture.open_file", "title": "Open File", "execution": "host", "host_command": "open.path"},
            {"id": "fixture.open_folder", "title": "Open Folder", "execution": "host", "host_command": "open.path"},
            {"id": "fixture.keyboard", "title": "Keyboard Shortcut", "execution": "host", "host_command": "keyboard.press"},
            {"id": "fixture.service", "title": "Service", "execution": "host", "host_command": "system.runService"},
            {"id": "fixture.shortcut", "title": "Shortcut", "execution": "host", "host_command": "system.runShortcut"},
            {"id": "fixture.copy", "title": "Copy", "execution": "host", "host_command": "clipboard.write"},
            {"id": "fixture.paste", "title": "Paste", "execution": "host", "host_command": "selection.paste"},
            {"id": "fixture.cut", "title": "Cut", "execution": "host", "host_command": "selection.cut"},
            {"id": "fixture.feedback", "title": "Feedback", "execution": "host", "host_command": "host.toast"}
          ]
        }
        """#.utf8))

        XCTAssertEqual(manifest.commands.map(\.hostServiceID), [
            "open.application", "open.path", "open.path", "keyboard.press", "system.runService",
            "system.runShortcut", "clipboard.write", "selection.paste", "selection.cut", "host.toast"
        ])
        XCTAssertEqual(HostCommand.copyText.requiredCapability, .writeClipboard)
        XCTAssertEqual(HostCommand.invokeKeyboardShortcut.requiredSystemPermission, .accessibility)
        XCTAssertEqual(HostCommand.pasteText.requiredSystemPermission, .accessibility)
        XCTAssertEqual(HostCommand.cutText.requiredSystemPermission, .accessibility)
        XCTAssertTrue(HostCommand.openApplication.isValidInput(.string("com.apple.TextEdit")))
        XCTAssertTrue(HostCommand.openFile.isValidInput(.object(["path": .string("/tmp/file")])))
        XCTAssertTrue(HostCommand.invokeKeyboardShortcut.isValidInput(.object([
            "key_code": .number(35),
            "modifiers": .array([.string("command")])
        ])))
        XCTAssertFalse(HostCommand.openURL.isValidInput(.string("not a URL")))
        XCTAssertEqual(
            HostCommand.openApplication.configurationField?.kind,
            .application
        )
        XCTAssertEqual(
            HostCommand.openFolder.configurationField?.kind,
            .folder
        )
        XCTAssertEqual(
            HostCommand.invokeShortcut.configurationField?.kind,
            .shortcut
        )
        XCTAssertNil(HostCommand.copyText.configurationField)
        XCTAssertTrue(HostCommand.copyText.isValidInput(.null))
        XCTAssertTrue(HostCommand.pasteText.isValidInput(.null))
        XCTAssertTrue(HostCommand.cutText.isValidInput(.null))
    }

    func testCommandConfigurationFieldRoundTripsAndSupportsMultilineText() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.feedback"),
            title: "Feedback",
            hostCommand: .presentFeedback,
            configurationField: CommandConfigurationField(
                kind: .multilineText,
                title: "Message",
                placeholder: "Tell us what happened"
            )
        )
        let restored = try JSONDecoder().decode(
            CommandDeclaration.self,
            from: JSONEncoder().encode(command)
        )

        XCTAssertEqual(restored.configurationField?.kind, .multilineText)
        XCTAssertEqual(restored.configurationField?.displayTitle, "Message")
        XCTAssertEqual(restored.configurationField?.placeholder, "Tell us what happened")
    }

    func testManifestRejectsAProtectedHostCommandWithoutItsCapabilityDeclaration() {
        let data = Data(#"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.fixture",
          "name": "Fixture",
          "version": "1.0.0",
          "commands": [
            {"id": "fixture.copy", "title": "Copy", "execution": "host", "host_command": "clipboard.write"}
          ]
        }
        """#.utf8)

        XCTAssertThrowsError(try PluginInterfaceContracts.host.check(PluginManifestLoader.decode(data)))
    }

    func testReadyPresetRejectsUnknownKeyboardKeyAndModifier() {
        let command = CommandDeclaration(
            id: CommandID("fixture.keyboard"),
            title: "Keyboard Shortcut",
            hostCommand: .invokeKeyboardShortcut
        )
        let inputs: [JSONValue] = [
            .string("not-a-key"),
            .object([
                "key": .string("P"),
                "modifiers": .array([.string("unknown")])
            ]),
            .object(["key": .string("F01")])
        ]

        for input in inputs {
            let preset = MenuItemPresetDeclaration(
                readiness: .readyToUse,
                defaultPrimaryCommandID: command.id,
                defaultInputs: [command.id: input]
            )
            XCTAssertThrowsError(try PluginManifest(
                id: PluginID("com.example.fixture"),
                name: "Fixture",
                version: "1.0.0",
                commands: [command],
                preset: preset
            ))
        }
    }

    func testManifestLoadsCommonJavaScriptCommandsWithScriptReferences() throws {
        let data = Data(#"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.fixture",
          "name": "Fixture",
          "version": "1.0.0",
          "commands": [
            {"id": "fixture.transform_text", "title": "Transform Text", "execution": "javascript", "is_configurable": false, "script": "transform-text.js"},
            {"id": "fixture.transform_data", "title": "Transform Structured Data", "execution": "javascript", "is_configurable": true, "script": "structured-data.js"}
          ]
        }
        """#.utf8)

        let manifest = try PluginManifestLoader.decode(data)

        XCTAssertEqual(manifest.commands.map(\.execution), [.javascript, .javascript])
        XCTAssertEqual(manifest.commands.map(\.scriptPath), ["transform-text.js", "structured-data.js"])
        XCTAssertEqual(manifest.commands.map(\.isConfigurable), [false, true])
        XCTAssertNil(manifest.commands[0].hostCommand)
    }

    func testOptionalCapabilitiesRoundTripAndRejectInvalidDeclarations() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.read"),
            title: "Read",
            execution: .javascript,
            script: "read.js"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.optional"),
            name: "Optional Reader",
            version: "1.0.0",
            capabilities: [.readSelectedText],
            optionalCapabilities: [.readSelectedText],
            commands: [command]
        )
        let restored = try JSONDecoder().decode(PluginManifest.self, from: JSONEncoder().encode(manifest))
        XCTAssertEqual(restored.optionalCapabilities, [.readSelectedText])
        XCTAssertEqual(restored.requiredCapabilities(for: command), [])

        XCTAssertThrowsError(try PluginManifest(
            id: PluginID("com.example.optional"),
            name: "Optional Reader",
            version: "1.0.0",
            capabilities: [.readSelectedText],
            optionalCapabilities: [.writeClipboard],
            commands: [command]
        ), "An optional Capability must also be declared")
        XCTAssertThrowsError(try PluginManifest(
            id: PluginID("com.example.optional"),
            name: "Optional Reader",
            version: "1.0.0",
            capabilities: [.readSelectedText],
            optionalCapabilities: [.readSelectedText, .readSelectedText],
            commands: [command]
        ), "Optional Capability declarations must be unique")

        let hostCommand = CommandDeclaration(id: CommandID("fixture.copy"), title: "Copy", hostCommand: .copyText)
        XCTAssertThrowsError(try PluginManifest(
            id: PluginID("com.example.optional"),
            name: "Optional Reader",
            version: "1.0.0",
            capabilities: [.writeClipboard],
            optionalCapabilities: [.writeClipboard],
            commands: [hostCommand]
        ), "Optional access is defined for JavaScript Commands only")
    }

    func testManifestRejectsJavaScriptCommandWithoutAScriptReference() {
        let data = Data(#"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.fixture",
          "name": "Fixture",
          "version": "1.0.0",
          "commands": [
            {"id": "fixture.transform", "title": "Transform", "execution": "javascript"}
          ]
        }
        """#.utf8)

        XCTAssertThrowsError(try PluginManifestLoader.decode(data))
    }

    func testJavaScriptActionPersistsItsScriptReferenceAndInput() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.transform"),
            title: "Transform",
            execution: .javascript,
            script: "transform.js"
        )
        let action = try ActionConfiguration(
            id: ActionID("script-action"),
            pluginID: PluginID("com.example.fixture"),
            command: command,
            input: .object(["value": .string("input")])
        )

        let restored = try JSONDecoder().decode(
            ActionConfiguration.self,
            from: JSONEncoder().encode(action)
        )

        XCTAssertEqual(restored, action)
        XCTAssertEqual(restored.declaredCommand, command)
    }

    func testManifestRejectsScriptReferencesThatEscapeThePluginPackage() {
        let data = Data(#"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.fixture",
          "name": "Fixture",
          "version": "1.0.0",
          "commands": [
            {"id": "fixture.transform", "title": "Transform", "execution": "javascript", "script": "../outside.js"}
          ]
        }
        """#.utf8)

        XCTAssertThrowsError(try PluginManifestLoader.decode(data))
    }

    func testMenuItemBindsPrimaryAndAlternateActionsAndRoundTrips() throws {
        let menuItem = try MenuItemConfiguration(
            primaryActionID: ActionID("primary"),
            alternateActionIDs: [ActionID("alternate-1"), ActionID("alternate-2")]
        )
        let menu = try MenuConfiguration(items: [menuItem])
        let command = CommandDeclaration(
            id: CommandID("fixture.open"),
            title: "Open",
            hostCommand: .openURL
        )
        let actions = try [
            ActionConfiguration(
                id: ActionID("primary"),
                pluginID: PluginID("fixture"),
                command: command,
                input: .string("https://example.com")
            ),
            ActionConfiguration(
                id: ActionID("alternate-1"),
                pluginID: PluginID("fixture"),
                command: command,
                input: .string("https://example.org")
            ),
            ActionConfiguration(
                id: ActionID("alternate-2"),
                pluginID: PluginID("fixture"),
                command: command,
                input: .string("https://example.net")
            )
        ]
        let configuration = try HostConfiguration(actions: actions, menu: menu)

        let data = try JSONEncoder().encode(configuration)
        let decoded = try JSONDecoder().decode(HostConfiguration.self, from: data)

        XCTAssertEqual(
            decoded.menu.items[0].alternateActionIDs,
            [ActionID("alternate-1"), ActionID("alternate-2")]
        )
    }

    func testMenuItemRoundTripsHiddenAlternatesAndTheirEditorOrder() throws {
        let item = try MenuItemConfiguration(
            primaryActionID: ActionID("primary"),
            alternateActionIDs: [ActionID("enabled")],
            disabledAlternateActionIDs: [ActionID("hidden")],
            alternateActionOrder: [ActionID("hidden"), ActionID("enabled")]
        )
        let decoded = try JSONDecoder().decode(
            MenuItemConfiguration.self,
            from: JSONEncoder().encode(item)
        )

        XCTAssertEqual(decoded, item)
        XCTAssertEqual(decoded.allAlternateActionIDs, [ActionID("hidden"), ActionID("enabled")])
    }

    func testMenuItemAliasRoundTripsAndBlankAliasesUseAutomaticMode() throws {
        let menuItem = try MenuItemConfiguration(
            primaryActionID: ActionID("primary"),
            alias: "  Work  "
        )
        let configuration = try MenuConfiguration(slots: [
            .occupied(menuItem),
            .empty
        ])

        XCTAssertEqual(configuration.slots[0].item?.alias, "Work")
        XCTAssertNil(configuration.slots[1].item?.alias)

        let data = try JSONEncoder().encode(configuration)
        let decoded = try JSONDecoder().decode(MenuConfiguration.self, from: data)

        XCTAssertEqual(decoded, configuration)
        XCTAssertEqual(decoded.slots[0].item?.alias, "Work")
        XCTAssertNil(decoded.slots[1].item?.alias)
    }

    func testLegacySlotNameMigratesToTheBoundMenuItem() throws {
        let legacyData = Data(#"""
        {
          "slots": [
            {
              "item": {"primary_action_id": "primary"},
              "name": "  Work  "
            },
            {
              "item": null,
              "name": "Stale Empty Slot Alias"
            }
          ]
        }
        """#.utf8)

        let decoded = try JSONDecoder().decode(MenuConfiguration.self, from: legacyData)

        XCTAssertEqual(decoded.slots[0].item?.alias, "Work")
        XCTAssertNil(decoded.slots[1].item)
        XCTAssertNil(decoded.slots[1].item?.alias)

        let migratedData = try JSONEncoder().encode(decoded)
        let migratedJSON = try XCTUnwrap(
            JSONSerialization.jsonObject(with: migratedData) as? [String: Any]
        )
        let migratedSlots = try XCTUnwrap(migratedJSON["slots"] as? [[String: Any]])
        XCTAssertEqual(migratedSlots[0]["name"] as? String, nil)
        XCTAssertEqual(
            (migratedSlots[0]["item"] as? [String: Any])?["alias"] as? String,
            "Work"
        )
    }

    func testMenuItemRejectsDuplicateOrPrimaryAlternateBindings() {
        XCTAssertThrowsError(try MenuItemConfiguration(
            primaryActionID: ActionID("same"),
            alternateActionIDs: [ActionID("same")]
        ))

        XCTAssertThrowsError(try MenuItemConfiguration(
            primaryActionID: ActionID("primary"),
            alternateActionIDs: [ActionID("alternate"), ActionID("alternate")]
        ))
    }

    func testLegacyItemOnlyMenuMigratesToOccupiedSlots() throws {
        let data = Data(#"""
        {
          "items": [
            {"primary_action_id": "legacy", "alternate_action_ids": []}
          ]
        }
        """#.utf8)

        let menu = try JSONDecoder().decode(MenuConfiguration.self, from: data)

        XCTAssertEqual(menu.slots.count, 1)
        XCTAssertEqual(menu.slots[0].item?.primaryActionID, ActionID("legacy"))
    }

    func testLegacyHostConfigurationMigrationPreservesConfiguredActions() throws {
        let action = try ActionConfiguration(
            id: ActionID("legacy"),
            pluginID: PluginID("fixture"),
            command: CommandDeclaration(
                id: CommandID("fixture.open"),
                title: "Open",
                hostCommand: .openURL
            ),
            input: .string("https://example.com")
        )
        let current = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [
                try MenuItemConfiguration(primaryActionID: action.id)
            ])
        )
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(current))
                as? [String: Any]
        )
        object["menu"] = [
            "items": [[
                "primary_action_id": "legacy",
                "alternate_action_ids": []
            ]]
        ]

        let migrated = try JSONDecoder().decode(
            HostConfiguration.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        XCTAssertEqual(migrated.actions, [action])
        XCTAssertEqual(migrated.menu.slots.count, 1)
        XCTAssertEqual(migrated.menu.slots[0].item?.primaryActionID, action.id)
    }
}
