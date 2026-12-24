import AppKit
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class PluginSheetsTwinTests: XCTestCase {
    func testInstallation() throws {
        for scale: CGFloat in [1, 1.5] {
            for requested in [true, false] {
                let manifest = try PluginSheetFixtures.manifest(access: requested)
                let installation = PendingPluginInstallation(source: URL(fileURLWithPath: "/tmp/sheet.spinnetplugin"),
                    review: PluginInstallationReview(manifest: manifest, requestedAccess: manifest.capabilities,
                        prerequisites: requested ? [.init(kind: .externalApp(bundleID: "com.example.target", displayName: "Target App"),
                                                          commandIDs: manifest.commands.map(\.id), isSatisfied: false)] : []))
                try checkAppearance("Installation-\(requested)-\(scale)", scale: scale) {
                    PluginReviewSheetViewController(installation: installation, onCancel: {}, onInstall: { _ in }).view
                }
            }
        }
    }

    func testPluginSheet() throws {
        let draft = try PluginSheetFixtures.settings(includeURL: true)
        draft.set(.array([.object(["name": .string("Search"), "url": .string("https://example.com/search?q={query}")]),
                          .object(["name": .string("Second"), "url": .string("https://example.com/{query}")])]), for: "rows")
        draft.type("https://self.example.org", for: "endpoint")
        draft.settle("endpoint")
        let plain = try PluginSheetFixtures.manifest()
        let access = try PluginSheetFixtures.manifest(access: true)
        let connections = try PluginSheetFixtures.connections()
        let grants = PluginCapabilityGrantStore()
        grants.setDecision(.granted, for: access.id, pluginVersion: access.version, capability: .readSelectedText)
        grants.setDecision(.denied, for: access.id, pluginVersion: access.version, capability: .writeClipboard)
        let screenshots = ScreenshotSettingsModel(defaults: try PluginSheetFixtures.defaults())
        for scale: CGFloat in [1, 1.5] {
            let sheets: [(String, PluginManifest, PluginSettingsSheetViewController.Contents, Bool)] = [
                ("plain", plain, .init(), false),
                ("access", access, .init(usedSlots: "Slot 3"), true),
                ("settings", draft.manifest, .init(settings: draft), false),
                ("settings-access", draft.manifest, .init(settings: draft), true),
                ("connection", connections.manifest, .init(connections: { connections.model }), true),
                ("screenshot", plain, .init(screenshots: screenshots), false)
            ]
            for (name, manifest, contents, opensAccess) in sheets {
                let privacy = try PluginSheetFixtures.privacy([manifest], grants: grants)
                try checkAppearance("PluginSheet-\(name)-\(scale)", scale: scale) {
                    PluginSettingsSheetViewController(manifest: manifest, privacy: privacy, contents: contents,
                                                      opensAccess: opensAccess, onDone: {}).view
                }
            }
        }
    }

    func testRowSheetsAndCredentials() throws {
        for scale: CGFloat in [1, 1.5] {
            for new in [true, false] {
                let field = PluginSheetFixtures.listField(template: !new)
                let edit = ListRowEdit(field: field, key: "rows", index: 0,
                                       cells: new ? [:] : ["name": "Search", "url": "https://example.com/?q={query}"], isNew: new)
                try checkAppearance("PluginListRow-\(new)-\(scale)", scale: scale) {
                    PluginListRowSheetViewController(edit: edit, onSave: { _ in }, onCancel: {}).view
                }
            }
            for revealed in [false, true] {
                try checkAppearance("PluginCredential-\(revealed)-\(scale)", width: 285, scale: scale) {
                    CredentialFieldView(secret: "sample-key", placeholder: nil, isRevealed: revealed, onChange: { _ in })
                }
            }
        }
    }

    func testScreenshotAndConnectionRows() throws {
        let model = ScreenshotSettingsModel(defaults: try PluginSheetFixtures.defaults())
        model.saveFolder = "/tmp/absent-screenshot-folder"
        for scale: CGFloat in [1, 1.5] {
            for saving in [true, false] {
                model.afterCapture = saving ? .copyAndSave : .copyToClipboard
                try checkAppearance("ScreenshotRows-\(saving)-\(scale)", width: 552, scale: scale) {
                    ScreenshotSettingsRowsView(model: model)
                }
            }
            let statuses: [ExternalAppConnectionStatus] = [.ready, .notRunning, .notRunningUnchecked, .notInstalled,
                .permissionNeeded, .permissionDenied, .capabilityDenied, .ownerInvalid, .busy, .failed("Test error")]
            for (index, status) in statuses.enumerated() {
                try checkAppearance("AppConnection-\(index)-\(scale)", width: 524, scale: scale) {
                    let row = PluginConnectionRowView(name: "Spotify", connect: {})
                    row.update(status)
                    return row
                }
            }
        }
    }

    func testConfigurationEditors() throws {
        for scale: CGFloat in [1, 1.5] {
            for value in ["", "First line\nSecond line"] {
                let variant = value.isEmpty ? "empty" : "filled"
                let text = value.replacingOccurrences(of: "\n", with: " ")
                try checkAppearance("ConfigurationTextField-\(variant)-\(scale)", width: 285, scale: scale) {
                    ConfigurationTextFieldView(text: text, placeholder: "Type here", onChange: { _ in })
                }
                for focus in [false, true] {
                    try checkAppearance("ConfigurationEditor-\(variant)-\(focus)-\(scale)", width: 285, scale: scale) {
                        ConfigurationTextEditorView(text: value, placeholder: "Type here", tabMovesFocus: focus, onChange: { _ in })
                    }
                }
            }
            for (index, value) in ["", "/tmp", "/tmp/missing-field-folder"].enumerated() {
                try checkAppearance("ResourcePath-\(index)-\(scale)", width: 285, scale: scale) {
                    ResourcePathFieldView(kind: .folder, value: value, onChange: { _ in })
                }
            }
        }
    }
}

@MainActor
enum PluginSheetFixtures {
    static func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PluginSheets-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func defaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "PluginSheets-\(UUID())"))
    }

    static func listField(template: Bool = true) -> CommandConfigurationField {
        var columns = [ListFieldColumn(key: "name", kind: .text, title: "Name", placeholder: "A name")]
        if template { columns.append(.init(key: "url", kind: .urlTemplate, title: "Search URL")) }
        return .init(kind: .list, title: "Search Engines", key: "rows", columns: columns, maxRows: 3)
    }

    static func manifest(access: Bool = false, fields: [CommandConfigurationField] = [],
                         defaults: [String: JSONValue] = [:]) throws -> PluginManifest {
        let command = CommandDeclaration(id: CommandID("fixture.run"), title: "Run",
                                             execution: .javascript, isConfigurable: false, script: "run.js")
        let capabilities: [PluginCapability] = access ? [.readSelectedText, .writeClipboard, .contactHTTPS] : []
        let scopes = access ? [PluginCapabilityScope(capability: .contactHTTPS, commandIDs: [command.id],
            dataTypes: ["text"], includesExistingHostData: false, httpsHosts: ["api.example.com"], externalApps: [])] : []
        return try PluginManifest(id: PluginID("com.example.sheets"), name: "Fixture", version: "1.0.0",
                                  capabilities: capabilities, optionalCapabilities: access ? [.writeClipboard] : [],
                                  capabilityScopes: scopes, commands: [command], settingsFields: fields, defaultSettings: defaults)
    }

    static func settings(includeURL: Bool = false) throws -> PluginSettingsModel {
        let manifest = try manifest(access: true, fields: [
            .init(kind: .text, title: "Name", placeholder: "A name", key: "name"),
            .init(kind: .choice, title: "Language", choices: ["English", "French"], key: "choice", overridable: true),
            .init(kind: .toggle, title: "Enabled", key: "toggle"),
            .init(kind: .folder, title: "Folder", key: "folder"),
            .init(kind: .file, title: "File", key: "file"),
            .init(kind: .multilineText, title: "Instructions", placeholder: "Add instructions", key: "notes"),
            listField(),
            .init(kind: .orderedChoices, title: "Sources", choices: ["First", "Second", "Third"], key: "sources"),
            .init(kind: .httpsEndpoint, title: "Endpoint", key: "endpoint", group: "Network"),
            .init(kind: .credential, title: "Key", key: "credential", group: "Network")
        ] + (includeURL ? [.init(kind: .url, title: "Website", placeholder: "Web address", key: "website", group: "Network")] : []),
           defaults: ["choice": .string("English"), "toggle": .bool(true), "rows": .array([]),
                      "sources": .array([.string("Second"), .string("First")]), "credential": .string("main"),
                      "endpoint": .string("https://api.example.com")]
               .merging(includeURL ? ["website": .string("https://www.example.com/")] : [:]) { original, _ in original })
        let store = try PluginSettingsStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginSheets-\(UUID()).json"))
        let grants = PluginCapabilityGrantStore()
        return PluginSettingsModel(manifest: manifest, store: store, credentialStore: InMemoryPluginCredentialStore(),
            approveConsent: { try $0.approve(allowedHosts: $1, grantStore: grants) },
            consent: { HTTPSEndpointConsent(manifest: manifest, settings: $0, grantStore: grants) }, onSaved: {})
    }

    static func privacy(_ manifests: [PluginManifest], grants: PluginCapabilityGrantStore = .init()) throws -> PrivacyPermissionsModel {
        PrivacyPermissionsModel(grantStore: grants, manifests: { manifests }, accessibilityPermissionCheck: { true },
                                defaults: try defaults(), screenRecordingPermissionCheck: { true })
    }

    static func connections(status: @escaping () -> ExternalAppConnectionStatus = { .permissionNeeded })
        throws -> (manifest: PluginManifest, model: ExternalAppConnectionsModel) {
        let manifest = try PluginManifestLoader.decode(Data("""
        {"engines":{"spinnet":"^1.0.0"},"protocol_version":"1.0","id":"test.connection","name":"Connection","version":"1.0",
         "external_app_connections":[{"bundle_id":"com.spotify.client","command_ids":["control"]}],
        "app_scripts":[{"id":"control","file":"control.applescript","bundle_id":"com.spotify.client","command_ids":["control"]}],
         "capabilities":["control_external_app"],"optional_capabilities":["control_external_app"],
         "capability_scopes":[{"capability":"control_external_app","command_ids":["control"],"data_types":[],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[{"bundle_id":"com.spotify.client","name":"Spotify","scripting":true}]}],
         "preset":{"readiness":"ready_to_use","is_configurable":true,"default_primary_command_id":"control"},
         "commands":[{"id":"control","title":"Control","execution":"javascript","script":"control.js","is_configurable":false}]}
        """.utf8))
        let grants = PluginCapabilityGrantStore()
        grants.setDecision(.granted, for: manifest.id, pluginVersion: manifest.version, capability: .controlExternalApp,
                           scope: manifest.scope(for: .controlExternalApp))
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in true },
                                      externalAppConnectionStatus: { _ in status() })
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/connection"), manifest: manifest))
        return (manifest, ExternalAppConnectionsModel(pluginID: manifest.id, registry: registry, grants: grants,
                                                       service: HostExternalAppConnections()))
    }
}
