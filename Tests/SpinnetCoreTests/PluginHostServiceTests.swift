import XCTest
@testable import SpinnetCore

final class PluginHostServiceTests: XCTestCase {

    /// The Clipboard History window is a Host Surface: the user reads their
    /// own history in it and the Plugin learns nothing. Only reading it
    /// requires the Capability.
    func testPresentingClipboardHistoryNeedsNoConsentButReadingItDoes() throws {
        let manifest = try PluginManifestLoader.decode(Data("""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.history-peeker",
          "name": "History Peeker",
          "version": "1.0.0",
          "capabilities": ["read_clipboard_history"],
          "capability_scopes": [{
            "capability": "read_clipboard_history",
            "command_ids": ["peek"],
            "data_types": ["text"],
            "includes_existing_host_data": true,
            "https_hosts": [],
            "external_apps": []
          }],
          "preset": {
            "readiness": "ready_to_use",
            "is_configurable": false,
            "default_primary_command_id": "peek"
          },
          "commands": [{
            "id": "peek", "title": "Peek", "execution": "javascript",
            "is_configurable": false, "script": "peek.js"
          }]
        }
        """.utf8))
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/peeker"), manifest: manifest)
        let action = try ActionConfiguration(
            id: ActionID("peek"), pluginID: manifest.id,
            command: manifest.commands[0], input: .null
        )

        let grants = PluginCapabilityGrantStore()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))

        var presentations = 0
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in false },
            clipboard: .init(
                selectedTextProvider: { "" },
                clipboardWriter: { _ in },
                clipboardHistoryProvider: { types, offset in try store.query(dataTypes: types, offset: offset) },
                clipboardHistoryPresenter: { _, _ in presentations += 1 }
            )
        )
        func request(_ service: PluginHostService, _ input: JSONValue) -> PluginRuntimeHostServiceRequest {
            PluginRuntimeHostServiceRequest(
                invocationID: UUID().uuidString, actionID: action.id,
                requestID: UUID().uuidString, service: service, input: input
            )
        }

        XCTAssertEqual(
            try broker.execute(request: request(.presentClipboardHistory, .null), for: package, action: action),
            .null, "Presenting returns nothing to the Plugin"
        )
        XCTAssertEqual(presentations, 1)

        XCTAssertThrowsError(try broker.execute(request: request(.readClipboardHistory, .null), for: package, action: action)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .capabilityDenied(.readClipboardHistory))
        }
        grants.agree(to: manifest)
        XCTAssertNoThrow(
            try broker.execute(request: request(.readClipboardHistory, .null),
                               for: package, action: action)
        )
        // Presenting is its own service, not an option of the reading one.
        XCTAssertThrowsError(
            try broker.execute(request: request(.readClipboardHistory,
                                                .object(["present": .bool(true)])),
                               for: package, action: action)
        )
        XCTAssertEqual(presentations, 1)

        grants.removeConsent(for: manifest.id)
        XCTAssertThrowsError(try broker.execute(request: request(.readClipboardHistory, .null), for: package, action: action))
        XCTAssertEqual(try broker.execute(request: request(.presentClipboardHistory, .null), for: package, action: action), .null)
        XCTAssertEqual(presentations, 2)
    }

    /// `detect_language` looks only at text the Plugin already holds and
    /// decides on this Mac, so it needs no Capability and no System
    /// Permission. It answers a BCP 47 code, or null when it cannot tell.
    func testDetectLanguageNeedsNoCapabilityAndAnswersACodeOrNull() throws {
        let manifest = try PluginManifestLoader.decode(Data("""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.language",
          "name": "Language",
          "version": "1.0.0",
          "commands": [{
            "id": "detect", "title": "Detect", "execution": "javascript",
            "is_configurable": false, "script": "detect.js"
          }]
        }
        """.utf8))
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/language"), manifest: manifest)
        let action = try ActionConfiguration(id: ActionID("detect"), pluginID: manifest.id,
                                             command: manifest.commands[0], input: .null)
        var detected: [String] = []
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: PluginCapabilityGrantStore(),
            systemPermissionCheck: { _ in false },
            clipboard: .init(selectedTextProvider: { "" }, clipboardWriter: { _ in }),
            text: .init(
                languageDetector: { text in
                detected.append(text)
                return text.hasPrefix("Guten") ? "de" : nil
            }
            )
        )
        func detect(_ input: JSONValue, for action: ActionConfiguration = action) throws -> JSONValue {
            try broker.execute(request: PluginRuntimeHostServiceRequest(
                invocationID: "invocation", actionID: action.id, service: .detectLanguage, input: input
            ), for: package, action: action)
        }

        XCTAssertNil(PluginHostService.detectLanguage.requiredCapability)
        XCTAssertNil(PluginHostService.detectLanguage.requiredSystemPermission)
        XCTAssertEqual(try detect(.string("Guten Morgen")), .string("de"))
        XCTAssertEqual(try detect(.string("1234")), .null)
        XCTAssertEqual(detected, ["Guten Morgen", "1234"])

        XCTAssertThrowsError(try detect(.null)) {
            XCTAssertEqual(($0 as? PluginHostServiceError)?.runtimeFailureCategory, .hostServiceFailed)
        }
        // Needing no Capability does not make it callable for another
        // Plugin's Action.
        let foreign = try ActionConfiguration(id: ActionID("foreign"), pluginID: PluginID("com.example.other"),
                                              command: manifest.commands[0], input: .null)
        XCTAssertThrowsError(try detect(.string("Guten Morgen"), for: foreign))
        XCTAssertEqual(detected.count, 2)
    }

    func testConsentCoversOnlyDeclaredCapabilitiesAndCanBeRestored() throws {
        let manifest = try makePackage(pluginID: PluginID("com.example.fixture")).manifest
        let store = PluginCapabilityGrantStore()
        XCTAssertEqual(store.missing(in: manifest), manifest.capabilities)
        XCTAssertFalse(store.allows(.readSelectedText, in: manifest))
        store.agree(only: .readSelectedText, to: manifest)
        XCTAssertEqual(store.missing(in: manifest), [.writeClipboard])
        XCTAssertTrue(store.allows(.readSelectedText, for: manifest.commands[0].id, in: manifest))
        XCTAssertFalse(store.allows(.writeClipboard, in: manifest))

        store.agree(to: manifest)
        let saved = try XCTUnwrap(store.consent(for: manifest.id))
        XCTAssertEqual(saved, PluginConsent(to: manifest))
        XCTAssertEqual(store.missing(in: manifest), [])
        XCTAssertTrue(store.allows(.writeClipboard, in: manifest))
        XCTAssertFalse(store.allows(.contactHTTPS, in: manifest))
        store.removeConsent(for: manifest.id)
        XCTAssertEqual(store.missing(in: manifest), manifest.capabilities)
        store.restore(saved, for: manifest.id)
        XCTAssertEqual(store.allConsents, [saved])
        XCTAssertEqual(store.missing(in: manifest), [])
        store.restore(nil, for: manifest.id)
        XCTAssertNil(store.consent(for: manifest.id))
    }

    func testConsentsRoundTripWithPublicKeysAndSkipUnknownCapabilities() throws {
        let manifest = try NetworkPluginFixture.manifest()
        let store = PluginCapabilityGrantStore()
        store.agree(to: manifest)
        try store.addHTTPSHosts(["self.example.com"], for: manifest)
        let data = try JSONEncoder().encode(store.allConsents)
        var rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(Set(rows[0].keys), ["plugin_id", "capabilities", "added_https_hosts"])
        XCTAssertEqual(rows[0]["plugin_id"] as? String, manifest.id.rawValue)
        XCTAssertEqual(rows[0]["added_https_hosts"] as? [String], ["self.example.com"])
        let restored = try JSONDecoder().decode([PluginConsent].self, from: data)
        XCTAssertEqual(restored, store.allConsents)
        var capabilities = try XCTUnwrap(rows[0]["capabilities"] as? [[String: Any]])
        capabilities.insert(["capability": "future_capability"], at: 1)
        rows[0]["capabilities"] = capabilities
        let future = try JSONSerialization.data(withJSONObject: rows)
        XCTAssertEqual(try JSONDecoder().decode([PluginConsent].self, from: future), restored)
    }

    func testConsentFollowsThePluginAcrossVersionsOnlyWithinItsReach() throws {
        let id = PluginID("com.example.fixture")
        let original = try makePackage(pluginID: id).manifest
        let next = try PluginManifest(id: id, name: original.name, version: "2.0.0",
                                      capabilities: original.capabilities, commands: original.commands)
        let store = PluginCapabilityGrantStore()
        store.agree(to: original)
        XCTAssertEqual(store.missing(in: next), [])
        XCTAssertTrue(store.allows(.readSelectedText, in: next))
        XCTAssertEqual(store.missing(in: try makePackage(pluginID: PluginID("com.example.other")).manifest),
                       original.capabilities)
    }

    func testCapabilityCheckedBrokerUsesCurrentGrantAndSystemPermissionAtRequestTime() throws {
        let pluginID = PluginID("com.example.fixture")
        let package = try makePackage(pluginID: pluginID)
        let action = try ActionConfiguration(
            id: ActionID("action-1"),
            pluginID: pluginID,
            command: package.manifest.commands[0],
            input: .null
        )
        let store = PluginCapabilityGrantStore()
        store.agree(to: package.manifest)
        var accessibilityGranted = true
        var clipboardValue: String?
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: store,
            systemPermissionCheck: { _ in accessibilityGranted },
            clipboard: .init(selectedTextProvider: { "selected text" }, clipboardWriter: { clipboardValue = $0 })
        )

        let readRequest = PluginRuntimeHostServiceRequest(
            invocationID: "invocation-1",
            actionID: action.id,
            requestID: "request-1",
            service: .readSelectedText,
            input: .null
        )
        XCTAssertEqual(
            try broker.execute(request: readRequest, for: package, action: action),
            .string("selected text")
        )

        let writeRequest = PluginRuntimeHostServiceRequest(
            invocationID: "invocation-1",
            actionID: action.id,
            requestID: "request-2",
            service: .writeClipboard,
            input: .string("transformed")
        )
        _ = try broker.execute(request: writeRequest, for: package, action: action)
        XCTAssertEqual(clipboardValue, "transformed")

        store.removeConsent(for: pluginID)
        XCTAssertThrowsError(
            try broker.execute(request: writeRequest, for: package, action: action)
        ) { error in
            XCTAssertEqual(error as? PluginHostServiceError, .capabilityDenied(.writeClipboard))
        }

        store.agree(to: package.manifest)
        accessibilityGranted = false
        XCTAssertThrowsError(
            try broker.execute(request: readRequest, for: package, action: action)
        ) { error in
            XCTAssertEqual(
                error as? PluginHostServiceError,
                .systemPermissionDenied(.accessibility)
            )
        }
    }

    func testSelectedTextNeverReadsTheCurrentClipboard() throws {
        let manifest = try PluginManifestLoader.decode(Data("""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"},
          "id": "com.example.selection-reader",
          "name": "Selection Reader",
          "version": "1.0.0",
          "capabilities": ["read_selected_text", "read_current_clipboard"],
          "capability_scopes": [{
            "capability": "read_current_clipboard",
            "command_ids": ["selection.read"],
            "data_types": ["text"],
            "includes_existing_host_data": false,
            "https_hosts": [],
            "external_apps": []
          }],
          "commands": [{
            "id": "selection.read", "title": "Read Selection", "execution": "javascript",
            "is_configurable": false, "script": "selection.js"
          }]
        }
        """.utf8))
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/selection-reader"), manifest: manifest)
        let action = try ActionConfiguration(
            id: ActionID("selection.read"), pluginID: manifest.id,
            command: manifest.commands[0], input: .null
        )
        let grants = PluginCapabilityGrantStore()
        grants.agree(only: .readSelectedText, to: manifest)
        var clipboardReads = 0
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in true },
            clipboard: .init(
                selectedTextProvider: { "AX selection" },
                clipboardWriter: { _ in },
                currentClipboardProvider: {
                clipboardReads += 1
                return .init(text: "current clipboard text", type: .text)
            }
            )
        )
        func request(_ service: PluginHostService) -> PluginRuntimeHostServiceRequest {
            PluginRuntimeHostServiceRequest(
                invocationID: "invocation-1", actionID: action.id,
                requestID: UUID().uuidString, service: service, input: .null
            )
        }

        XCTAssertEqual(try broker.execute(request: request(.readSelectedText), for: package, action: action), .string("AX selection"))
        XCTAssertEqual(clipboardReads, 0)
        XCTAssertThrowsError(try broker.execute(request: request(.readCurrentClipboard), for: package, action: action)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .capabilityDenied(.readCurrentClipboard))
        }
        XCTAssertEqual(clipboardReads, 0)

        grants.agree(to: manifest)
        XCTAssertEqual(try broker.execute(request: request(.readCurrentClipboard), for: package, action: action),
                       .object(["text": .string("current clipboard text"), "type": .string("text")]))
        XCTAssertEqual(clipboardReads, 1)
        XCTAssertEqual(try broker.execute(request: request(.readSelectedText), for: package, action: action),
                       .string("AX selection"))
        XCTAssertEqual(clipboardReads, 1)
    }

    func testBestEffortSelectedTextReadReturnsNullOnlyForAnUnreadableSelection() throws {
        let command = CommandDeclaration(
            id: CommandID("selection.read"), title: "Read Selection",
            execution: .javascript, script: "selection.js"
        )
        let manifest = try PluginManifest(
            id: PluginID("com.example.selection-reader"), name: "Selection Reader", version: "1.0.0",
            capabilities: [.readSelectedText], commands: [command]
        )
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/selection-reader"), manifest: manifest)
        let action = try ActionConfiguration(id: ActionID("selection.read"), pluginID: manifest.id,
                                             command: command, input: .null)
        let grants = PluginCapabilityGrantStore()
        var accessibilityGranted = true
        var selection: () throws -> String = { "Selected" }
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in accessibilityGranted },
            clipboard: .init(selectedTextProvider: { try selection() }, clipboardWriter: { _ in })
        )
        func read(_ input: JSONValue) throws -> JSONValue {
            try broker.execute(
                request: PluginRuntimeHostServiceRequest(invocationID: "invocation-1", actionID: action.id,
                                                         service: .readSelectedText, input: input),
                for: package, action: action
            )
        }
        let bestEffort: JSONValue = .object(["best_effort": .bool(true)])

        // Refusals are never softened into "unreadable".
        XCTAssertThrowsError(try read(bestEffort)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .capabilityDenied(.readSelectedText))
        }
        grants.agree(to: manifest)
        accessibilityGranted = false
        XCTAssertThrowsError(try read(bestEffort)) {
            XCTAssertEqual($0 as? PluginHostServiceError, .systemPermissionDenied(.accessibility))
        }
        accessibilityGranted = true

        XCTAssertEqual(try read(bestEffort), .string("Selected"))
        selection = { "" }
        XCTAssertEqual(try read(bestEffort), .string(""), "Nothing selected is still a successful read")
        selection = { throw PluginHostServiceError.failed("No readable selection") }
        XCTAssertEqual(try read(bestEffort), .null)
        XCTAssertThrowsError(try read(.null), "Without best_effort an unreadable selection still fails")
        XCTAssertThrowsError(try read(.object(["best_effort": .bool(false)]))) {
            XCTAssertEqual($0 as? PluginHostServiceError,
                           .invalidInput("read_selected_text expects null or {\"best_effort\": true}"))
        }
    }

    func testBrokerRejectsAServiceThePluginDidNotDeclare() throws {
        let pluginID = PluginID("com.example.fixture")
        let command = CommandDeclaration(
            id: CommandID("fixture.transform"),
            title: "Transform",
            execution: .javascript,
            script: "transform.js"
        )
        let manifest = try PluginManifest(
            id: pluginID,
            name: "Fixture",
            version: "1.0.0",
            capabilities: [.readSelectedText],
            commands: [command]
        )
        let package = PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: manifest
        )
        let action = try ActionConfiguration(
            id: ActionID("action-1"),
            pluginID: pluginID,
            command: command,
            input: .null
        )
        let store = PluginCapabilityGrantStore()
        store.agree(to: package.manifest)
        let broker = CapabilityCheckedHostServiceBroker(
            grantStore: store,
            systemPermissionCheck: { _ in true },
            clipboard: .init(selectedTextProvider: { "selected text" }, clipboardWriter: { _ in })
        )
        let request = PluginRuntimeHostServiceRequest(
            invocationID: "invocation-1",
            actionID: action.id,
            requestID: "request-1",
            service: .writeClipboard,
            input: .string("transformed")
        )

        XCTAssertThrowsError(
            try broker.execute(request: request, for: package, action: action)
        ) { error in
            XCTAssertEqual(error as? PluginHostServiceError, .capabilityDenied(.writeClipboard))
        }
    }

    private func makePackage(pluginID: PluginID) throws -> PluginPackage {
        let command = CommandDeclaration(
            id: CommandID("fixture.transform"),
            title: "Transform",
            execution: .javascript,
            script: "transform.js"
        )
        return PluginPackage(
            rootURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"),
            manifest: try PluginManifest(
                id: pluginID,
                name: "Fixture",
                version: "1.0.0",
                capabilities: [.readSelectedText, .writeClipboard],
                commands: [command]
            )
        )
    }
}
