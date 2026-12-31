import Foundation
import XCTest
@testable import SpinnetCore

final class RegistryAndStoreTests: XCTestCase {
    func testRegistryLoadsFixtureThroughPublicPackagePath() throws {
        let registry = PluginRegistry()
        let manifest = try registry.register(packageAt: fixturePackageURL())

        XCTAssertEqual(manifest.id, PluginID("com.spinnet.fixture"))
        XCTAssertEqual(
            manifest.commands.map(\.id),
            [
                CommandID("fixture.open_url"),
                CommandID("fixture.open_application"),
                CommandID("fixture.open_file"),
                CommandID("fixture.open_folder"),
                CommandID("fixture.invoke_keyboard_shortcut"),
                CommandID("fixture.invoke_service"),
                CommandID("fixture.invoke_shortcut"),
                CommandID("fixture.copy_text"),
                CommandID("fixture.present_feedback"),
                CommandID("fixture.transform_text"),
                CommandID("fixture.transform_data")
            ]
        )
        let transformText = try XCTUnwrap(
            manifest.commands.first { $0.id == CommandID("fixture.transform_text") }
        )
        let transformData = try XCTUnwrap(
            manifest.commands.first { $0.id == CommandID("fixture.transform_data") }
        )
        XCTAssertFalse(transformText.isConfigurable)
        XCTAssertTrue(transformData.isConfigurable)
        XCTAssertEqual(registry.package(for: manifest.id)?.manifest, manifest)
        XCTAssertEqual(registry.manifests().map(\.id), [manifest.id])
    }

    func testActionLookupSurvivesReorderingAndRoundTripWithoutChangingTheSavedFormat() throws {
        let command = CommandDeclaration(id: CommandID("fixture.open_url"), title: "Open URL", hostServiceID: "open.url")
        let actions = try ["b", "a"].map { name in
            try ActionConfiguration(id: ActionID(name), pluginID: PluginID("com.spinnet.fixture"),
                                    command: command, input: .string("https://example.com/\(name)"))
        }
        let menu = try MenuConfiguration(items: [MenuItemConfiguration(primaryActionID: actions[1].id)])
        let original = try HostConfiguration(actions: actions, menu: menu)
        let encoded = try JSONEncoder().encode(original)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["actions", "menu"])
        let decoded = try JSONDecoder().decode(HostConfiguration.self, from: encoded)
        XCTAssertEqual(decoded, original)
        let reordered = try HostConfiguration(actions: actions.reversed(), menu: menu)
        for value in [original, decoded, reordered] {
            for action in actions { XCTAssertEqual(value.action(with: action.id), action) }
            XCTAssertNil(value.action(with: ActionID("absent")))
        }
        XCTAssertThrowsError(try HostConfiguration(actions: actions + [actions[1]], menu: menu))
    }

    func testHostConfigurationRejectsMenuActionThatIsNotConfigured() throws {
        let action = try ActionConfiguration(
            id: ActionID("configured"),
            pluginID: PluginID("com.spinnet.fixture"),
            command: CommandDeclaration(
                id: CommandID("fixture.open_url"),
                title: "Open URL",
                hostServiceID: "open.url"
            ),
            input: .string("https://example.com")
        )
        let menu = try MenuConfiguration(items: [
            try MenuItemConfiguration(primaryActionID: ActionID("missing"))
        ])

        XCTAssertThrowsError(try HostConfiguration(actions: [action], menu: menu))

        let menuWithMissingAlternate = try MenuConfiguration(items: [
            try MenuItemConfiguration(
                primaryActionID: action.id,
                alternateActionIDs: [ActionID("missing-alternate")]
            )
        ])
        XCTAssertThrowsError(
            try HostConfiguration(actions: [action], menu: menuWithMissingAlternate)
        )
    }

    func testRegistryReportsUnavailableConfiguredActions() throws {
        let registry = PluginRegistry()
        let originalManifest = try makeManifest(title: "Open URL")
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: originalManifest
        ))
        let action = try ActionConfiguration(
            id: ActionID("open-action"),
            pluginID: originalManifest.id,
            command: originalManifest.commands[0],
            input: .string("https://example.com")
        )

        XCTAssertTrue(registry.isEnabled(for: originalManifest.id))
        XCTAssertEqual(registry.availability(for: action), .available)

        try registry.setEnabled(false, for: originalManifest.id)
        XCTAssertFalse(registry.isEnabled(for: originalManifest.id))
        XCTAssertEqual(
            registry.availability(for: action),
            .unavailable(.pluginDisabled)
        )

        try registry.setEnabled(true, for: originalManifest.id)
        let changedManifest = try makeManifest(title: "Open a URL")
        try registry.replace(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: changedManifest
        ))
        XCTAssertEqual(
            registry.availability(for: action),
            .available
        )
        XCTAssertEqual(registry.title(of: action), "Open a URL")

        let missingCommandManifest = try makeManifest(
            title: "Another Command",
            commandID: CommandID("fixture.other")
        )
        try registry.replace(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: missingCommandManifest
        ))
        XCTAssertEqual(
            registry.availability(for: action),
            .unavailable(.commandMissing)
        )
    }

    func testLookingUpOnePresetChecksOnlyItsPluginAndUsesCurrentSettings() throws {
        var checked: [PluginID] = []
        var complete = false
        let registry = PluginRegistry(pluginSettingsComplete: { checked.append($0.id); return complete })
        for name in ["First", "Second"] {
            let manifest = try PluginManifest(
                id: PluginID("com.example.\(name)"), name: name, version: "1.0.0",
                commands: [CommandDeclaration(id: CommandID("run"), title: "Run", execution: .javascript,
                                              isConfigurable: false, script: "run.js")],
                settingsFields: [.init(kind: .text, key: "note")])
            try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/\(name)"), manifest: manifest))
        }
        let id = PluginID("com.example.Second")
        XCTAssertNil(registry.menuItemPreset(for: PluginID("com.example.missing")))
        XCTAssertTrue(checked.isEmpty)
        XCTAssertEqual(registry.menuItemPreset(for: id)?.needsPluginSettings, true)
        complete = true
        XCTAssertEqual(registry.menuItemPreset(for: id)?.needsPluginSettings, false)
        XCTAssertEqual(checked, [id, id])
        try registry.setEnabled(false, for: id)
        XCTAssertEqual(registry.menuItemPreset(for: id)?.unavailableReason, .pluginDisabled)
        let presets = registry.menuItemPresets()
        XCTAssertEqual(presets.map(\.name), ["First", "Second"])
        XCTAssertEqual(registry.menuItemPreset(for: id), presets.last)
    }

    func testCompatibilityPackageCanStayRegisteredWithoutALibraryPreset() throws {
        let manifest = try makeManifest(title: "Fixture Compatibility")
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture-compatibility.spinnetplugin"),
            manifest: manifest,
            isVisibleInLibrary: false
        )
        let registry = PluginRegistry()
        try registry.register(package)

        XCTAssertNil(registry.menuItemPreset(for: manifest.id))
        XCTAssertEqual(
            registry.command(for: manifest.id, commandID: manifest.commands[0].id),
            manifest.commands[0]
        )
        XCTAssertEqual(registry.manifests(), [manifest])
    }

    func testChangingCommandConfigurationMetadataDoesNotInvalidateAnAction() throws {
        let registry = PluginRegistry()
        let originalManifest = try PluginManifest(
            id: PluginID("com.spinnet.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [CommandDeclaration(
                id: CommandID("fixture.open"),
                title: "Open URL",
                isConfigurable: true,
                hostServiceID: "open.url"
            )]
        )
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: originalManifest
        ))
        let action = try ActionConfiguration(
            id: ActionID("open-action"),
            pluginID: originalManifest.id,
            command: originalManifest.commands[0],
            input: .string("https://example.com")
        )

        let updatedManifest = try PluginManifest(
            id: originalManifest.id,
            name: originalManifest.name,
            version: originalManifest.version,
            commands: [CommandDeclaration(
                id: CommandID("fixture.open"),
                title: "Open URL",
                isConfigurable: false,
                hostServiceID: "open.url"
            )]
        )
        try registry.replace(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: updatedManifest
        ))

        XCTAssertEqual(registry.availability(for: action), .available)
    }

    func testRegistryReportsMissingPluginAndCommand() throws {
        let registry = PluginRegistry()
        let action = try ActionConfiguration(
            id: ActionID("missing-action"),
            pluginID: PluginID("missing.plugin"),
            command: CommandDeclaration(
                id: CommandID("missing.command"),
                title: "Missing",
                hostServiceID: "open.url"
            ),
            input: .string("https://example.com")
        )

        XCTAssertEqual(
            registry.availability(for: action),
            .unavailable(.pluginMissing)
        )
    }

    func testMissingOneCapabilityBlocksAllCommandsAndThePresetUntilAgreement() throws {
        let manifest = try NetworkPluginFixture.manifest()
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/network"), manifest: manifest))
        grants.agree(only: .writeClipboard, to: manifest)
        let actions = try manifest.commands.map { command in
            try ActionConfiguration(id: ActionID(command.id.rawValue), pluginID: manifest.id, command: command, input: .null)
        }
        XCTAssertEqual(grants.missing(in: manifest), [.contactHTTPS])
        for action in actions {
            XCTAssertEqual(registry.availability(for: action), .unavailable(.capabilityDenied))
        }
        XCTAssertEqual(registry.menuItemPreset(for: manifest.id)?.unavailableReason, .capabilityDenied)

        grants.agree(to: manifest)
        for action in actions {
            XCTAssertEqual(registry.availability(for: action), .available)
        }
        XCTAssertEqual(registry.menuItemPreset(for: manifest.id)?.isAvailable, true)
    }

    func testRegistryMarksMissingFileResourceUnavailableWithoutDiscardingAction() throws {
        let registry = PluginRegistry()
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.resource-test"),
            name: "Resource Test",
            version: "1.0.0",
            commands: [CommandDeclaration(
                id: CommandID("resource.open-file"),
                title: "Open File",
                hostServiceID: "open.path"
            )]
        )
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/resource-test.spinnetplugin"),
            manifest: manifest
        ))
        let action = try ActionConfiguration(
            id: ActionID("missing-file"),
            pluginID: manifest.id,
            command: manifest.commands[0],
            input: .object(["path": .string("/tmp/spinnet-file-that-does-not-exist")])
        )

        let configuration = try HostConfiguration(
            actions: [action],
            menu: MenuConfiguration(items: [
                try MenuItemConfiguration(primaryActionID: action.id)
            ])
        )
        let editor = HostConfigurationEditor(
            registry: registry,
            configuration: configuration
        )

        XCTAssertEqual(
            editor.availability(for: action.id),
            .unavailable(.resourceMissing)
        )
        XCTAssertEqual(action.input, .object([
            "path": .string("/tmp/spinnet-file-that-does-not-exist")
        ]))
    }

    func testResourceResolverCanValidateApplicationBundleIdentifiersAtHostBoundary() throws {
        let command = CommandDeclaration(
            id: CommandID("resource.open-application"),
            title: "Open Application",
            hostServiceID: "open.application"
        )
        let action = try ActionConfiguration(
            id: ActionID("missing-application"),
            pluginID: PluginID("com.spinnet.resource-test"),
            command: command,
            input: .string("com.example.missing")
        )

        XCTAssertEqual(
            ActionResourceAvailability.missingReason(
                for: action,
                applicationExists: { _ in false }
            ),
            .resourceMissing
        )
        XCTAssertNil(
            ActionResourceAvailability.missingReason(
                for: action,
                applicationExists: { _ in true }
            )
        )
        XCTAssertFalse(
            ActionResourceAvailability.resourceExists(
                kind: .application,
                value: "com.example.missing",
                applicationExists: { _ in false }
            )
        )
    }

    private func makeManifest(
        title: String,
        commandID: CommandID = CommandID("fixture.open")
    ) throws -> PluginManifest {
        try PluginManifest(
            id: PluginID("com.spinnet.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [CommandDeclaration(
                id: commandID,
                title: title,
                hostServiceID: "open.url"
            )]
        )
    }

    private func fixturePackageURL() throws -> URL {
        let packageURL = try ScriptedPackageFixture.write()
        XCTAssertTrue(FileManager.default.fileExists(atPath: packageURL.path))
        return packageURL
    }
}
