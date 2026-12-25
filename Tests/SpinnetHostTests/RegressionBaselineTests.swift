import SpinnetTestSupport
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// The regression baseline for six official Plugins (#48). The fixtures in
/// `Tests/RegressionBaseline` are user data in the formats the Host writes;
/// they go through the steps a launch takes and must come out as they went
/// in, and the checklist beside them must name every Command and Plugin
/// Setting the Plugins declare.
final class RegressionBaselineTests: XCTestCase {
    private static let repository = TestRepository.root
    private static let baseline = repository.appendingPathComponent("Tests/RegressionBaseline")
    private static let pluginIDs = Set([
        "com.spinnet.translator", "com.spinnet.smart-jump", "com.spinnet.window-position",
        "com.spinnet.clipboard-history", "com.spinnet.bob", "com.spinnet.shottr"
    ].map { PluginID($0) })
    private static let addedPluginIDs = Set([
        "com.spinnet.probe.current-app", "com.spinnet.coffee", "com.spinnet.external.spotify",
        "com.spinnet.system-monitor", "com.spinnet.homebrew", "com.spinnet.finder",
        "com.spinnet.google-chrome", "com.spinnet.safari", "com.spinnet.music",
        "com.spinnet.go-to-directory"
    ].map { PluginID($0) })

    private var directory: URL!
    private var defaultsSuite: String!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RegressionBaselineTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["configuration.json", "PluginSettings.json", "capability-grants.json"] {
            try FileManager.default.copyItem(at: Self.baseline.appendingPathComponent(name),
                                             to: directory.appendingPathComponent(name))
        }
        defaultsSuite = "RegressionBaselineTests-\(UUID().uuidString)"
    }

    override func tearDownWithError() throws {
        UserDefaults().removePersistentDomain(forName: defaultsSuite)
        try FileManager.default.removeItem(at: directory)
    }

    // MARK: Fixtures

    /// The only changes a launch makes: Shottr's Commands open Deep Link
    /// Templates now instead of running a script (W8, #55), so its Actions
    /// move onto them, keeping their IDs and inputs; and Smart Jump's engines,
    /// saved as text before the `list` kind (W6, #53), are written as rows.
    func testConfigurationLoadsThroughTheLaunchStepsWithOnlyShottrAndSmartJumpMoved() throws {
        let grants = PluginCapabilityGrantStore()
        let registry = try registry(grantStore: grants)
        let settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        let settingsBefore = Dictionary(uniqueKeysWithValues: registry.manifests().map {
            ($0.id, settings.values(for: $0.id))
        })
        let store = HostConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json"))
        let stored = try XCTUnwrap(store.load())

        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsSuite))
        let migrated = try StoredDataMigration.migrate(stored, registry: registry, pluginSettings: settings,
                                                       defaults: defaults)

        let expected = stored
        XCTAssertEqual(migrated, expected, "a launch would rewrite the configuration")
        XCTAssertEqual(migrated.actions.filter { $0.pluginID == PluginID("com.spinnet.shottr") }.count, 8)
        for manifest in registry.manifests() {
            let before = try XCTUnwrap(settingsBefore[manifest.id])
            let rows = manifest.listSettingsAsRows(before)
            XCTAssertEqual(rows != nil, manifest.id == PluginID("com.spinnet.smart-jump"), manifest.id.rawValue)
            XCTAssertEqual(settings.values(for: manifest.id), rows ?? before,
                           "a launch would rewrite \(manifest.name)'s Plugin Settings")
        }
        XCTAssertTrue(defaults.persistentDomain(forName: defaultsSuite)?.isEmpty ?? true,
                      "a launch would seed Screenshot Plugin Settings")
        XCTAssertEqual(try StoredDataMigration.migrate(migrated, registry: registry, pluginSettings: settings,
                                                       defaults: defaults), migrated, "a second launch changes nothing")

        try store.save(migrated)
        XCTAssertEqual(try store.load(), expected)
    }

    /// `TranslatorVersion1/` holds the baseline's Translator Menu Item and
    /// Plugin Settings as Translator 1 wrote them. The launch steps apply the
    /// Translator manifest's `migrations` and must turn them into exactly the
    /// baseline's Translator Actions, and a second launch must change nothing.
    func testTranslatorVersionOneDataMigratesToTheBaselineAndStaysThere() throws {
        let version1 = Self.baseline.appendingPathComponent("TranslatorVersion1")
        for name in ["configuration.json", "PluginSettings.json"] {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            try FileManager.default.copyItem(at: version1.appendingPathComponent(name),
                                             to: directory.appendingPathComponent(name))
        }
        let translator = PluginID("com.spinnet.translator")
        let registry = try registry(grantStore: PluginCapabilityGrantStore())
        let settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        let stored = try XCTUnwrap(HostConfigurationStore(
            fileURL: directory.appendingPathComponent("configuration.json")
        ).load())
        let baseline = try XCTUnwrap(HostConfigurationStore(
            fileURL: Self.baseline.appendingPathComponent("configuration.json")
        ).load())
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsSuite))

        let migrated = try StoredDataMigration.migrate(stored, registry: registry, pluginSettings: settings,
                                                       defaults: defaults)

        XCTAssertEqual(migrated.actions, baseline.actions.filter { $0.pluginID == translator })
        XCTAssertEqual(migrated.menu, stored.menu, "Slots, aliases and Alternate Actions are kept")
        XCTAssertEqual(settings.values(for: translator), [
            "deepl_credential": .string("deepl"), "deepl_endpoint": .string("https://api.deepl.com"),
            "formality": .string("prefer_less"), "target_language": .string("ZH-HANS")
        ], "Version 1's DeepL endpoint and key reference carry over, and the target language stays in Plugin Settings")
        for action in migrated.actions {
            let expected: ActionAvailability
            switch action.pluginID.rawValue {
            case "com.spinnet.bob", "com.spinnet.smart-jump", "com.spinnet.translator": expected = .unavailable(.capabilityDenied)
            case "com.spinnet.shottr": expected = .unavailable(.commandChanged)
            default: expected = .available
            }
            XCTAssertEqual(registry.availability(for: action), expected, action.commandID.rawValue)
        }

        let settingsAfterOneLaunch = try Data(contentsOf: settings.fileURL)
        XCTAssertEqual(try StoredDataMigration.migrate(migrated, registry: registry, pluginSettings: settings,
                                                       defaults: defaults), migrated)
        XCTAssertEqual(try Data(contentsOf: settings.fileURL), settingsAfterOneLaunch)
    }

    func testConfigurationHoldsEveryCommandAndOnlyAgreedPluginsAreAvailable() throws {
        let grants = PluginCapabilityGrantStore()
        let settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        let accounts = try keychainAccounts()
        let registry = try registry(grantStore: grants, pluginSettingsComplete: { manifest in
            manifest.missingSettings(in: manifest.resolvedSettings(stored: settings.values(for: manifest.id)), hasSecret: {
                accounts.contains(KeychainPluginCredentialStore.account(for: manifest.id, reference: $0))
            }).isEmpty
        })
        // As a launch does: decisions line up with the Plugins, then the
        // stored Actions are brought up to date.
        let configuration = try StoredDataMigration.migrate(
            XCTUnwrap(HostConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json")).load()),
            registry: registry, pluginSettings: settings, defaults: XCTUnwrap(UserDefaults(suiteName: defaultsSuite))
        )

        let declared = Set(historicalManifests(in: registry).flatMap { manifest in
            manifest.commands.map { "\(manifest.id.rawValue) \($0.id.rawValue)" }
        })
        XCTAssertEqual(Set(configuration.actions.map { "\($0.pluginID.rawValue) \($0.commandID.rawValue)" }), declared)
        for action in configuration.actions {
            let expected: ActionAvailability
            switch action.pluginID.rawValue {
            case "com.spinnet.bob", "com.spinnet.smart-jump", "com.spinnet.translator": expected = .unavailable(.capabilityDenied)
            case "com.spinnet.shottr": expected = .unavailable(.commandChanged)
            default: expected = .available
            }
            XCTAssertEqual(registry.availability(for: action), expected, action.commandID.rawValue)
        }
    }

    func testPluginSettingsAreAllInUseAndWriteBackUnchanged() throws {
        let registry = try registry()
        let settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        for manifest in historicalManifests(in: registry) where manifest.hasSettings {
            let stored = settings.values(for: manifest.id)
            // A stored value a field no longer accepts would be silently
            // replaced by its default. A `list` saved as text before that
            // kind existed migrates to its rows first (#53).
            var expected = stored
            for field in manifest.settingsFields where field.kind == .list {
                guard let key = field.key, case .string(let text)? = stored[key] else { continue }
                expected[key] = try XCTUnwrap(field.listRows(fromText: text), "\(manifest.name) \(key) does not migrate")
            }
            XCTAssertEqual(manifest.resolvedSettings(stored: manifest.listSettingsAsRows(stored) ?? stored), expected,
                           manifest.id.rawValue)
            try settings.setValues(stored, for: manifest.id)
        }
        try assertSameJSON(settings.fileURL, "PluginSettings.json")
    }

    /// Smart Jump's engines were stored as text before the `list` kind (#53).
    /// They migrate to rows in their order, so the first is still the default.
    func testStoredSearchEnginesLoadInTheirOrder() throws {
        let registry = try registry()
        let settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        let smartJump = try XCTUnwrap(registry.package(for: PluginID("com.spinnet.smart-jump"))?.manifest)
        let stored = settings.values(for: smartJump.id)
        let values = smartJump.resolvedSettings(stored: smartJump.listSettingsAsRows(stored) ?? stored)
        func engine(_ name: String, _ url: String) -> JSONValue { .object(["name": .string(name), "url": .string(url)]) }
        XCTAssertEqual(values["search_engines"], .array([
            engine("DuckDuckGo", "https://duckduckgo.com/?q={query}"),
            engine("Google", "https://www.google.com/search?q={query}"),
            engine("Scholar", "https://scholar.google.com/scholar?q={query}")
        ]))
    }

    func testBaselineConsentIsMigratedOnceAndTheOldFileStaysByteForByte() throws {
        let files = HostPluginFiles(dataDirectory: directory)
        let legacy = try Data(contentsOf: Self.baseline.appendingPathComponent("capability-grants.json"))
        let grants = PluginCapabilityGrantStore()
        let registry = try registry(grantStore: grants)
        XCTAssertEqual(try Data(contentsOf: files.capabilityDecisionsFile), legacy)
        XCTAssertEqual(Set(grants.allConsents.filter { !$0.grants.isEmpty }.map(\.pluginID)), [
            PluginID("com.spinnet.builtin.copy-selected-text"), PluginID("com.spinnet.builtin.screenshot"),
            PluginID("com.spinnet.clipboard-history"), PluginID("com.spinnet.window-position")
        ])
        for manifest in registry.manifests() where Self.addedPluginIDs.contains(manifest.id) {
            XCTAssertNil(grants.consent(for: manifest.id))
        }
        for id in ["com.spinnet.bob", "com.spinnet.smart-jump", "com.spinnet.translator", "com.spinnet.shottr"] {
            let manifest = try XCTUnwrap(registry.package(for: PluginID(id))?.manifest)
            XCTAssertEqual(grants.missing(in: manifest), manifest.capabilities, id)
        }
        let saved = try JSONDecoder().decode([PluginConsent].self, from: Data(contentsOf: files.consentsFile))
        XCTAssertEqual(saved, grants.allConsents)
        let copy = PluginID("com.spinnet.builtin.copy-selected-text")
        grants.removeConsent(for: copy)
        try files.saveConsents(grants.allConsents)
        let restored = PluginCapabilityGrantStore()
        _ = try self.registry(grantStore: restored)
        XCTAssertNil(restored.consent(for: copy))
        XCTAssertEqual(restored.allConsents, grants.allConsents)
        XCTAssertEqual(try Data(contentsOf: files.capabilityDecisionsFile), legacy)
    }

    func testAnUndecidedCapabilityLeavesThePluginWaitingButKeepsTheUsersAddedHosts() throws {
        let files = HostPluginFiles(dataDirectory: directory)
        let data = try Data(contentsOf: files.capabilityDecisionsFile)
        let translator = PluginID("com.spinnet.translator")
        let consents = try StoredDataMigration.consents(fromDecisions: data) { $0 == translator ? "2.1.0" : nil }
        let grants = PluginCapabilityGrantStore(consents: consents)
        let manifest = try OfficialPluginFixtures.named("Translator").manifest
        XCTAssertEqual(grants.missing(in: manifest), manifest.capabilities)
        XCTAssertEqual(grants.addedHTTPSHosts(for: manifest), ["llm.example.org"])
        grants.agree(to: manifest)
        XCTAssertEqual(grants.addedHTTPSHosts(for: manifest), ["llm.example.org"])

        let refused = try StoredDataMigration.consents(fromDecisions: Data("""
        [{"pluginID":"example.app","pluginVersion":"1","capability":"contact_https","decision":"denied",
          "scope":{"capability":"contact_https","command_ids":["run"],"data_types":[],"includes_existing_host_data":false,
          "https_hosts":["api.example.org"],"consented_https_hosts":["self.example.org"],"external_apps":[]}}]
        """.utf8)) { _ in "1" }
        XCTAssertEqual(refused, [PluginConsent(pluginID: PluginID("example.app"))], "Refusing to contact anything refuses these too")
    }

    func testOnlyInstalledVersionsCountAndLinksAndAddedHostsSurviveMigration() throws {
        let data = Data("""
        [
          {"pluginID":"example.app","pluginVersion":"1","capability":"read_selected_text","decision":"denied"},
          {"pluginID":"example.app","pluginVersion":"2","capability":"control_external_app","decision":"granted",
           "scope":{"capability":"control_external_app","command_ids":["run"],"data_types":[],
           "includes_existing_host_data":false,"https_hosts":[],"external_apps":[{"bundle_id":"example.notes",
           "name":"Notes","scripting":true,"deep_link_templates":[{"id":"new","url":"notes://new"}]}]}},
          {"pluginID":"example.app","pluginVersion":"2","capability":"contact_https","decision":"granted",
           "scope":{"capability":"contact_https","command_ids":["run"],"data_types":[],"includes_existing_host_data":false,
           "https_hosts":["api.example.org"],"consented_https_hosts":["self.example.org"],"external_apps":[]}},
          {"pluginID":"example.gone","pluginVersion":"2","capability":"write_clipboard","decision":"granted"}
        ]
        """.utf8)
        let consents = try StoredDataMigration.consents(fromDecisions: data) { $0 == PluginID("example.app") ? "2" : nil }
        XCTAssertEqual(consents.map(\.pluginID), [PluginID("example.app")])
        let consent = try XCTUnwrap(consents.first)
        XCTAssertEqual(consent.addedHTTPSHosts, ["self.example.org"])
        XCTAssertEqual(Set(consent.grants.map(\.capability)), [.controlExternalApp, .openAppLinks, .contactHTTPS])
        let script = try XCTUnwrap(consent.grants.first { $0.capability == .controlExternalApp }?.scope?.externalApps.first)
        let links = try XCTUnwrap(consent.grants.first { $0.capability == .openAppLinks }?.scope?.externalApps.first)
        XCTAssertTrue(script.scripting)
        XCTAssertTrue(script.deepLinkTemplates.isEmpty)
        XCTAssertFalse(links.scripting)
        XCTAssertEqual(links.deepLinkTemplates.map(\.url), ["notes://new"])
    }

    func testUnreadableConsentFilesLeaveBothFilesAndTheStoreUntouched() throws {
        let files = HostPluginFiles(dataDirectory: directory)
        let registry = try registry()
        let existing = PluginConsent(pluginID: PluginID("example.existing"), grants: [.init(.writeClipboard)])
        let grants = PluginCapabilityGrantStore(consents: [existing])
        let broken = Data("not JSON".utf8)
        let legacy = try Data(contentsOf: files.capabilityDecisionsFile)
        try broken.write(to: files.consentsFile)
        XCTAssertThrowsError(try files.restoreConsents(into: grants, for: registry))
        XCTAssertEqual(grants.allConsents, [existing])
        XCTAssertEqual(try Data(contentsOf: files.consentsFile), broken)
        XCTAssertEqual(try Data(contentsOf: files.capabilityDecisionsFile), legacy)

        try FileManager.default.removeItem(at: files.consentsFile)
        try broken.write(to: files.capabilityDecisionsFile)
        XCTAssertThrowsError(try files.restoreConsents(into: grants, for: registry))
        XCTAssertEqual(grants.allConsents, [existing])
        XCTAssertEqual(try Data(contentsOf: files.capabilityDecisionsFile), broken)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.consentsFile.path))
    }

    func testCredentialReferencesNameTheRecordedKeychainItems() throws {
        let registry = try registry()
        let settings = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        let recorded = try JSONDecoder().decode(KeychainItems.self, from: Data(
            contentsOf: Self.baseline.appendingPathComponent("keychain-items.json")
        ))
        var accounts: [String] = []
        for manifest in historicalManifests(in: registry) {
            let values = manifest.resolvedSettings(stored: settings.values(for: manifest.id))
            for field in manifest.settingsFields where field.kind == .credential {
                guard let key = field.key, case .string(let reference)? = values[key] else { continue }
                accounts.append(KeychainPluginCredentialStore.account(for: manifest.id, reference: reference))
            }
        }
        // Recorded under the betas' service; each build identity now keeps its own
        // items under the same name, and accounts are unchanged.
        XCTAssertEqual(recorded.service, "com.vulpsecula.Spinnet.plugin-credential")
        XCTAssertEqual(KeychainPluginCredentialStore.defaultService,
                       SpinnetBuildIdentity.current.keychainService("plugin-credential"))
        XCTAssertEqual(accounts.sorted(), recorded.accounts.sorted())
    }

    // MARK: Checklist

    func testChecklistNamesEveryCommandAndPluginSetting() throws {
        let additions = ["CurrentApp", "KeepAwake", "Spotify", "SystemMonitor", "Homebrew", "AppScripts"]
        let checklistFiles = ["checklist.md"] + additions.map { "\($0)/checklist.md" }
        let checklist = try checklistFiles.map {
            try String(contentsOf: Self.baseline.appendingPathComponent($0), encoding: .utf8)
        }.joined(separator: "\n")
        let coveredIDs = Self.pluginIDs.union(Self.addedPluginIDs)
        let manifests = try registry().manifests().filter { coveredIDs.contains($0.id) }
        XCTAssertEqual(Set(manifests.map(\.id)), coveredIDs)
        for manifest in manifests {
            for command in manifest.commands {
                XCTAssertTrue(checklist.contains("`\(command.id.rawValue)`"), "checklist misses \(command.id.rawValue)")
            }
            for key in manifest.settingsFields.compactMap(\.key) {
                XCTAssertTrue(checklist.contains("`\(key)`"), "checklist misses \(manifest.name) setting \(key)")
            }
        }
    }

    // MARK: Helpers

    private struct KeychainItems: Decodable {
        let service: String
        let accounts: [String]
    }

    private func keychainAccounts() throws -> Set<String> {
        Set(try JSONDecoder().decode(KeychainItems.self, from: Data(
            contentsOf: Self.baseline.appendingPathComponent("keychain-items.json")
        )).accounts)
    }

    /// What a launch registers once the user has installed every official
    /// Plugin fixture.
    private func registry(
        grantStore: PluginCapabilityGrantStore? = nil,
        pluginSettingsComplete: @escaping (PluginManifest) -> Bool = { _ in true }
    ) throws -> PluginRegistry {
        let registry = PluginRegistry(grantStore: grantStore, externalAppExists: { _ in true },
                                      pluginSettingsComplete: pluginSettingsComplete)
        for package in try OfficialPluginFixtures.all() {
            try registry.register(package)
        }
        if let grantStore {
            let files = HostPluginFiles(dataDirectory: directory)
            try files.restoreConsents(into: grantStore, for: registry)
            try files.saveConsents(grantStore.allConsents)
        }
        return registry
    }

    /// `stored` with each Shottr Action rebuilt from its registered Command,
    /// written out here rather than taken from the migration under test.
    private func shottrActionsMovedOntoTemplates(_ stored: HostConfiguration,
                                                 registry: PluginRegistry) throws -> HostConfiguration {
        try HostConfiguration(actions: stored.actions.map { action in
            guard action.pluginID == PluginID("com.spinnet.shottr") else { return action }
            let command = try XCTUnwrap(registry.command(for: action.pluginID, commandID: action.commandID))
            XCTAssertNil(command.hostCommand)
            XCTAssertEqual(command.hostServiceID, HostServiceCatalogue.deepLinkOperation)
            return try ActionConfiguration(id: action.id, pluginID: action.pluginID, command: command, input: action.input)
        }, menu: stored.menu)
    }

    private func historicalManifests(in registry: PluginRegistry) -> [PluginManifest] {
        registry.manifests().filter { Self.pluginIDs.contains($0.id) }
    }

    /// Compares as JSON, so the fixture may be laid out for reading while the
    /// Host writes its own layout.
    private func assertSameJSON(_ written: URL, _ fixture: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let actual = try JSONSerialization.jsonObject(with: Data(contentsOf: written), options: [.fragmentsAllowed])
        let expected = try JSONSerialization.jsonObject(
            with: Data(contentsOf: Self.baseline.appendingPathComponent(fixture)), options: [.fragmentsAllowed]
        )
        XCTAssertEqual(actual as? NSObject, expected as? NSObject, "\(fixture) did not write back unchanged",
                       file: file, line: line)
    }
}
