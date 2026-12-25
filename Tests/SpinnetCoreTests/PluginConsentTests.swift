import XCTest
import SpinnetCore

final class PluginConsentTests: XCTestCase {
    private let first = CommandID("first")
    private let second = CommandID("second")

    private func manifest(_ scopes: [PluginCapabilityScope], version: String = "1.0.0") throws -> PluginManifest {
        try PluginManifest(id: PluginID("com.example.consent"), name: "Consent", version: version,
            capabilities: [.writeClipboard] + scopes.map(\.capability), capabilityScopes: scopes,
            commands: [first, second].map {
                CommandDeclaration(id: $0, title: $0.rawValue, execution: .javascript, script: "run.js")
            })
    }

    private func checkExpansion(_ original: PluginCapabilityScope, _ expanded: PluginCapabilityScope,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        let before = try manifest([original])
        let after = try manifest([expanded], version: "2.0.0")
        let store = PluginCapabilityGrantStore()
        store.agree(to: before)
        XCTAssertEqual(store.missing(in: after), [expanded.capability], file: file, line: line)
        XCTAssertFalse(store.allows(expanded.capability, in: after), file: file, line: line)
        XCTAssertTrue(store.allows(.writeClipboard, in: after), file: file, line: line)
        XCTAssertEqual(store.missing(in: before), [], file: file, line: line)
        store.agree(to: after)
        XCTAssertEqual(store.missing(in: before), [], file: file, line: line)
        XCTAssertEqual(store.missing(in: after), [], file: file, line: line)
    }

    func testAddingACapabilityOrRetainedHostDataAsksOnlyForThatCapability() throws {
        let store = PluginCapabilityGrantStore()
        let original = try manifest([])
        store.agree(to: original)
        let history = PluginCapabilityScope(capability: .readClipboardHistory, commandIDs: [first],
                                            dataTypes: ["text"], includesExistingHostData: true)
        let expanded = try manifest([history])
        XCTAssertEqual(store.missing(in: expanded), [.readClipboardHistory])
        store.agree(to: expanded)
        XCTAssertEqual(store.missing(in: original), [])

        // A history declaration always includes retained data. An earlier
        // consent without that reach cannot cover the current declaration.
        let prior = PluginCapabilityScope(capability: .readClipboardHistory, commandIDs: [first], dataTypes: ["text"])
        store.restore(PluginConsent(pluginID: original.id, grants: [.init(.writeClipboard), .init(.readClipboardHistory, scope: prior)]),
                      for: original.id)
        XCTAssertEqual(store.missing(in: expanded), [.readClipboardHistory])
    }

    func testRetainedHostDataIsAdditionalReachWithinTheSameCapability() throws {
        try checkExpansion(
            .init(capability: .readCurrentClipboard, commandIDs: [first], dataTypes: ["text"]),
            .init(capability: .readCurrentClipboard, commandIDs: [first], dataTypes: ["text"], includesExistingHostData: true))
    }

    func testAddingAnAppOrLinkTemplateAsksOnlyForTheAffectedCapability() throws {
        let editor = PluginCapabilityScope.ExternalAppScope(bundleID: "com.example.editor", name: "Editor", scripting: true)
        let notes = PluginCapabilityScope.ExternalAppScope(bundleID: "com.example.notes", name: "Notes", scripting: true)
        try checkExpansion(
            .init(capability: .controlExternalApp, commandIDs: [first], externalApps: [editor]),
            .init(capability: .controlExternalApp, commandIDs: [first], externalApps: [editor, notes]))
        let create = DeepLinkTemplate(id: "create", url: "notes://new")
        let search = DeepLinkTemplate(id: "search", url: "notes://search")
        func links(_ templates: [DeepLinkTemplate]) -> PluginCapabilityScope {
            .init(capability: .openAppLinks, commandIDs: [first], externalApps: [
                .init(bundleID: notes.bundleID, name: "Notes", deepLinkTemplates: templates)
            ])
        }
        try checkExpansion(links([create]), links([create, search]))
    }

    func testAddingAHostDataTypeHomebrewOperationOrKindAsksForItsCapability() throws {
        try checkExpansion(
            .init(capability: .contactHTTPS, commandIDs: [first], httpsHosts: ["one.example"]),
            .init(capability: .contactHTTPS, commandIDs: [first], httpsHosts: ["one.example", "two.example"]))
        try checkExpansion(
            .init(capability: .readCurrentClipboard, commandIDs: [first], dataTypes: ["text"]),
            .init(capability: .readCurrentClipboard, commandIDs: [first], dataTypes: ["text", "url"]))
        func brew(_ operations: [String], _ kinds: [String]) -> PluginCapabilityScope {
            .init(capability: .readReviewedTools, commandIDs: [first],
                  reviewedTools: [.init(tool: "homebrew", operations: operations, kinds: kinds)])
        }
        let installed = brew(["installed"], ["formula"])
        try checkExpansion(installed, brew(["installed", "search"], ["formula"]))
        try checkExpansion(installed, brew(["installed"], ["formula", "cask"]))
    }

    func testMovingCommandsReorderingAndRenamingAnAppKeepConsent() throws {
        let editor = PluginCapabilityScope.ExternalAppScope(bundleID: "com.example.editor", name: "Editor", scripting: true)
        let notes = PluginCapabilityScope.ExternalAppScope(bundleID: "com.example.notes", name: "Notes", scripting: true)
        let renamed = PluginCapabilityScope.ExternalAppScope(bundleID: editor.bundleID, name: "New Name", scripting: true)
        let original = try manifest([
            .init(capability: .controlExternalApp, commandIDs: [first], externalApps: [editor, notes]),
            .init(capability: .contactHTTPS, commandIDs: [first, second], httpsHosts: ["one.example", "two.example"])
        ])
        let changed = try manifest([
            .init(capability: .contactHTTPS, commandIDs: [second, first], httpsHosts: ["two.example", "one.example"]),
            .init(capability: .controlExternalApp, commandIDs: [second], externalApps: [notes, renamed])
        ], version: "2.0.0")
        let store = PluginCapabilityGrantStore()
        store.agree(to: original)
        XCTAssertEqual(store.missing(in: changed), [])
        XCTAssertFalse(store.allows(.controlExternalApp, for: first, in: changed))
        XCTAssertTrue(store.allows(.controlExternalApp, for: second, in: changed))
    }
}
