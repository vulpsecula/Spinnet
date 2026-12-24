import SpinnetTestSupport
import Foundation
import XCTest
@testable import SpinnetCore

/// `PluginAPI/schemas/external-apps.schema.json` publishes the inputs of
/// catalogue apps.openDeepLink and External App Connection declarations.
final class ExternalAppSchemaTests: XCTestCase {
    private static let schemaURL = TestRepository.root
        .appendingPathComponent("PluginAPI/schemas/external-apps.schema.json")

    private func definitions() throws -> [String: JSONValue] {
        let schema = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: Self.schemaURL))
        guard case .object(let document) = schema, case .object(let definitions)? = document["$defs"] else {
            throw ConfigurationError.malformedValue("The schema has no $defs")
        }
        return definitions
    }

    func testConnectionFixtureHasThePublishedShapeAndDecodesItsPrerequisite() throws {
        let api = TestRepository.root.appendingPathComponent("PluginAPI")
        let data = try Data(contentsOf: api.appendingPathComponent("fixtures/external-app-connections/valid.json"))
        let value = try JSONDecoder().decode(JSONValue.self, from: data)
        let schema = try JSONSchemaSubsetValidator(schemaAt: api.appendingPathComponent("schemas/external-app-connections.schema.json"))
        XCTAssertEqual(schema.errors(for: value), [])
        struct Declaration: Decodable { let external_app_connections: [ExternalAppConnectionDeclaration] }
        let declaration = try JSONDecoder().decode(Declaration.self, from: data)
        XCTAssertEqual(declaration.external_app_connections, [
            .init(bundleID: "com.spotify.client", commandIDs: [.init("spotify.play")])
        ])
    }

    func testEveryDeepLinkTheHostOpensIsOfThePublishedShape() throws {
        let schema = try JSONSchemaSubsetValidator(definition: "open_deep_link.input", inSchemaAt: Self.schemaURL)
        let scope = try XCTUnwrap(DeepLinkTemplateTests.manifest().scope(for: .controlExternalApp))
        let candidates: [(String, [String: JSONValue])] = [
            ("new", [:]), ("search", ["query": .string("groceries")]), ("open", ["folder": .string("archive")]),
            // Refused:
            ("search", ["query": .number(1)]), ("open", ["folder": .bool(true)])
        ]
        for (template, parameters) in candidates {
            let input = JSONValue.object(["template": .string(template), "parameters": .object(parameters)])
            let hostAccepts = (try? scope.deepLink(template: template, parameters: parameters)) != nil
            if hostAccepts {
                XCTAssertEqual(schema.errors(for: input), [], "\(input)")
            } else {
                XCTAssertFalse(schema.errors(for: input).isEmpty, "\(input)")
            }
        }
        for input: JSONValue in [
            .object(["parameters": .object([:])]),
            .object(["template": .string("new"), "url": .string("notes-example://note/new")]),
            .object(["template": .string("note new")]),
            .string("new")
        ] {
            XCTAssertFalse(schema.errors(for: input).isEmpty, "\(input)")
        }
    }


}
