import SpinnetTestSupport
import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class HostServicesTests: XCTestCase {
    func testUpgradeInheritsUnchangedGrantAndCanExecuteAfterRestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.spinnetplugin")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let command = CommandDeclaration(id: CommandID("copy"), title: "Copy", hostServiceID: "clipboard.write")
        let original = try PluginManifest(id: PluginID("example.inherit"), name: "Inherit", version: "1",
            capabilities: [.writeClipboard], commands: [command])
        let updated = try PluginManifest(id: original.id, name: original.name, version: "2",
            capabilities: original.capabilities, commands: [command])
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        var saved = Data()
        let installer = PluginInstallationStore(directory: directory.appendingPathComponent("installed"),
            registry: registry, grants: grants, persistGrants: { saved = try JSONEncoder().encode(grants.allConsents) })
        try JSONEncoder().encode(original).write(to: source.appendingPathComponent("manifest.json"))
        try installer.installAgreeing(from: source)
        grants.agree(to: original)
        try JSONEncoder().encode(updated).write(to: source.appendingPathComponent("manifest.json"))
        try installer.installAgreeing(from: source)
        let restored = PluginCapabilityGrantStore(consents: try JSONDecoder().decode([PluginConsent].self, from: saved))
        let restoredRegistry = PluginRegistry(grantStore: restored)
        try PluginInstallationStore(directory: directory.appendingPathComponent("installed"), registry: restoredRegistry,
            grants: restored, persistGrants: {}).restore()
        let adapter = RecordingHostCommandAdapter()
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(adapter: adapter, grantStore: restored))
        let action = try ActionConfiguration(id: ActionID("copy"), pluginID: original.id, command: command, input: .string("retained"))
        guard case .succeeded = runner.invoke(action, using: restoredRegistry).terminal else {
            return XCTFail("An unchanged grant should survive upgrade and restart")
        }
        XCTAssertEqual(adapter.copiedTexts, ["retained"])

        let expanded = try PluginManifest(id: original.id, name: original.name, version: "3",
            capabilities: [.writeClipboard, .readSelectedText], commands: [command])
        try JSONEncoder().encode(expanded).write(to: source.appendingPathComponent("manifest.json"))
        XCTAssertThrowsError(try installer.install(from: source))
        XCTAssertEqual(registry.package(for: original.id)?.manifest, updated)
        XCTAssertTrue(grants.allows(.writeClipboard, in: updated))
        let configuration = try HostConfiguration(actions: [action], menu: MenuConfiguration(items: [
            MenuItemConfiguration(primaryActionID: action.id)
        ]))
        let suite = "Spinnet.upgrade.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration),
            metadata: .current, capabilityGrantStore: grants, defaults: defaults, accessibilityPermissionCheck: { true })
        XCTAssertEqual(model.privacy.missingAccess(of: expanded), [.readSelectedText])
        XCTAssertTrue(grants.allows(.writeClipboard, in: expanded))
        XCTAssertFalse(grants.allows(.readSelectedText, in: expanded))
        let updatedRunner = HostActionRunner(executor: AppKitHostCommandExecutor(adapter: adapter, grantStore: grants))
        guard case .succeeded = updatedRunner.invoke(action, using: registry).terminal else {
            return XCTFail("The installed version must still work while an update waits")
        }
    }

    func testScopedClipboardGrantCannotAuthorizeAnExcludedCommand() throws {
        let first = CommandDeclaration(id: CommandID("first"), title: "First", hostServiceID: "clipboard.write")
        let second = CommandDeclaration(id: CommandID("second"), title: "Second", execution: .javascript, script: "second.js")
        let scope = PluginCapabilityScope(capability: .writeClipboard, commandIDs: [first.id], dataTypes: ["text"])
        let manifest = try PluginManifest(id: PluginID("example.exclusion"), name: "Exclusion", version: "1",
            capabilities: [.writeClipboard], capabilityScopes: [scope], commands: [first, second])
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/exclusion.spinnetplugin"), manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("second"), pluginID: manifest.id, command: second, input: .null)
        let adapter = RecordingHostCommandAdapter()
        XCTAssertFalse(grants.allows(.writeClipboard, for: second.id, in: manifest))
        let broker = CapabilityCheckedHostServiceBroker(grantStore: grants, systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: { "" }, clipboardWriter: { _ = adapter.copyText($0) }))
        let request = PluginRuntimeHostServiceRequest(invocationID: "second", actionID: action.id,
                                                      service: .writeClipboard, input: .string("secret"))
        let package = try XCTUnwrap(registry.package(for: manifest.id))
        XCTAssertThrowsError(try broker.execute(request: request, for: package, action: action)) { error in
            XCTAssertEqual(error as? PluginHostServiceError, .capabilityDenied(.writeClipboard))
        }
        XCTAssertTrue(adapter.copiedTexts.isEmpty)
    }

    func testConsentDisclosesBothScopedHistoryAndImplicitSelectedText() throws {
        let command = CommandDeclaration(id: CommandID("read"), title: "Read Text", scriptPath: "read.js")
        let scope = PluginCapabilityScope(capability: .readClipboardHistory, commandIDs: [command.id],
                                         dataTypes: ["text"], includesExistingHostData: true)
        let manifest = try PluginManifest(id: PluginID("example.mixed"), name: "Mixed", version: "1",
            capabilities: [.readSelectedText, .readClipboardHistory], capabilityScopes: [scope], commands: [command])
        let access = PluginAccess.all(of: manifest)
        XCTAssertEqual(access.map(\.title), ["Read Clipboard History", "Read Selected Text"])
        let history = try XCTUnwrap(access.first?.details)
        XCTAssertEqual(access.first?.purpose, "Used by Read Text")
        XCTAssertEqual(history.first { $0.label == "Allows" }?.lines.first?.contains("before you installed the Plugin"), true)
        XCTAssertEqual(history.first { $0.label == "Types" }?.lines, ["Text"])
    }

    func testScopedHostExpansionRequiresFreshConsent() throws {
        let command = CommandDeclaration(id: CommandID("translate"), title: "Translate", hostServiceID: "host.toast")
        let scope = PluginCapabilityScope(capability: .contactHTTPS, commandIDs: [command.id],
                                          dataTypes: ["text"], httpsHosts: ["api.example.com"])
        let expandedScope = PluginCapabilityScope(capability: .contactHTTPS, commandIDs: [command.id],
                                                  dataTypes: ["text"], httpsHosts: ["api.example.com", "images.example.com"])
        let original = try PluginManifest(id: PluginID("example.scoped"), name: "Scoped", version: "1",
            capabilities: [.contactHTTPS], capabilityScopes: [scope], commands: [command])
        let expanded = try PluginManifest(id: original.id, name: original.name, version: original.version,
            capabilities: [.contactHTTPS], capabilityScopes: [expandedScope], commands: [command])
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: original)
        let persisted = try JSONEncoder().encode(grants.allConsents)
        let restored = PluginCapabilityGrantStore(consents: try JSONDecoder().decode([PluginConsent].self, from: persisted))
        let registry = PluginRegistry(grantStore: restored)
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/scoped.spinnetplugin"), manifest: expanded))
        let action = try ActionConfiguration(id: ActionID("translate"), pluginID: original.id, command: command, input: .string("text"))
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(grantStore: restored))
        XCTAssertEqual(registry.availability(for: action), .unavailable(.capabilityDenied))
        guard case .failed = runner.invoke(action, using: registry).terminal else { return XCTFail("Old scope must not authorize expansion") }
        restored.agree(to: expanded)
        XCTAssertEqual(registry.availability(for: action), .available)
        let contact = try XCTUnwrap(PluginAccess.all(of: expanded).first)
        XCTAssertEqual(contact.purpose, "Used by Translate")
        XCTAssertEqual(contact.details.first { $0.label == "Hosts" }?.lines, ["api.example.com, images.example.com"])
    }

    func testInstalledPluginDenialSurvivesRestartAndRepairPreservesMenuItem() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.spinnetplugin")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let command = CommandDeclaration(id: CommandID("copy"), title: "Copy", hostServiceID: "clipboard.write")
        let manifest = try PluginManifest(id: PluginID("example.installed"), name: "Installed", version: "1",
                                         capabilities: [.writeClipboard], commands: [command])
        try JSONEncoder().encode(manifest).write(to: source.appendingPathComponent("manifest.json"))
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        var savedGrants = Data()
        let installer = PluginInstallationStore(directory: directory.appendingPathComponent("installed"),
                                                registry: registry, grants: grants,
                                                persistGrants: { savedGrants = try JSONEncoder().encode(grants.allConsents) })
        try installer.installAgreeing(from: source)
        grants.removeConsent(for: manifest.id)
        savedGrants = try JSONEncoder().encode(grants.allConsents)
        let restoredGrants = PluginCapabilityGrantStore(consents: try JSONDecoder().decode([PluginConsent].self, from: savedGrants))
        let restoredRegistry = PluginRegistry(grantStore: restoredGrants)
        try PluginInstallationStore(directory: directory.appendingPathComponent("installed"), registry: restoredRegistry,
                                    grants: restoredGrants, persistGrants: {}).restore()
        let action = try ActionConfiguration(id: ActionID("copy"), pluginID: manifest.id, command: command, input: .string("hello"))
        let configuration = try HostConfiguration(actions: [action], menu: MenuConfiguration(items: [
            MenuItemConfiguration(primaryActionID: action.id)
        ]))
        let editor = HostConfigurationEditor(registry: restoredRegistry, configuration: configuration)
        let suite = "Spinnet.permissions.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = SettingsWindowModel(editor: editor, metadata: .current, capabilityGrantStore: restoredGrants,
                                        defaults: defaults, accessibilityPermissionCheck: { true })
        let adapter = RecordingHostCommandAdapter()
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(adapter: adapter, grantStore: restoredGrants))
        model.privacy.agreeToPlugin = { restoredGrants.agree(to: $0) }
        for allowed in [false, true, false] {
            if allowed {
                model.privacy.reviewAccess(of: manifest.id)
                model.privacy.agree()
            } else {
                restoredGrants.removeConsent(for: manifest.id)
            }
            XCTAssertEqual(model.menuEditor.menuSlots.first?.item?.primaryAction.availability.isAvailable, allowed)
            XCTAssertEqual(editor.configuration, configuration)
            if allowed {
                guard case .succeeded = runner.invoke(action, using: restoredRegistry).terminal else { return XCTFail("Repair must execute") }
            } else {
                guard case .failed = runner.invoke(action, using: restoredRegistry).terminal else { return XCTFail("Denial must persist") }
            }
        }
        XCTAssertEqual(adapter.copiedTexts, ["hello"])
        XCTAssertNotEqual(restoredRegistry.package(for: manifest.id)?.rootURL, source)
    }

    func testRuntimeRechecksSystemPermissionAfterMenuWasAvailable() throws {
        var trusted = true
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants, systemPermissionCheck: { _ in trusted })
        let command = CommandDeclaration(id: CommandID("paste"), title: "Paste", hostServiceID: "selection.paste")
        let manifest = try PluginManifest(id: PluginID("example.system"), name: "System", version: "1", commands: [command])
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/system.spinnetplugin"), manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("paste"), pluginID: manifest.id, command: command, input: .null)
        XCTAssertTrue(registry.availability(for: action).isAvailable)
        trusted = false
        let adapter = RecordingHostCommandAdapter()
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(adapter: adapter, grantStore: grants,
                                                                         systemPermissionCheck: { _ in trusted }))
        guard case .failed = runner.invoke(action, using: registry).terminal else { return XCTFail("System revocation must be live") }
        XCTAssertEqual(registry.availability(for: action), .unavailable(.systemPermissionDenied))
        XCTAssertEqual(adapter.pasteCount, 0)
    }

    func testExpandedUpdateCannotReuseEvenSameVersionGrant() throws {
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        let command = CommandDeclaration(id: CommandID("copy"), title: "Copy", hostServiceID: "clipboard.write")
        let original = try PluginManifest(id: PluginID("example.update"), name: "Update", version: "1",
                                         capabilities: [.writeClipboard], commands: [command])
        let root = URL(fileURLWithPath: "/tmp/update.spinnetplugin")
        try registry.register(PluginPackage(rootURL: root, manifest: original))
        grants.agree(to: original)
        let action = try ActionConfiguration(id: ActionID("copy"), pluginID: original.id, command: command, input: .string("hello"))
        XCTAssertTrue(registry.availability(for: action).isAvailable)
        let expanded = try PluginManifest(id: original.id, name: "Update", version: "1",
                                         capabilities: [.writeClipboard, .readSelectedText], commands: [command])
        try registry.replace(PluginPackage(rootURL: root, manifest: expanded))
        XCTAssertFalse(registry.availability(for: action).isAvailable)
        let adapter = RecordingHostCommandAdapter()
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(adapter: adapter, grantStore: grants))
        guard case .failed = runner.invoke(action, using: registry).terminal else { return XCTFail("Update needs consent") }
        XCTAssertTrue(adapter.copiedTexts.isEmpty)
        grants.agree(to: original)
        XCTAssertFalse(registry.availability(for: action).isAvailable, "All expanded requests need a decision before activation")
        grants.agree(to: expanded)
        XCTAssertTrue(registry.availability(for: action).isAvailable)
    }

    func testPermissionRepairAndRevocationUpdateVisibleAvailabilityAndBoundHostAction() throws {
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants, systemPermissionCheck: { _ in true })
        let command = CommandDeclaration(id: CommandID("copy"), title: "Copy", hostServiceID: "clipboard.write")
        let manifest = try PluginManifest(id: PluginID("example.permissions"), name: "Permissions",
                                          version: "1", capabilities: [.writeClipboard], commands: [command])
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/permissions.spinnetplugin"), manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("copy"), pluginID: manifest.id,
                                             command: command, input: .string("hello"))
        let adapter = RecordingHostCommandAdapter()
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(
            adapter: adapter, grantStore: grants, systemPermissionCheck: { _ in true }))
        for allowed in [false, true, false, true] {
            if allowed { grants.agree(to: manifest) } else { grants.removeConsent(for: manifest.id) }
            XCTAssertEqual(registry.availability(for: action).isAvailable, allowed)
            let outcome = runner.invoke(action, using: registry)
            if allowed {
                guard case .succeeded = outcome.terminal else { return XCTFail("Grant Access must repair execution") }
            } else {
                XCTAssertEqual(registry.availability(for: action).reason?.description, "Allow this Plugin's access in the Library")
                guard case .failed = outcome.terminal else { return XCTFail("Denied access must not execute") }
            }
            XCTAssertNotNil(registry.package(for: manifest.id))
        }
        XCTAssertEqual(adapter.copiedTexts, ["hello", "hello"])
    }

    func testHostExecutorRoutesEachOperationToItsAdapter() throws {
        let folder = FileManager.default.temporaryDirectory.path
        let operations: [(String, CommandConfigurationFieldKind?, JSONValue)] = [
            ("open.url", nil, .object(["url": .string("https://example.com")])),
            ("open.application", nil, .object(["application": .string("com.apple.TextEdit")])),
            ("open.path", .folder, .object(["path": .string(folder)])),
            ("open.path", .file, .object(["path": .string("/tmp/example.txt")])),
            ("keyboard.press", nil, .object(["key": .string("P"), "modifiers": .array([.string("command"), .string("shift")])])),
            ("system.runService", nil, .object(["name": .string("Copy")])),
            ("system.runShortcut", nil, .object(["name": .string("Spinnet")])),
            ("clipboard.write", nil, .object(["text": .string("copied text")])),
            ("selection.paste", nil, .null),
            ("selection.cut", nil, .null),
            ("host.toast", nil, .object(["text": .string("fixture feedback")]))
        ]
        let commands = operations.enumerated().map { index, operation in
            CommandDeclaration(id: CommandID("fixture.\(index)"), title: operation.0,
                               configurationField: operation.1.map { CommandConfigurationField(kind: $0) },
                               hostServiceID: operation.0)
        }
        let manifest = try PluginManifest(id: PluginID("com.example.fixture"), name: "Fixture", version: "1.0.0",
                                          capabilities: [.writeClipboard], commands: commands)
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"), manifest: manifest))
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        var feedback: [String] = []
        let adapter = RecordingHostCommandAdapter()
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(
            adapter: adapter, grantStore: grants, systemPermissionCheck: { _ in true },
            toastPresenter: { feedback.append($0) }
        ))

        for (command, operation) in zip(commands, operations) {
            let action = try ActionConfiguration(id: ActionID(command.id.rawValue), pluginID: manifest.id,
                                                 command: command, input: operation.2)
            let terminal = runner.invoke(action, using: registry).terminal
            guard case .succeeded = terminal else { XCTFail("\(operation.0): \(terminal)"); continue }
        }

        XCTAssertEqual(adapter.openedApplications, ["com.apple.TextEdit"])
        XCTAssertEqual(adapter.openedFiles, ["/tmp/example.txt"])
        XCTAssertEqual(adapter.openedFolders, [folder])
        XCTAssertEqual(adapter.openedURLs, ["https://example.com"])
        XCTAssertEqual(adapter.keyboardShortcuts.map(\.keyCode), [35])
        XCTAssertEqual(adapter.services.map { $0.0 }, ["Copy"])
        XCTAssertEqual(adapter.shortcuts.map { $0.0 }, ["Spinnet"])
        XCTAssertEqual(adapter.copiedTexts, ["copied text"])
        XCTAssertEqual(adapter.pasteCount, 1)
        XCTAssertEqual(adapter.cutCount, 1)
        XCTAssertEqual(feedback, ["fixture feedback"])
    }

    func testCatalogueCommandsRunThroughTheSameAdaptersAndChecks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func command(_ id: String, _ service: String, fixed: JSONValue? = nil,
                     field: CommandConfigurationFieldKind? = nil) -> CommandDeclaration {
            CommandDeclaration(id: CommandID(id), title: id, isConfigurable: field != nil,
                               configurationField: field.map { CommandConfigurationField(kind: $0) },
                               hostServiceID: service, fixedInput: fixed)
        }
        let commands = [
            command("fixture.copy", "clipboard.write", fixed: .object(["text": .string("copied")])),
            command("fixture.folder", "open.path", field: .folder),
            command("fixture.folder-in-app", "open.path", fixed: .object(["application": .string("com.example.editor")]), field: .folder),
            command("fixture.paste", "selection.paste"),
            command("fixture.toast", "host.toast", fixed: .object(["text": .string("Done")])),
            command("fixture.settings", "host.showPluginSettings")
        ]
        let manifest = try PluginManifest(
            id: PluginID("com.example.catalogue"),
            name: "Catalogue Fixture", version: "1.0.0", capabilities: [.writeClipboard, .openLocalPath], commands: commands,
            preset: MenuItemPresetDeclaration(readiness: .setupRequired)
        )
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/catalogue.spinnetplugin"),
                                            manifest: manifest))
        let grants = PluginCapabilityGrantStore()
        let adapter = RecordingHostCommandAdapter()
        var toasts: [String] = []
        var settings: [PluginID] = []
        let runner = HostActionRunner(executor: AppKitHostCommandExecutor(
            adapter: adapter, grantStore: grants, systemPermissionCheck: { _ in true },
            toastPresenter: { toasts.append($0) }, pluginSettingsPresenter: { settings.append($0) }
        ))
        func run(_ command: CommandDeclaration, _ input: JSONValue = .null) throws -> ActionTerminalOutcome {
            runner.invoke(try ActionConfiguration(id: ActionID(command.id.rawValue), pluginID: manifest.id,
                                                  command: command, input: input), using: registry).terminal
        }

        guard case .failed(let refused) = try run(commands[0]) else { return XCTFail("Copying needs its grant") }
        XCTAssertEqual(refused.category, .capabilityDenied)
        grants.agree(to: manifest)
        for (command, input) in [(commands[0], JSONValue.null), (commands[1], .string(folder.path)),
                                 (commands[2], .string(folder.path)), (commands[3], .null), (commands[4], .null), (commands[5], .null)] {
            guard case .succeeded = try run(command, input) else { return XCTFail("\(command.id.rawValue) failed") }
        }
        let refusing = HostActionRunner(executor: AppKitHostCommandExecutor(
            adapter: RecordingHostCommandAdapter(accepted: false), grantStore: grants, systemPermissionCheck: { _ in true }
        ))
        guard case .failed(let missing) = refusing.invoke(try ActionConfiguration(
            id: ActionID("missing"), pluginID: manifest.id, command: commands[1],
            input: .string(folder.appendingPathComponent("gone").path)
        ), using: registry).terminal else {
            return XCTFail("A missing file cannot open")
        }

        XCTAssertEqual(adapter.copiedTexts, ["copied"])
        XCTAssertEqual(adapter.openedFolders, [folder.path])
        XCTAssertEqual(adapter.openedPathsInApps, [[folder.path, "com.example.editor"]])
        XCTAssertEqual(adapter.pasteCount, 1)
        XCTAssertEqual(toasts, ["Done"])
        XCTAssertEqual(settings, [manifest.id])
        XCTAssertEqual(missing.category, .hostServiceFailed, "An unavailable target is the operation's failure")
    }

    func testCopyTextRequiresTheDeclaredCapabilityAndCurrentGrant() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.copy_text"),
            title: "Copy Text",
            hostServiceID: "clipboard.write"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.fixture"),
            name: "Fixture",
            version: "1.0.0",
            capabilities: [.writeClipboard],
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        )
        let registry = PluginRegistry()
        try registry.register(package)
        let action = try ActionConfiguration(
            id: ActionID("copy"),
            pluginID: manifest.id,
            command: command,
            input: .string("secret")
        )
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(
            adapter: adapter,
            grantStore: PluginCapabilityGrantStore(),
            systemPermissionCheck: { _ in true }
        )

        let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)

        guard case .failed(let failure) = outcome.terminal else {
            return XCTFail("A withheld Capability must fail")
        }
        XCTAssertEqual(failure.category, .capabilityDenied)
        XCTAssertTrue(adapter.copiedTexts.isEmpty)
    }

    func testCopyTextWithoutInputCopiesTheCurrentSelectedText() throws {
        let command = CommandDeclaration(
            id: CommandID("builtin.copy_selected_text"),
            title: "Copy Selected Text",
            isConfigurable: false,
            hostServiceID: "selection.copy"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.builtin.copy"),
            name: "Copy Selected Text",
            version: "1.0.0",
            capabilities: [.readSelectedText, .writeClipboard],
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/System/Library/CoreServices/SpinnetBuiltInPresets"),
            manifest: manifest
        )
        let registry = PluginRegistry()
        try registry.register(package)
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(
            adapter: adapter,
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            selectedTextProvider: { "selected from the focused app" }
        )
        let action = try ActionConfiguration(
            id: ActionID("copy-selection"),
            pluginID: manifest.id,
            command: command,
            input: .null
        )

        let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)

        guard case .succeeded = outcome.terminal else {
            return XCTFail("Copy Selected Text should succeed")
        }
        XCTAssertEqual(adapter.copiedTexts, ["selected from the focused app"])
    }

    func testCopyTextWithoutInputRequiresBothSelectionAndClipboardGrants() throws {
        let command = CommandDeclaration(
            id: CommandID("builtin.copy_selected_text"),
            title: "Copy Selected Text",
            isConfigurable: false,
            hostServiceID: "selection.copy"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.spinnet.builtin.copy"),
            name: "Copy Selected Text",
            version: "1.0.0",
            capabilities: [.readSelectedText, .writeClipboard],
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/copy.spinnetplugin"),
            manifest: manifest
        )
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(package)
        grants.agree(only: .writeClipboard, to: manifest)
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(
            adapter: adapter,
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            selectedTextProvider: { "selection" }
        )
        let action = try ActionConfiguration(
            id: ActionID("copy-selection"),
            pluginID: manifest.id,
            command: command,
            input: .null
        )

        let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)

        XCTAssertEqual(registry.availability(for: action), .unavailable(.capabilityDenied))
        guard case .failed(let failure) = outcome.terminal else {
            return XCTFail("A missing selection grant should fail")
        }
        XCTAssertEqual(failure.category, .commandUnavailable)
        XCTAssertTrue(adapter.copiedTexts.isEmpty)
    }

    func testCopyTextUsesTheSameSelectionProviderWithTextScopedClipboardAccess() throws {
        let command = CommandDeclaration(id: CommandID("copy"), title: "Copy", hostServiceID: "selection.copy")
        let clipboardScope = PluginCapabilityScope(
            capability: .readCurrentClipboard,
            commandIDs: [command.id],
            dataTypes: ["text"]
        )
        let manifest = try PluginManifest(
            id: PluginID("example.copy-fallback"),
            name: "Copy Fallback",
            version: "1",
            capabilities: [.readSelectedText, .readCurrentClipboard, .writeClipboard],
            capabilityScopes: [clipboardScope],
            commands: [command]
        )
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/copy-fallback.spinnetplugin"),
            manifest: manifest
        ))
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(
            adapter: adapter,
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            selectedTextProvider: {
                "selected text"
            }
        )
        let action = try ActionConfiguration(
            id: ActionID("copy"),
            pluginID: manifest.id,
            command: command,
            input: .null
        )

        let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)

        guard case .succeeded = outcome.terminal else {
            return XCTFail("The selection provider should be used")
        }
        XCTAssertEqual(adapter.copiedTexts, ["selected text"])
    }

    func testTheHostCommandPluginsExposeIndependentHostOperations() throws {
        let packages = try OfficialPluginFixtures.hostCommandPlugins()
        let registry = PluginRegistry()
        for package in packages { try registry.register(package) }

        let presets = registry.menuItemPresets()
        XCTAssertEqual(presets.count, packages.count, "One Preset per Plugin")
        XCTAssertTrue(presets.contains { $0.name == "Open URL" && $0.readiness == .setupRequired })
        XCTAssertTrue(presets.contains { $0.name == "Open Application" && $0.readiness == .setupRequired })
        XCTAssertTrue(presets.contains { $0.name == "Open File" && $0.readiness == .setupRequired })
        XCTAssertTrue(presets.contains { $0.name == "Open Folder" && $0.readiness == .setupRequired })
        XCTAssertTrue(presets.contains { $0.name == "Run Shortcut" && $0.readiness == .setupRequired })
        XCTAssertTrue(presets.contains { $0.name == "Paste" && $0.readiness == .readyToUse })
        XCTAssertTrue(presets.contains { $0.name == "Cut" && $0.readiness == .readyToUse })
        let copy = try XCTUnwrap(presets.first { $0.name == "Copy Selected Text" })
        XCTAssertFalse(copy.isConfigurable)
        XCTAssertEqual(copy.commands.first?.hostServiceID, "selection.copy")
    }

    func testPasteAndCutPresetsRequireAccessibilityBeforeSendingTheEdit() throws {
        let packages = try OfficialPluginFixtures.hostCommandPlugins()
        let registry = PluginRegistry()
        for package in packages { try registry.register(package) }
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(
            adapter: adapter,
            systemPermissionCheck: { _ in false }
        )

        for name in ["Paste", "Cut"] {
            let preset = try XCTUnwrap(registry.menuItemPresets().first { $0.name == name })
            let command = try XCTUnwrap(preset.commands.first)
            let action = try ActionConfiguration(
                id: ActionID("\(name.lowercased())-action"),
                pluginID: preset.pluginID,
                command: command,
                input: .null
            )

            let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)

            guard case .failed(let failure) = outcome.terminal else {
                return XCTFail("\(name) should require Accessibility")
            }
            XCTAssertEqual(failure.category, .systemPermissionDenied)
        }

        XCTAssertEqual(adapter.pasteCount, 0)
        XCTAssertEqual(adapter.cutCount, 0)
    }

    func testKeyboardShortcutRequiresAccessibilitySystemPermission() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.keyboard_shortcut"),
            title: "Keyboard Shortcut",
            hostServiceID: "keyboard.press"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        )
        let registry = PluginRegistry()
        try registry.register(package)
        let action = try ActionConfiguration(
            id: ActionID("shortcut"),
            pluginID: manifest.id,
            command: command,
            input: .object(["key_code": .number(35)])
        )
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(
            adapter: adapter,
            systemPermissionCheck: { _ in false }
        )

        let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)

        guard case .failed(let failure) = outcome.terminal else {
            return XCTFail("A missing System Permission must fail")
        }
        XCTAssertEqual(failure.category, .systemPermissionDenied)
        XCTAssertTrue(adapter.keyboardShortcuts.isEmpty)
    }

    func testKeyboardShortcutAcceptsMacSymbolAndPlusNotation() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.keyboard_shortcut"),
            title: "Keyboard Shortcut",
            hostServiceID: "keyboard.press"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        )
        let registry = PluginRegistry()
        try registry.register(package)
        let action = try ActionConfiguration(
            id: ActionID("shortcut"),
            pluginID: manifest.id,
            command: command,
            input: .string("cmd+shift+P")
        )
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(
            adapter: adapter,
            systemPermissionCheck: { _ in true }
        )

        let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)

        guard case .succeeded = outcome.terminal else {
            return XCTFail("A valid keyboard shortcut should succeed")
        }
        XCTAssertEqual(adapter.keyboardShortcuts.map(\.keyCode), [35])
        XCTAssertEqual(
            adapter.keyboardShortcuts.first?.modifiers,
            UInt64(CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue)
        )
    }

    func testKeyboardExecutionRejectsInputsThatCannotBeSaved() throws {
        let command = CommandDeclaration(id: CommandID("keyboard"), title: "Keyboard", hostServiceID: "keyboard.press")
        let manifest = try PluginManifest(id: PluginID("example.keyboard"), name: "Keyboard", version: "1", commands: [command])
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/keyboard.spinnetplugin"), manifest: manifest)
        let registry = PluginRegistry()
        try registry.register(package)
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(adapter: adapter, systemPermissionCheck: { _ in true })
        let inputs: [JSONValue] = [
            .string("A+"), .string("+A"),
            .object(["key": .string("C"), "modifiers": .string("")]),
            .object(["key": .string("C"), "modifiers": .string("+")])
        ]
        for (index, input) in inputs.enumerated() {
            let action = try ActionConfiguration(id: ActionID("keyboard-\(index)"), pluginID: manifest.id,
                                                command: command, input: input)
            guard case .failed = HostActionRunner(executor: executor).invoke(action, using: registry).terminal else {
                XCTFail("The executor accepted an invalid keyboard input: \(input)")
                continue
            }
        }
        XCTAssertTrue(adapter.keyboardShortcuts.isEmpty)
    }

    func testKeyboardExecutionMapsTheSharedGrammarWithoutLosingNativeFlags() throws {
        let command = CommandDeclaration(id: CommandID("keyboard"), title: "Keyboard", hostServiceID: "keyboard.press")
        let manifest = try PluginManifest(id: PluginID("example.keyboard"), name: "Keyboard", version: "1", commands: [command])
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/keyboard.spinnetplugin"), manifest: manifest)
        let registry = PluginRegistry()
        try registry.register(package)
        let adapter = RecordingHostCommandAdapter()
        let executor = AppKitHostCommandExecutor(adapter: adapter, systemPermissionCheck: { _ in true })
        let cases: [(JSONValue, UInt16, UInt64)] = [
            (.string("⌘⇧P"), 35, CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue),
            (.string("cmd++P"), 35, CGEventFlags.maskCommand.rawValue),
            (.string("fn+F20"), 90, CGEventFlags.maskSecondaryFn.rawValue),
            (.object(["key_code": .number(127), "modifiers": .number(4294967296)]), 127, 4294967296),
            (.object(["character": .string("p"), "modifier_flags": .array([])]), 35, 0),
            (.object(["key": .string("ENTER"), "modifiers": .string("caps lock")]), 36, CGEventFlags.maskAlphaShift.rawValue)
        ]
        for (index, test) in cases.enumerated() {
            let action = try ActionConfiguration(id: ActionID("keyboard-\(index)"), pluginID: manifest.id,
                                                command: command, input: test.0)
            guard case .succeeded = HostActionRunner(executor: executor).invoke(action, using: registry).terminal else {
                XCTFail("The executor rejected a valid keyboard input: \(test.0)")
                continue
            }
            XCTAssertEqual(adapter.keyboardShortcuts.last, HostKeyboardShortcut(keyCode: test.1, modifiers: test.2))
        }
        XCTAssertEqual(adapter.keyboardShortcuts.count, cases.count)
    }

    func testMalformedCatalogueCommandInputHasStableFailureOutcome() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.open_url"),
            title: "Open URL",
            hostServiceID: "open.url"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        )
        let registry = PluginRegistry()
        try registry.register(package)
        let action = try ActionConfiguration(
            id: ActionID("bad-url"),
            pluginID: manifest.id,
            command: command,
            input: .string("not a URL")
        )

        let outcome = HostActionRunner(
            executor: AppKitHostCommandExecutor(
                adapter: RecordingHostCommandAdapter()
            )
        ).invoke(action, using: registry)

        guard case .failed(let failure) = outcome.terminal else {
            return XCTFail("Malformed input must fail")
        }
        XCTAssertEqual(failure.category, .hostServiceFailed)
    }

    func testPluginFileOpeningRefusesCommandAppsEvenThroughASymbolicLink() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("script.command")
        let link = directory.appendingPathComponent("document.txt")
        let document = directory.appendingPathComponent("notes.txt")
        try Data().write(to: script)
        try Data().write(to: document)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: script)
        let terminal = "com.apple.Terminal"
        let opening = PluginFileOpening { file, named in
            named ?? (file.lastPathComponent == script.lastPathComponent ? terminal : "com.apple.TextEdit")
        }
        let adapter = RecordingHostCommandAdapter()
        let grants = PluginCapabilityGrantStore()
        let executor = AppKitHostCommandExecutor(adapter: adapter, fileOpening: opening, grantStore: grants)
        XCTAssertEqual(opening.refusal(toOpen: script, in: nil), PluginFileOpening.refusal)
        XCTAssertEqual(opening.refusal(toOpen: link, in: nil), PluginFileOpening.refusal)
        XCTAssertEqual(opening.refusal(toOpen: document, in: terminal), PluginFileOpening.refusal)
        XCTAssertNil(opening.refusal(toOpen: document, in: nil))
        XCTAssertNil(opening.refusal(toOpen: directory, in: terminal))
        func open(_ url: URL, in app: String? = nil) throws {
            var input: [String: JSONValue] = ["path": .string(url.path)]
            if let app { input["application"] = .string(app) }
            let command = CommandDeclaration(id: CommandID("open"), title: "Open", isConfigurable: false,
                                             hostServiceID: "open.path", fixedInput: .object(input))
            let manifest = try PluginManifest(id: PluginID("example.open"), name: "Open", version: "1",
                                              capabilities: [.openLocalPath], commands: [command])
            grants.agree(to: manifest)
            let action = try ActionConfiguration(id: ActionID("open"), pluginID: manifest.id, command: command, input: .null)
            let registry = PluginRegistry(grantStore: grants)
            try registry.register(PluginPackage(rootURL: directory, manifest: manifest))
            let outcome = HostActionRunner(executor: executor).invoke(action, using: registry)
            if case .failed(let failure) = outcome.terminal {
                throw failure
            }
        }
        for url in [script, link] {
            for app in [nil, terminal] {
                XCTAssertThrowsError(try open(url, in: app)) { error in
                    XCTAssertEqual((error as? ActionFailure)?.message,
                                   HostCommandExecutionError.unavailable(PluginFileOpening.refusal).localizedDescription)
                }
            }
        }
        XCTAssertTrue(adapter.openedFiles.isEmpty)
        XCTAssertTrue(adapter.openedPathsInApps.isEmpty)
        XCTAssertTrue(adapter.openedFolders.isEmpty)
        try open(document)
        try open(directory, in: terminal)
        XCTAssertEqual(adapter.openedFiles, [document.path])
        XCTAssertEqual(adapter.openedPathsInApps, [[directory.path, terminal]])
    }

    func testOnlyAMissingPathFailsAsNotFound() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let missing = directory.appendingPathComponent("missing.txt")
        let document = directory.appendingPathComponent("notes.txt")
        try Data().write(to: document)
        let provider = AppKitPluginHostServiceProvider()
        let notFound = PluginHostServiceError.pathNotFound("The local file or folder does not exist")

        XCTAssertThrowsError(try provider.openLocalPath(missing)) { XCTAssertEqual($0 as? PluginHostServiceError, notFound) }
        XCTAssertThrowsError(try provider.openLocalPath(missing, application: "com.apple.TextEdit")) {
            XCTAssertEqual($0 as? PluginHostServiceError, notFound)
        }
        XCTAssertThrowsError(try provider.openLocalPath(document, application: "com.apple.Terminal")) {
            XCTAssertEqual($0 as? PluginHostServiceError, .unavailable(PluginFileOpening.refusal))
        }
    }

    func testAPathNamesAnAppOnlyWhenOneIsThere() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        let script = directory.appendingPathComponent("script.command")
        let tool = directory.appendingPathComponent("tool")
        try Data("#!/bin/sh\n".utf8).write(to: script)
        try Data("#!/bin/sh\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let disguised = directory.appendingPathComponent("Disguised.app")
        let linked = directory.appendingPathComponent("Linked.app")
        try FileManager.default.createSymbolicLink(at: disguised, withDestinationURL: script)
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: calculator)

        for path in [script.path, tool.path, disguised.path, directory.path, directory.path + "/Missing.app"] {
            XCTAssertNil(AppKitHostCommandAdapter.applicationURL(for: path), path)
        }
        XCTAssertEqual(AppKitHostCommandAdapter.applicationURL(for: calculator.path)?.path, calculator.path)
        XCTAssertEqual(AppKitHostCommandAdapter.applicationURL(for: linked.path)?.path, linked.path)
        XCTAssertNotNil(AppKitHostCommandAdapter.applicationURL(for: "com.apple.calculator"))
    }

    func testFileRefusalIsExplainedInBothLanguages() {
        HostLocalization.withLanguage(.english) {
            XCTAssertEqual(HostFailureWording.hostReason(PluginFileOpening.refusal),
                           "Plugins cannot open files in Terminal and other Apps that run commands.")
        }
        HostLocalization.withLanguage(.simplifiedChinese) {
            XCTAssertEqual(HostFailureWording.hostReason(PluginFileOpening.refusal), "插件不能用终端这类能执行命令的 App 打开文件。")
        }
    }

    func testUnavailableHostCommandHasStableUserVisibleFailure() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.open_file"),
            title: "Open File",
            hostServiceID: "open.path"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        )
        let registry = PluginRegistry()
        try registry.register(package)
        let action = try ActionConfiguration(
            id: ActionID("missing-file"),
            pluginID: manifest.id,
            command: command,
            input: .object(["path": .string("/tmp/missing.txt")])
        )

        let outcome = HostActionRunner(
            executor: AppKitHostCommandExecutor(
                adapter: RecordingHostCommandAdapter(accepted: false)
            )
        ).invoke(action, using: registry)

        guard case .failed(let failure) = outcome.terminal else {
            return XCTFail("An unavailable resource must fail")
        }
        XCTAssertEqual(failure.category, .hostServiceFailed)
        XCTAssertTrue(failure.userMessage.contains("host_service_failed"))
    }

    func testMalformedKeyboardModifierNumberHasStableCatalogueFailureOutcome() throws {
        let command = CommandDeclaration(
            id: CommandID("fixture.keyboard_shortcut"),
            title: "Keyboard Shortcut",
            hostServiceID: "keyboard.press"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.fixture"),
            name: "Fixture",
            version: "1.0.0",
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        )
        let registry = PluginRegistry()
        try registry.register(package)
        let action = try ActionConfiguration(
            id: ActionID("bad-modifiers"),
            pluginID: manifest.id,
            command: command,
            input: .object([
                "key_code": .number(35),
                "modifiers": .number(.greatestFiniteMagnitude)
            ])
        )

        let outcome = HostActionRunner(
            executor: AppKitHostCommandExecutor(
                adapter: RecordingHostCommandAdapter(),
                systemPermissionCheck: { _ in true }
            )
        ).invoke(action, using: registry)

        guard case .failed(let failure) = outcome.terminal else {
            return XCTFail("Malformed modifiers must fail")
        }
        XCTAssertEqual(failure.category, .hostServiceFailed)
    }
}

private final class RecordingHostCommandAdapter: HostCommandAdapter {
    private let accepted: Bool
    private(set) var openedApplications: [String] = []
    private(set) var openedFiles: [String] = []
    private(set) var openedFolders: [String] = []
    private(set) var openedURLs: [String] = []
    private(set) var openedPathsInApps: [[String]] = []
    private(set) var keyboardShortcuts: [HostKeyboardShortcut] = []
    private(set) var services: [(String, String?)] = []
    private(set) var shortcuts: [(String, String?)] = []
    private(set) var copiedTexts: [String] = []
    private(set) var pasteCount = 0
    private(set) var cutCount = 0

    init(accepted: Bool = true) {
        self.accepted = accepted
    }

    func openApplication(_ value: String) -> Bool {
        openedApplications.append(value)
        return accepted
    }

    func openFile(_ path: String) -> Bool {
        openedFiles.append(path)
        return accepted
    }

    func openFolder(_ path: String) -> Bool {
        openedFolders.append(path)
        return accepted
    }

    func openPath(_ path: String, application: String) -> Bool {
        openedPathsInApps.append([path, application])
        return accepted
    }

    func openURL(_ url: URL) -> Bool {
        openedURLs.append(url.absoluteString)
        return accepted
    }

    func invokeKeyboardShortcut(_ shortcut: HostKeyboardShortcut) -> Bool {
        keyboardShortcuts.append(shortcut)
        return accepted
    }

    func invokeService(name: String, input: String?) -> Bool {
        services.append((name, input))
        return accepted
    }

    func invokeShortcut(name: String, input: String?) -> Bool {
        shortcuts.append((name, input))
        return accepted
    }

    func copyText(_ text: String) -> Bool {
        copiedTexts.append(text)
        return accepted
    }

    func pasteText() -> Bool {
        pasteCount += 1
        return accepted
    }

    func cutText() -> Bool {
        cutCount += 1
        return accepted
    }
}
