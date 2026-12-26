import Foundation
import XCTest
@testable import SpinnetCore

final class NamespacesCommandInstallationTests: XCTestCase {
    private var directory: URL!
    private let grants = PluginCapabilityGrantStore()

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store(_ contracts: PluginInterfaceContracts = NamespacesProbeFixture.host)
        -> (registry: PluginRegistry, store: PluginInstallationStore) {
        let registry = PluginRegistry(contracts: contracts, grantStore: grants)
        return (registry, PluginInstallationStore(directory: directory.appendingPathComponent("Plugins"),
                                                  registry: registry, grants: grants, persistGrants: {},
                                                  storage: PluginStorage(directory: directory.appendingPathComponent("Storage"))))
    }

    private func assertRefused(_ change: @escaping (inout [String: JSONValue]) -> Void, with message: String,
                               file: StaticString = #filePath, line: UInt = #line) throws {
        let source = try NamespacesProbeFixture.write(change)
        let host = store()
        XCTAssertThrowsError(try host.store.review(source), file: file, line: line) {
            XCTAssertEqual($0.localizedDescription, message, file: file, line: line)
        }
        XCTAssertThrowsError(try host.store.install(from: source), file: file, line: line)
        XCTAssertNil(host.registry.package(for: NamespacesProbeFixture.pluginID), file: file, line: line)
    }

    func testTheProbeAndItsScriptlessCommandInstall() throws {
        let host = store()

        try host.store.installAgreeing(from: NamespacesProbeFixture.package)

        let manifest = try XCTUnwrap(host.registry.package(for: NamespacesProbeFixture.pluginID)?.manifest)
        let command = try XCTUnwrap(manifest.commands.first { $0.id == CommandID("probe.copy_greeting") })
        XCTAssertEqual(command.hostServiceID, "clipboard.write")
        XCTAssertEqual(command.fixedInput, .object(["text": .string("Hello from a Host Command")]))
        XCTAssertEqual(manifest.requiredCapabilities(for: command), [.writeClipboard])
    }

    func testTheProbesCommandsFollowCurrentSchemas() throws {
        let schema = HostServiceCatalogueTests.schemas.appendingPathComponent("namespaces.schema.json")
        let command = try JSONSchemaSubsetValidator(definition: "command", inSchemaAt: schema)
        guard case .object(let manifest) = try JSONDecoder().decode(
            JSONValue.self, from: Data(contentsOf: NamespacesProbeFixture.package.appendingPathComponent("manifest.json"))
        ), case .array(let commands)? = manifest["commands"] else { return XCTFail("The probe has no Commands") }
        for declared in commands {
            XCTAssertEqual(command.errors(for: declared), [])
        }
        let stable = try JSONSchemaSubsetValidator(schemaAt: HostServiceCatalogueTests.schemas.appendingPathComponent("manifest.schema.json"))
        let entire = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: NamespacesProbeFixture.package.appendingPathComponent("manifest.json")))
        XCTAssertEqual(stable.errors(for: entire), [])
        XCTAssertFalse(command.errors(for: .object(["id": .string("x"), "title": .string("X"), "execution": .string("host"),
                                                    "host_command": .string("url.open")])).isEmpty,
                       "The candidate refuses a Level 1 name")
    }

    func testInternalAdapterNamesAreRefusedWithCurrentIDs() throws {
        try assertRefused(NamespacesProbeFixture.naming("url.open"), with:
            "Command probe.copy_greeting of Namespaces Probe names internal adapter url.open; use open.url.")
        try assertRefused(NamespacesProbeFixture.naming("clipboard.copy"), with:
            "Command probe.copy_greeting of Namespaces Probe names internal adapter clipboard.copy; use selection.copy or clipboard.write.")
    }

    func testAnIDReservedAsACommandIsRefused() throws {
        for id in ["selection.replace", "apps.quit", "open.reveal"] {
            try assertRefused(NamespacesProbeFixture.naming(id), with:
                "Command probe.copy_greeting of Namespaces Probe names \(id), which is reserved and cannot run as a Command.")
        }
    }

    func testAnIDNotOfferedAsACommandOrNotInTheCatalogueIsRefused() throws {
        try assertRefused(NamespacesProbeFixture.naming("selection.readText"), with:
            "Command probe.copy_greeting of Namespaces Probe names selection.readText, which cannot run as a Command.")
        try assertRefused(NamespacesProbeFixture.naming("clipboard.copyAll"), with:
            "Command probe.copy_greeting of Namespaces Probe names clipboard.copyAll, which is not a Host Service of "
                + "the Plugin API catalogue.")
    }

    func testScriptlessCatalogueCommandsKeepTheirEntryPoints() throws {
        let host = store()
        try host.store.installAgreeing(from: NamespacesProbeFixture.write { manifest in
            NamespacesProbeFixture.hostCommand { command in
                command["host_command"] = .string("selection.paste")
                command["input"] = nil
            }(&manifest)
            guard case .array(var commands)? = manifest["commands"] else { return }
            for (id, name, field) in [("probe.press", "keyboard.press", "keyboard_shortcut"),
                                      ("probe.shortcut", "system.runShortcut", "shortcut"),
                                      ("probe.service", "system.runService", "text"),
                                      ("probe.open", "open.url", "url")] {
                commands.append(.object(["id": .string(id), "title": .string(id), "execution": .string("host"),
                                         "host_command": .string(name),
                                         "configuration_field": .object(["kind": .string(field)])]))
            }
            manifest["commands"] = .array(commands)
        })

        let manifest = try XCTUnwrap(host.registry.package(for: NamespacesProbeFixture.pluginID)?.manifest)
        for command in manifest.commands where command.execution == .host {
            XCTAssertEqual(manifest.requiredCapabilities(for: command), [], command.id.rawValue)
        }
        XCTAssertEqual(manifest.requiredSystemPermissions(for: manifest.commands[1]), [.accessibility])
    }

    func testACommandsInputBelongsToItsOperation() throws {
        try assertRefused(NamespacesProbeFixture.hostCommand { $0["input"] = .object(["message": .string("Hi")]) }, with:
            "Command probe.copy_greeting of Namespaces Probe: clipboard.write takes no input member message.")
        try assertRefused({ manifest in
            manifest["preset"] = .object(["readiness": .string("setup_required"), "is_configurable": .bool(true),
                                          "default_primary_command_id": .string("probe.shout")])
            NamespacesProbeFixture.hostCommand { command in
                command["is_configurable"] = .bool(true)
                command["configuration_field"] = .object(["kind": .string("text")])
            }(&manifest)
        }, with: "Command probe.copy_greeting of Namespaces Probe: clipboard.write's text is both fixed and configured.")
        try assertRefused(NamespacesProbeFixture.naming("screen.capture"), with:
            "Command probe.copy_greeting of Namespaces Probe: screen.capture needs source in the Command's input.")
        try assertRefused({ $0["capabilities"] = .array([.string("read_selected_text")]) }, with:
            "Command probe.copy_greeting of Namespaces Probe: clipboard.write needs Capability write_clipboard for the input its manifest gives.")
    }
}
