import SpinnetTestSupport
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// The settings of a Plugin's sheet, which every Menu Item from the Plugin
/// shares. Each change is checked and stored at once, a typed secret goes to
/// the credential store, an address on a host the Plugin did not declare
/// waits until the user allows the host, and Undo takes any of it back.
final class PluginSettingsModelTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("PluginSettings-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func manifest() throws -> PluginManifest {
        try PluginManifestLoader.decode(Data("""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"}, "id": "com.example.remote", "name": "Remote", "version": "1.0.0",
          "capabilities": ["contact_https"],
          "capability_scopes": [{"capability": "contact_https", "command_ids": ["remote.run"], "data_types": ["text"],
                                 "includes_existing_host_data": false, "https_hosts": ["api.example.com"], "external_apps": []}],
          "settings_fields": [
            {"key": "endpoint", "kind": "https_endpoint", "title": "Endpoint"},
            {"key": "credential", "kind": "credential", "title": "API Key"},
            {"key": "target", "kind": "choice", "title": "Translate Into", "choices": ["DE", "FR"], "overridable": true}],
          "default_settings": {"endpoint": "https://api.example.com", "credential": "main", "target": "DE"},
          "preset": {"readiness": "ready_to_use", "is_configurable": true, "default_primary_command_id": "remote.run",
                     "default_inputs": {"remote.run": {}}},
          "commands": [{"id": "remote.run", "title": "Run", "execution": "javascript", "is_configurable": true, "script": "run.js"}]
        }
        """.utf8))
    }

    private struct Fixture {
        let model: PluginSettingsModel
        let store: PluginSettingsStore
        let credentials: InMemoryPluginCredentialStore
        let grants: PluginCapabilityGrantStore
        let saves: () -> Int
    }

    private func makeModel(credentials: InMemoryPluginCredentialStore = InMemoryPluginCredentialStore()) throws -> Fixture {
        let manifest = try manifest()
        let store = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        let grants = PluginCapabilityGrantStore()
        var saves = 0
        let model = PluginSettingsModel(
            manifest: manifest, store: store, credentialStore: credentials,
            approveConsent: { consent, allowed in try consent.approve(allowedHosts: allowed, grantStore: grants) },
            forgetConsent: { hosts in
                guard let scope = manifest.scope(for: .contactHTTPS) else { return }
                let kept = grants.consentedHTTPSHosts(for: manifest.id, pluginVersion: manifest.version, declaredScope: scope)
                grants.setConsentedHTTPSHosts(kept.filter { !hosts.contains($0) }, for: manifest.id,
                                              pluginVersion: manifest.version, declaredScope: scope)
            },
            consent: { HTTPSEndpointConsent(manifest: manifest, settings: $0, grantStore: grants) },
            onSaved: { saves += 1 }
        )
        return Fixture(model: model, store: store, credentials: credentials, grants: grants, saves: { saves })
    }

    private let remote = PluginID("com.example.remote")

    func testTheSheetStartsFromTheDefaultsAndNamesWhatIsMissing() throws {
        let model = try makeModel().model
        XCTAssertEqual(model.values, ["endpoint": .string("https://api.example.com"), "credential": .string("main"),
                                      "target": .string("DE")])
        XCTAssertEqual(model.missingFields.map(\.key), ["credential"])
        model.typeSecret("s3cret", for: "main")
        XCTAssertEqual(model.missingFields.map(\.key), [], "a typed secret counts")
    }

    func testAChoiceIsStoredAtOnceAndASecretOnceItsTypingEnds() throws {
        let fixture = try makeModel()
        fixture.model.set(.string("FR"), for: "target")
        XCTAssertEqual(fixture.store.values(for: remote), ["target": .string("FR")], "only what the user changed is stored")
        XCTAssertEqual(fixture.saves(), 1)

        fixture.model.typeSecret("s3c", for: "main")
        XCTAssertFalse(fixture.credentials.hasSecret(for: remote, reference: "main"))
        fixture.model.typeSecret("s3cret", for: "main")
        fixture.model.endEditingSecret("main")
        XCTAssertEqual(try fixture.credentials.secret(for: remote, reference: "main"), "s3cret")
        XCTAssertEqual(fixture.store.values(for: remote), ["target": .string("FR")], "the secret is not a setting")
        XCTAssertNil(fixture.model.finish())
    }

    /// Typing is stored when it pauses. One Undo takes back all of it, and
    /// the first Undo of all leaves nothing stored, as before.
    func testTypingIsStoredWhenItPausesAndTakenBackAsOneChange() throws {
        let fixture = try makeModel()
        let model = fixture.model
        model.type("https://api.example.com/v", for: "endpoint")
        XCTAssertFalse(fixture.store.hasValues(for: remote), "nothing is stored letter by letter")
        model.settle("endpoint")
        model.type("https://api.example.com/v2", for: "endpoint")
        model.endEditing("endpoint")
        XCTAssertEqual(fixture.store.values(for: remote)["endpoint"], .string("https://api.example.com/v2"))
        model.set(.string("FR"), for: "target")

        model.history.undo()
        XCTAssertEqual(model.values["target"], .string("DE"))
        model.history.undo()
        XCTAssertEqual(model.text("endpoint"), "https://api.example.com")
        XCTAssertFalse(fixture.store.hasValues(for: remote))
        XCTAssertFalse(model.history.canUndo)
        model.history.redo()
        model.history.redo()
        XCTAssertEqual(fixture.store.values(for: remote), ["endpoint": .string("https://api.example.com/v2"),
                                                           "target": .string("FR")])
    }

    func testUndoBringsBackTheSecretThatWasReplaced() throws {
        let fixture = try makeModel()
        for secret in ["first", "second", ""] {
            fixture.model.typeSecret(secret, for: "main")
            fixture.model.endEditingSecret("main")
        }
        XCTAssertFalse(fixture.credentials.hasSecret(for: remote, reference: "main"), "an emptied field removes the key")
        fixture.model.history.undo()
        XCTAssertEqual(try fixture.credentials.secret(for: remote, reference: "main"), "second")
        XCTAssertEqual(fixture.model.secret(for: "main"), "second")
        fixture.model.history.undo()
        fixture.model.history.undo()
        XCTAssertFalse(fixture.credentials.hasSecret(for: remote, reference: "main"))
    }

    /// An address that cannot be used stays in its field with what is wrong,
    /// while the last good one stays in use.
    func testAnAddressThatCannotBeUsedStaysInItsField() throws {
        let fixture = try makeModel()
        let model = fixture.model
        let endpoint = try XCTUnwrap(model.field("endpoint"))
        model.type("htt", for: "endpoint")
        XCTAssertNil(model.problem(for: endpoint), "it can still become an https address")
        model.type("http://plain.example", for: "endpoint")
        XCTAssertEqual(model.problem(for: endpoint), "Start with https. api.example.com stays in use.")
        model.type("https://", for: "endpoint")
        XCTAssertNil(model.problem(for: endpoint))
        model.endEditing("endpoint")
        XCTAssertEqual(model.problem(for: endpoint), "This is not a complete address. api.example.com stays in use.")
        XCTAssertEqual(model.text("endpoint"), "https://")
        XCTAssertEqual(model.values["endpoint"], .string("https://api.example.com"))
        XCTAssertFalse(fixture.store.hasValues(for: remote))
        XCTAssertEqual(model.finish(), "endpoint", "Done shows the setting that still needs the user")
        XCTAssertEqual(fixture.saves(), 0)
    }

    /// An address on a host the Plugin did not declare reaches every Menu
    /// Item, so it is used only once the user allows that host.
    func testAnUndeclaredHostWaitsForTheUserAndUndoForgetsIt() throws {
        let fixture = try makeModel()
        let model = fixture.model
        model.type("https://self.example.org", for: "endpoint")
        XCTAssertNil(model.hostToAllow(for: "endpoint"), "nothing is asked in the middle of typing")
        model.settle("endpoint")
        XCTAssertEqual(model.hostToAllow(for: "endpoint"), "self.example.org")
        XCTAssertFalse(fixture.store.hasValues(for: remote))
        XCTAssertEqual(model.finish(), "endpoint")

        model.allowHost(for: "endpoint")
        XCTAssertNil(model.hostToAllow(for: "endpoint"))
        XCTAssertNil(model.finish())
        XCTAssertEqual(fixture.store.values(for: remote)["endpoint"], .string("https://self.example.org"))
        XCTAssertEqual(try consentedHosts(fixture), ["self.example.org"])

        model.history.undo()
        XCTAssertEqual(model.text("endpoint"), "https://api.example.com")
        XCTAssertEqual(try consentedHosts(fixture), [])
        model.history.redo()
        XCTAssertEqual(try consentedHosts(fixture), ["self.example.org"])
    }

    private func consentedHosts(_ fixture: Fixture) throws -> [String] {
        let manifest = fixture.model.manifest
        return fixture.grants.consentedHTTPSHosts(for: manifest.id, pluginVersion: manifest.version,
                                                  declaredScope: try XCTUnwrap(manifest.scope(for: .contactHTTPS)))
    }

    /// Clearing the Plugin's data while its sheet is open.
    func testReloadStartsOverFromWhatIsStored() throws {
        let fixture = try makeModel()
        fixture.model.set(.string("FR"), for: "target")
        fixture.model.type("http", for: "endpoint")
        try fixture.store.restoreValues(nil, for: remote)
        fixture.model.reload()
        XCTAssertEqual(fixture.model.values["target"], .string("DE"))
        XCTAssertEqual(fixture.model.text("endpoint"), "https://api.example.com")
        XCTAssertFalse(fixture.model.history.canUndo)
    }

    func testTheLibraryMarksAPresetWhoseSettingsAreIncompleteWithoutBlockingIt() throws {
        let manifest = try manifest()
        var complete = false
        let registry = PluginRegistry(pluginSettingsComplete: { _ in complete })
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/remote"), manifest: manifest))
        var preset = try XCTUnwrap(registry.menuItemPreset(for: manifest.id))
        XCTAssertTrue(preset.needsPluginSettings)
        XCTAssertTrue(preset.isAvailable, "it can still be placed")
        XCTAssertEqual(preset.stateLabel, "Needs Plugin Settings")
        complete = true
        preset = try XCTUnwrap(registry.menuItemPreset(for: manifest.id))
        XCTAssertFalse(preset.needsPluginSettings)
        XCTAssertEqual(preset.stateLabel, MenuItemPresetReadiness.readyToUse.label)
    }

    func testIncompletePluginSettingsDoNotOpenAnInstallReview() throws {
        var declaration = PluginReleaseFixture.manifest(version: "1.0.0", capabilities: [])
        declaration["settings_fields"] = [["key": "name", "kind": "text", "title": "Name"]]
        let source = try PluginReleaseFixture.package(declaration, in: directory)
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants, pluginSettingsComplete: { _ in false })
        let store = PluginInstallationStore(directory: directory.appendingPathComponent("Installed"),
            registry: registry, grants: grants, persistGrants: {})
        let configuration = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))
        let model = MenuEditorModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration))
        model.reviewPluginInstallation = { try store.review($0) }
        model.installPlugin = { try store.install(from: $0) }

        XCTAssertTrue(try store.review(source).prerequisites.isEmpty)
        model.installPluginPackage(at: source)

        XCTAssertNil(model.pendingInstallation)
        XCTAssertEqual(registry.menuItemPreset(for: PluginReleaseFixture.pluginID)?.stateLabel, "Needs Plugin Settings")
        let manifest = try XCTUnwrap(registry.package(for: PluginReleaseFixture.pluginID)?.manifest)
        let action = try ActionConfiguration(id: ActionID("run"), pluginID: manifest.id,
                                             command: manifest.commands[0], input: .null)
        XCTAssertEqual(registry.availability(for: action), .unavailable(.pluginSettingsIncomplete))
    }

    // MARK: - Sources the user turns on and orders

    private func translatorModel() throws -> (PluginSettingsModel, PluginSettingsStore) {
        let root = TestRepository.root
        let manifest = try PluginManifestLoader.load(packageAt: root.appendingPathComponent("Tests/Fixtures/HostPlugins/Translator.spinnetplugin")).manifest
        let store = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        let grants = PluginCapabilityGrantStore()
        let model = PluginSettingsModel(
            manifest: manifest, store: store, credentialStore: InMemoryPluginCredentialStore(),
            approveConsent: { consent, allowed in try consent.approve(allowedHosts: allowed, grantStore: grants) },
            consent: { HTTPSEndpointConsent(manifest: manifest, settings: $0, grantStore: grants) },
            onSaved: {}
        )
        return (model, store)
    }

    func testTurningASourceOnAddsItLastAndItCanBeMoved() throws {
        let (model, store) = try translatorModel()
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Google"])
        model.setChoice("OpenAI", enabled: true, for: "sources")
        model.setChoice("DeepL", enabled: true, for: "sources")
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Google", "OpenAI", "DeepL"])
        // Dragged past the others: one change, however many places it passed.
        model.moveChoice("DeepL", to: 1, for: "sources", tag: "order")
        model.moveChoice("DeepL", to: 0, for: "sources", tag: "order")
        model.history.seal()
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["DeepL", "Google", "OpenAI"])
        model.moveChoice("DeepL", to: -1, for: "sources")
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["DeepL", "Google", "OpenAI"], "The first cannot move up")
        model.history.undo()
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Google", "OpenAI", "DeepL"])
        model.setChoice("Google", enabled: false, for: "sources")
        XCTAssertEqual(store.values(for: model.manifest.id)["sources"], .array([.string("OpenAI"), .string("DeepL")]))
    }

    /// Each source has the settings only it uses under it, the key first, and
    /// they show only while it is on. What a source that is off keeps does not
    /// stop Done.
    func testEachSourceHasItsOwnSettingsWhileItIsOn() throws {
        let (model, _) = try translatorModel()
        func uses() throws -> [String: [String]] {
            for section in model.sections {
                if case .choices(_, let uses) = section.content { return uses.mapValues { $0.compactMap(\.key) } }
            }
            throw XCTSkip("no choices")
        }
        XCTAssertEqual(try uses(), ["Google": ["google_endpoint"]])
        XCTAssertEqual(model.missingFields.map(\.key), [])
        model.setChoice("OpenAI", enabled: true, for: "sources")
        model.setChoice("DeepL", enabled: true, for: "sources")
        XCTAssertEqual(try uses(), ["Google": ["google_endpoint"], "OpenAI": ["openai_credential", "openai_endpoint", "openai_model"],
                                    "DeepL": ["deepl_credential", "deepl_endpoint", "formality"]])
        XCTAssertEqual(Set(model.missingFields.map(\.key)), ["openai_credential", "deepl_credential"])

        model.type("not an address", for: "openai_endpoint")
        XCTAssertEqual(model.finish(), "openai_endpoint")
        model.setChoice("OpenAI", enabled: false, for: "sources")
        XCTAssertNil(model.finish())

        // Settings of the Plugin's own groups come before the ordered list.
        XCTAssertEqual(model.sections.map(\.title), ["Languages", "Sources"])
    }

    /// A key the user saved is shown again when the sheet reopens, so it can
    /// be checked and corrected rather than only replaced.
    func testAStoredKeyIsShownAgainAndCanBeEdited() throws {
        let keychain = InMemoryPluginCredentialStore()
        let model = try makeModel(credentials: keychain).model
        model.typeSecret("sk-first", for: "main")
        XCTAssertNil(model.finish(), "Done ends the typing")

        let reopened = try makeModel(credentials: keychain).model
        XCTAssertEqual(reopened.secret(for: "main"), "sk-first")
        reopened.typeSecret("sk-second", for: "main")
        XCTAssertNil(reopened.finish())
        XCTAssertEqual(try makeModel(credentials: keychain).model.secret(for: "main"), "sk-second")
    }

    // MARK: - Rows of a list setting

    private func smartJumpModel(stored: [String: JSONValue]? = nil) throws -> (PluginSettingsModel, PluginSettingsStore) {
        let root = TestRepository.root
        let manifest = try PluginManifestLoader.load(packageAt: root.appendingPathComponent("Tests/Fixtures/HostPlugins/SmartJump.spinnetplugin")).manifest
        let store = try PluginSettingsStore(fileURL: directory.appendingPathComponent("PluginSettings.json"))
        if let stored { try store.setValues(stored, for: manifest.id) }
        let grants = PluginCapabilityGrantStore()
        let model = PluginSettingsModel(
            manifest: manifest, store: store, credentialStore: nil,
            approveConsent: { consent, allowed in try consent.approve(allowedHosts: allowed, grantStore: grants) },
            consent: { HTTPSEndpointConsent(manifest: manifest, settings: $0, grantStore: grants) },
            onSaved: {}
        )
        return (model, store)
    }

    func testRowsAreAddedChangedMovedAndRemoved() throws {
        let (model, store) = try smartJumpModel()
        let key = "search_engines"
        func names() -> [String?] { model.rows(for: key).map { $0["name"] } }
        XCTAssertEqual(names(), ["Google", "Bing", "DuckDuckGo"])
        model.setRow(["name": "Wiki", "url": "https://en.wikipedia.org/wiki/{query}"], at: 3, in: key)
        XCTAssertEqual(names(), ["Google", "Bing", "DuckDuckGo", "Wiki"])
        model.moveRow(at: 3, to: 0, in: key)
        model.moveRow(at: 0, to: -1, in: key)
        XCTAssertEqual(names(), ["Wiki", "Google", "Bing", "DuckDuckGo"], "the first cannot move up")
        model.setRow(["name": "Wikipedia"], at: 0, in: key)
        model.removeRow(at: 2, from: key)
        XCTAssertEqual(names(), ["Wikipedia", "Google", "DuckDuckGo"])
        guard case .array(let saved)? = store.values(for: model.manifest.id)[key] else {
            return XCTFail("the engines are saved as a list")
        }
        XCTAssertEqual(saved.first, .object(["name": .string("Wikipedia"), "url": .string("https://en.wikipedia.org/wiki/{query}")]),
                       "the first row is the default")
        model.history.undo()
        XCTAssertEqual(names(), ["Wikipedia", "Google", "Bing", "DuckDuckGo"], "a removed row comes back in its place")
    }

    /// Rows that repeat a name are not used, and the list says which.
    func testARowThatRepeatsAnotherIsNotUsed() throws {
        let (model, store) = try smartJumpModel()
        let list = try XCTUnwrap(model.field("search_engines"))
        XCTAssertNil(model.problem(for: list))
        model.setRow(["name": "Google"], at: 1, in: "search_engines")
        XCTAssertNotNil(model.problem(for: list))
        XCTAssertFalse(store.hasValues(for: model.manifest.id))
        XCTAssertEqual(model.finish(), "search_engines")
        model.setRow(["name": "Bing Search"], at: 1, in: "search_engines")
        XCTAssertNil(model.problem(for: list))
        XCTAssertNil(model.finish())
    }
}
