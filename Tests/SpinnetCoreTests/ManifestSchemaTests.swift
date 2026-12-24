import SpinnetTestSupport
import Foundation
import XCTest
@testable import SpinnetCore

/// Every official Plugin fixture satisfies the current manifest schema and
/// Host Compatibility policy; invalid declarations identify their failing member.
final class ManifestSchemaTests: XCTestCase {
    private static let repositoryRoot = TestRepository.root

    private func validator() throws -> JSONSchemaSubsetValidator {
        try JSONSchemaSubsetValidator(schemaAt: Self.repositoryRoot.appendingPathComponent("PluginAPI/schemas/manifest.schema.json"))
    }

    private func officialManifestURLs() throws -> [URL] {
        try OfficialPluginFixtures.all().map { $0.rootURL.appendingPathComponent("manifest.json") }
            .sorted { $0.path < $1.path }
    }

    func testEveryOfficialManifestValidatesAndDeclaresHostCompatibility() throws {
        let urls = try officialManifestURLs()
        XCTAssertEqual(urls.count, 27, "Twenty-seven official Plugin fixtures")
        for url in urls {
            let manifest = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
            XCTAssertEqual(try validator().errors(for: manifest), [], url.lastPathComponent)
            XCTAssertEqual(manifest.value(atPointer: "/engines/spinnet"), .string("^1.0.0"))
            let decoded = try PluginManifestLoader.decode(JSONEncoder().encode(manifest))
            XCTAssertNoThrow(try PluginInterfaceContracts.host.check(decoded))
        }
    }

    /// A small manifest using a Host Command, a JavaScript Command, a scoped
    /// Capability, a Plugin Setting and a migration, so each invalid case below
    /// changes one thing about something the schema otherwise accepts.
    private static let valid: JSONValue = try! JSONDecoder().decode(JSONValue.self, from: Data("""
    {
      "protocol_version": "1.0",
      "engines":{"spinnet":"^1.0.0"},
      "id": "com.example.plugin",
      "name": "Example",
      "version": "1.0.0",
      "capabilities": ["read_selected_text", "contact_https"],
      "capability_scopes": [{
        "capability": "contact_https", "command_ids": ["example.fetch"], "data_types": ["text"],
        "includes_existing_host_data": false, "https_hosts": ["api.example.com"], "external_apps": []
      }],
      "settings_fields": [{"key": "mode", "kind": "choice", "title": "Mode", "choices": ["fast", "slow"]}],
      "default_settings": {"mode": "fast"},
      "preset": {"readiness": "ready_to_use", "is_configurable": true, "default_primary_command_id": "example.fetch"},
      "commands": [
        {"id": "example.open", "title": "Open", "execution": "host", "is_configurable": true, "host_command": "open.url"},
        {"id": "example.fetch", "title": "Fetch", "execution": "javascript", "is_configurable": false, "script": "fetch.js"}
      ],
      "migrations": {
        "rename_commands": {"example.download": "example.fetch"},
        "rename_settings": {"speed": "mode"},
        "drop_input": ["example.fetch"]
      }
    }
    """.utf8))

    private func changed(_ change: (inout [String: JSONValue]) -> Void) -> JSONValue {
        guard case .object(var members) = Self.valid else { fatalError("The valid manifest is an object") }
        change(&members)
        return .object(members)
    }

    /// Replaces one member of the `index`th element of a top-level array.
    private func changed(_ array: String, _ index: Int, _ change: @escaping (inout [String: JSONValue]) -> Void) -> JSONValue {
        changed { members in
            guard case .array(var elements) = members[array], case .object(var element) = elements[index] else { return }
            change(&element)
            elements[index] = .object(element)
            members[array] = .array(elements)
        }
    }

    func testTheValidManifestValidates() throws {
        XCTAssertEqual(try validator().errors(for: Self.valid), [])
    }

    /// The validator implements only the keywords the schema uses, so a
    /// schema that starts using another must fail here rather than pass with
    /// the keyword ignored.
    func testTheValidatorRefusesAKeywordItDoesNotImplement() {
        let validator = JSONSchemaSubsetValidator(schema: .object(["unevaluatedProperties": .bool(false)]))

        XCTAssertTrue(validator.errors(for: .null).contains {
            $0.contains("unevaluatedProperties, which this validator does not implement")
        })
    }

    /// Each case names the value at fault as a JSON Pointer, so a manifest
    /// rejected for some other reason does not pass for this one.
    func testKnownInvalidManifestsAreRejected() throws {
        let validator = try validator()
        let cases: [(String, JSONValue, String)] = [
            ("no engines", changed { $0["engines"] = nil }, ""),
            ("missing spinnet", changed { $0["engines"] = .object([:]) }, "/engines"),
            ("invalid range", changed { $0["engines"] = .object(["spinnet": .string(">=1.0.0")]) }, "/engines/spinnet"),
            ("retired declaration", changed { $0["api_level"] = .number(1) }, "/api_level"),
            ("retired candidate declaration", changed { $0["candidate_contracts"] = .null }, "/candidate_contracts"),
            ("another protocol_version", changed { $0["protocol_version"] = .string("2.0") }, "/protocol_version"),
            ("blank id", changed { $0["id"] = .string("  ") }, "/id"),
            ("name over 256 characters", changed { $0["name"] = .string(String(repeating: "n", count: 257)) }, "/name"),
            ("blank description", changed { $0["description"] = .string(" ") }, "/description"),
            ("no commands", changed { $0["commands"] = .array([]) }, "/commands"),
            ("misspelt member", changed { $0["capabilites"] = .array([]) }, "/capabilites"),
            ("unknown Capability", changed { $0["capabilities"] = .array([.string("read_minds")]) }, "/capabilities/0"),
            ("repeated Capability", changed {
                $0["capabilities"] = .array([.string("read_selected_text"), .string("read_selected_text")])
            }, "/capabilities"),
            ("unknown execution", changed("commands", 1) { $0["execution"] = .string("python") }, "/commands/1/execution"),
            ("JavaScript Command without a script", changed("commands", 1) { $0["script"] = nil }, "/commands/1"),
            ("script outside the package", changed("commands", 1) { $0["script"] = .string("../escape.js") },
             "/commands/1/script"),
            ("Host Command without host_command", changed("commands", 0) { $0["host_command"] = nil }, "/commands/0"),
            ("Host Command with a script", changed("commands", 0) { $0["script"] = .string("open.js") },
             "/commands/0/script"),
            ("unknown host_command", changed("commands", 0) { $0["host_command"] = .string("disk.erase") },
             "/commands/0/host_command"),
            ("deep_link.open without its template", changed("commands", 0) {
                $0["host_command"] = .string("apps.openDeepLink")
            }, "/commands/0"),
            ("a script naming a Deep Link Template", changed("commands", 1) {
                $0["deep_link_template"] = .string("open")
            }, "/commands/1/deep_link_template"),
            ("a Deep Link Template without a URL", changed("capability_scopes", 0) {
                $0["external_apps"] = .array([.object([
                    "bundle_id": .string("com.example.app"), "name": .string("App"),
                    "deep_link_templates": .array([.object(["id": .string("open")])])
                ])])
            }, "/capability_scopes/0/external_apps/0/deep_link_templates/0"),
            ("a text parameter without a bound", changed("capability_scopes", 0) {
                $0["external_apps"] = .array([.object([
                    "bundle_id": .string("com.example.app"), "name": .string("App"),
                    "deep_link_templates": .array([.object([
                        "id": .string("find"), "url": .string("example-app://find?q={q}"),
                        "parameters": .array([.object(["key": .string("q"), "kind": .string("text")])])
                    ])])
                ])])
            }, "/capability_scopes/0/external_apps/0/deep_link_templates/0/parameters/0"),
            ("unknown field kind", changed("settings_fields", 0) { $0["kind"] = .string("slider") },
             "/settings_fields/0/kind"),
            ("choice without choices", changed("settings_fields", 0) { $0["choices"] = nil }, "/settings_fields/0"),
            ("list without columns", changed("settings_fields", 0) {
                $0["kind"] = .string("list")
                $0["choices"] = nil
            }, "/settings_fields/0"),
            ("list column of an unknown kind", changed("settings_fields", 0) {
                $0["kind"] = .string("list")
                $0["choices"] = nil
                $0["columns"] = .array([.object(["key": .string("n"), "kind": .string("toggle")])])
            }, "/settings_fields/0/columns/0/kind"),
            ("list of over 100 rows", changed("settings_fields", 0) {
                $0["kind"] = .string("list")
                $0["choices"] = nil
                $0["columns"] = .array([.object(["key": .string("n"), "kind": .string("text")])])
                $0["max_rows"] = .number(101)
            }, "/settings_fields/0/max_rows"),
            ("max_length on a URL template column", changed("settings_fields", 0) {
                $0["kind"] = .string("list")
                $0["choices"] = nil
                $0["columns"] = .array([.object(["key": .string("u"), "kind": .string("url_template"),
                                                 "max_length": .number(20)])])
            }, "/settings_fields/0/columns/0/kind"),
            ("field key over 64 characters", changed("settings_fields", 0) {
                $0["key"] = .string(String(repeating: "k", count: 65))
            }, "/settings_fields/0/key"),
            ("scope naming user-consented hosts", changed("capability_scopes", 0) {
                $0["consented_https_hosts"] = .array([.string("self-hosted.example.com")])
            }, "/capability_scopes/0/consented_https_hosts"),
            ("scope without command_ids", changed("capability_scopes", 0) { $0["command_ids"] = nil },
             "/capability_scopes/0"),
            ("HTTPS host with a scheme", changed("capability_scopes", 0) {
                $0["https_hosts"] = .array([.string("https://api.example.com")])
            }, "/capability_scopes/0/https_hosts/0"),
            ("unknown readiness", changed { $0["preset"] = .object([
                "readiness": .string("sometimes"), "is_configurable": .bool(true)
            ]) }, "/preset/readiness"),
            ("migration granting a Capability", changed { $0["migrations"] = .object([
                "grant_capabilities": .array([.string("read_selected_text")])
            ]) }, "/migrations/grant_capabilities"),
            ("Command renamed to a non-string", changed { $0["migrations"] = .object([
                "rename_commands": .object(["example.download": .bool(true)])
            ]) }, "/migrations/rename_commands/example.download"),
            ("blank settings key rename", changed { $0["migrations"] = .object([
                "rename_settings": .object(["speed": .string(" ")])
            ]) }, "/migrations/rename_settings/speed"),
            ("drop_input as one Command ID", changed { $0["migrations"] = .object([
                "drop_input": .string("example.fetch")
            ]) }, "/migrations/drop_input")
        ]

        for (name, manifest, pointer) in cases {
            let errors = validator.errors(for: manifest)
            XCTAssertTrue(errors.contains { $0.hasPrefix(pointer + ": ") },
                          "A manifest with \(name) must be rejected at \"\(pointer)\", got \(errors)")
        }
    }
}

/// The manifest schema has to say what the Host reads and what
/// PluginAPI/reference/manifest.md promises. The Host side compares the schema
/// with the Swift types that decode a manifest; the prose side, like
/// `DocumentedBudgetsTests`, checks the page says what the schema allows, so
/// changing either means changing the other in the same commit.
final class DocumentedManifestSchemaTests: XCTestCase {
    private func schema() throws -> [String: JSONValue] {
        let url = TestRepository.root
            .appendingPathComponent("PluginAPI/schemas/manifest.schema.json")
        guard case .object(let schema) = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url)) else {
            throw ConfigurationError.malformedValue("The manifest schema is not an object")
        }
        return schema
    }

    private func definition(_ name: String) throws -> [String: JSONValue] {
        guard case .object(let definitions)? = try schema()["$defs"],
              case .object(let definition)? = definitions[name] else {
            throw ConfigurationError.malformedValue("The manifest schema does not define \(name)")
        }
        return definition
    }

    private func allowedValues(of name: String) throws -> Set<String> {
        guard case .array(let values)? = try definition(name)["enum"] else { return [] }
        return Set(values.compactMap { if case .string(let value) = $0 { return value }; return nil })
    }

    func testTheSchemaAllowsWhatTheHostDecodes() throws {
        XCTAssertEqual(try allowedValues(of: "capability"), Set(PluginCapability.allCases.map(\.rawValue)))
        let namespaceURL = TestRepository.root.appendingPathComponent("PluginAPI/schemas/namespaces.schema.json")
        let namespace = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: namespaceURL))
        guard case .array(let ids)? = namespace.value(atPointer: "/$defs/host_command_id/enum") else { return XCTFail("Missing current Command IDs") }
        XCTAssertEqual(Set(ids.compactMap { if case .string(let id) = $0 { return id }; return nil }), Set(HostServiceCatalogue.operations.filter { $0.isOffered(at: .command) }.map(\.id)))
        XCTAssertEqual(try allowedValues(of: "fieldKind"),
                       Set(CommandConfigurationFieldKind.allCases.map(\.rawValue)))
        guard case .object(let properties)? = try schema()["properties"],
              case .object(let protocolVersion)? = properties["protocol_version"] else {
            return XCTFail("The schema does not describe protocol_version")
        }
        XCTAssertEqual(protocolVersion["const"], .string(PluginManifest.supportedProtocolVersion))
    }

    /// PluginAPI/reference/manifest.md
    func testTheSchemaMatchesTheDocumentedManifest() throws {
        let page = "reference/manifest.md"
        XCTAssertPublished("""
            `id`, `name`, `version`, Command IDs, and Command titles must be non-empty and no longer than \
            256 characters.
            """, in: page)
        XCTAssertPublished("An optional `description`, under the same rule, says in one sentence what the Plugin does", in: page)
        XCTAssertEqual(try definition("text")["minLength"], .number(1))
        XCTAssertEqual(try definition("text")["maxLength"], .number(256))

        XCTAssertPublished("""
            to choose the Host-rendered field kind: `text`, `multiline_text`, `toggle`, `choice`, `application`, \
            `file`, `folder`, `shortcut`, `keyboard_shortcut`, `url`, `size`, or `position`.
            """, in: page)
        XCTAssertPublished("`configuration_fields` may also hold `multiline_text`, `credential`, and `https_endpoint`",
                           in: page)
        XCTAssertPublished("They take the same kinds as `configuration_fields`, plus `ordered_choices` and `list`",
                           in: page)
        XCTAssertEqual(try allowedValues(of: "fieldKind"), [
            "text", "multiline_text", "toggle", "choice", "application", "file", "folder", "shortcut",
            "keyboard_shortcut", "url", "size", "position", "credential", "https_endpoint",
            "ordered_choices", "list"
        ])

        XCTAssertEqual(Set(try PublishedTable.column(0, under: "### Host Commands", in: "reference/manifest.md")), Set(HostServiceCatalogue.operations.filter { $0.isOffered(at: .command) }.map(\.id)),
                       "The Host Commands table in \(page) lists exactly the schema's Host Commands")

        XCTAssertPublished("one to eight, each a `key`, a `kind`", in: page)
        XCTAssertPublished("optionally `max_rows` (1–100, default 100)", in: page)
        XCTAssertPublished("at most the column's `max_length` characters (1–256, default 256)", in: page)
        guard case .object(let field)? = try definition("field")["properties"],
              case .object(let columns)? = field["columns"], case .object(let maxRows)? = field["max_rows"],
              case .object(let column)? = try definition("listColumn")["properties"],
              case .object(let maxLength)? = column["max_length"] else {
            return XCTFail("The schema does not describe a list")
        }
        XCTAssertEqual([columns["minItems"], columns["maxItems"]], [.number(1), .number(8)])
        XCTAssertEqual([maxRows["minimum"], maxRows["maximum"]], [.number(1), .number(100)])
        XCTAssertEqual([maxLength["minimum"], maxLength["maximum"]], [.number(1), .number(256)])

        XCTAssertPublished("`rename_commands` maps retired Command IDs to declared ones", in: page)
        XCTAssertPublished("`rename_settings` maps retired settings keys to declared ones", in: page)
        XCTAssertPublished("`drop_input` names declared Commands that are not configurable", in: page)
        guard case .object(let migrations)? = try definition("migrations")["properties"] else {
            return XCTFail("The schema does not describe migrations")
        }
        XCTAssertEqual(Set(migrations.keys), ["rename_commands", "rename_settings", "drop_input"])
    }
}
