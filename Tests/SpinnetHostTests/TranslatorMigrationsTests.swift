import SpinnetTestSupport
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class TranslatorMigrationsTests: XCTestCase {
    private static let pluginID = PluginID("com.spinnet.translator")

    private func manifest() throws -> PluginManifest {
        try OfficialPluginFixtures.named("Translator").manifest
    }

    private func retired(_ id: String, _ command: String, title: String, input: JSONValue = .object([:])) throws -> ActionConfiguration {
        try ActionConfiguration(
            id: ActionID(id), pluginID: Self.pluginID,
            command: CommandDeclaration(id: CommandID(command), title: title, execution: .javascript, script: "translate.js"),
            input: input
        )
    }

    func testRetiredTranslatorActionsMoveOntoTheNewCommands() throws {
        let manifest = try manifest()
        let clipboardCommand = try XCTUnwrap(manifest.commands.first { $0.id.rawValue == "translator.clipboard" })
        let clipboard = try ActionConfiguration(id: ActionID("clip"), pluginID: manifest.id, command: clipboardCommand,
                                                input: .null)
        let url = try ActionConfiguration(
            id: ActionID("url"), pluginID: PluginID("com.spinnet.builtin.open-url"),
            command: CommandDeclaration(id: CommandID("builtin.open_url"), title: "Open URL", hostServiceID: "open.url"),
            input: .string("https://example.com")
        )
        let configuration = try HostConfiguration(
            actions: [try retired("copy", "translator.copy", title: "Translate Selection and Copy",
                                  input: .object(["target_language": .string("FR")])),
                      try retired("replace", "translator.replace", title: "Translate Selection in Place"),
                      clipboard, url],
            menu: MenuConfiguration(slots: [
                .occupied(try MenuItemConfiguration(primaryActionID: ActionID("copy"),
                                                    alternateActionIDs: [ActionID("replace"), ActionID("clip")], alias: "Translate")),
                .occupied(try MenuItemConfiguration(primaryActionID: ActionID("url")))
            ])
        )

        let migrated = try XCTUnwrap(manifest.migrate(configuration))

        XCTAssertEqual(migrated.menu, configuration.menu, "Slots, aliases and bindings are kept")
        XCTAssertEqual(migrated.actions.map(\.id), configuration.actions.map(\.id))
        XCTAssertEqual(migrated.actions.map(\.commandID.rawValue),
                       ["translator.selection", "translator.input", "translator.clipboard", "builtin.open_url"])
        XCTAssertEqual(migrated.actions[0].input, .null, "Nothing is configured on a Menu Item any more")
        XCTAssertEqual(migrated.actions[3], url, "Another Plugin's Action is untouched")

        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let registry = PluginRegistry(grantStore: grants, systemPermissionCheck: { _ in true })
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/translator"), manifest: manifest))
        for action in migrated.actions.prefix(3) {
            XCTAssertEqual(registry.availability(for: action), .available, "\(action.commandID) matches a registered Command")
        }
        XCTAssertNil(try manifest.migrate(migrated), "Nothing is left to move")
    }

    func testWithoutTheTranslatorNothingMoves() throws {
        let configuration = try HostConfiguration(
            actions: [try retired("copy", "translator.copy", title: "Translate Selection and Copy")],
            menu: MenuConfiguration(slots: [.occupied(try MenuItemConfiguration(primaryActionID: ActionID("copy")))])
        )
        let registry = PluginRegistry()
        for package in try OfficialPluginFixtures.all() where package.manifest.id != Self.pluginID {
            try registry.register(package)
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "TranslatorMigrationsTests-\(UUID().uuidString)"))

        XCTAssertEqual(try StoredDataMigration.migrate(configuration, registry: registry, pluginSettings: nil), configuration,
                       "A removed Translator leaves its Menu Items unavailable, as any removed Plugin does")
    }

    func testAnUpdateAppliesTheMigrationsOfThePluginItInstalls() throws {
        let manifest = try manifest()
        let configuration = try HostConfiguration(
            actions: [try retired("copy", "translator.copy", title: "Translate Selection and Copy")],
            menu: MenuConfiguration(slots: [.occupied(try MenuItemConfiguration(primaryActionID: ActionID("copy")))])
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranslatorMigrationsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        try settings.setValues(["endpoint": .string("https://api.deepl.com")], for: manifest.id)

        let updated = try StoredDataMigration.applyMigrations(declaredBy: manifest, to: configuration,
                                                              pluginSettings: settings)

        XCTAssertEqual(updated.actions.map(\.commandID.rawValue), ["translator.selection"])
        XCTAssertEqual(settings.values(for: manifest.id), ["deepl_endpoint": .string("https://api.deepl.com")])
        XCTAssertEqual(try StoredDataMigration.applyMigrations(declaredBy: manifest, to: updated,
                                                               pluginSettings: settings), updated)
        XCTAssertEqual(settings.values(for: manifest.id), ["deepl_endpoint": .string("https://api.deepl.com")])
    }

    func testVersionOneDeepLSettingsCarryOver() throws {
        let manifest = try manifest()
        let stored: [String: JSONValue] = ["endpoint": .string("https://api.deepl.com"), "credential": .string("deepl"),
                                           "target_language": .string("FR")]
        XCTAssertEqual(manifest.migrateSettings(stored),
                       ["deepl_endpoint": .string("https://api.deepl.com"), "deepl_credential": .string("deepl"),
                        "target_language": .string("FR")])
        XCTAssertNil(manifest.migrateSettings(["deepl_endpoint": .string("https://api.deepl.com")]),
                     "Nothing is left to move")
        XCTAssertEqual(manifest.migrateSettings(["endpoint": .string("https://old.example"),
                                                 "deepl_endpoint": .string("https://new.example")]),
                       ["deepl_endpoint": .string("https://new.example")], "A value saved by version 2 wins")
    }

    func testAnOverrideLeftOnAnActionIsDropped() throws {
        let manifest = try manifest()
        let command = try XCTUnwrap(manifest.commands.first { $0.id.rawValue == "translator.selection" })
        let configuration = try HostConfiguration(
            actions: [try ActionConfiguration(id: ActionID("a"), pluginID: manifest.id, command: command,
                                              input: .object(["target_language": .string("FR")]))],
            menu: MenuConfiguration(slots: [.occupied(try MenuItemConfiguration(primaryActionID: ActionID("a")))])
        )
        let migrated = try XCTUnwrap(manifest.migrate(configuration))
        XCTAssertEqual(migrated.actions.map(\.input), [.null])
        XCTAssertTrue(manifest.acceptsActionInput(.null, for: command))
        XCTAssertNil(try manifest.migrate(migrated), "Nothing is left to move")
    }
}
