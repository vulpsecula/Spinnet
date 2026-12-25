import Foundation
import XCTest
import SpinnetCore
import SpinnetPluginTestKit

/// The kit runs a Plugin's script in the real helper, answers its Host
/// Service requests from what the test recorded, and hands back what the
/// script asked for.
final class PluginTestKitTests: XCTestCase {
    private var helper: PluginTestHelper!

    override func setUpWithError() throws {
        helper = try PluginTestHelper()
    }

    override func tearDown() {
        helper?.shutdown()
        helper = nil
    }

    func testARunAnswersFromRecordingsAndReturnsTheRequestsTheScriptMade() throws {
        let plugin = try writePlugin(capabilities: ["read_selected_text", "write_clipboard"], script: """
            (() => {
              const text = requestHostService("selection.readText");
              requestHostService("clipboard.write", text.toUpperCase());
              return { copied: text.length };
            })()
            """)

        let run = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices([
            .readSelectedText: .value(.string("hello")),
            .writeClipboard: .value(.null)
        ]))

        XCTAssertEqual(try run.result.get(), .object(["copied": .number(5)]))
        XCTAssertEqual(run.requests, [
            PluginTestRequest(service: .readSelectedText, input: .null, operation: "selection.readText"),
            PluginTestRequest(service: .writeClipboard, input: .string("HELLO"), operation: "clipboard.write")
        ])
    }

    /// Recorded answers stand in for the Host, not for the manifest: a
    /// service whose Capability the Command does not declare is refused as
    /// the Host would refuse it, however the test answered it.
    func testAServiceTheManifestDoesNotDeclareIsRefusedLikeTheHostRefusesIt() throws {
        let plugin = try writePlugin(capabilities: ["read_selected_text"], script: """
            requestHostService("clipboard.write", "copied")
            """)

        let run = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices([
            .writeClipboard: .value(.null)
        ]))

        XCTAssertThrowsError(try run.result.get()) {
            XCTAssertEqual(($0 as? PluginRuntimeError)?.failureCategory, .capabilityDenied)
        }
        XCTAssertEqual(run.requests, [PluginTestRequest(service: .writeClipboard, input: .string("copied"), operation: "clipboard.write")])
    }

    /// The view the user left open may not read what they select elsewhere:
    /// a script that answers what the Host delivered by itself is refused,
    /// and the same request answering the user is not.
    func testOnlyAnAnswerToTheUserReadsWhatTheySelected() throws {
        let plugin = try writePlugin(capabilities: ["read_selected_text"], script: """
            requestHostService("selection.readText")
            """)
        let recorded: [PluginHostService: RecordedHostServices.Answer] = [.readSelectedText: .value(.string("hello"))]

        let delivered = helper.run(
            PluginTestInvocation("example.run", event: .sectionDelivered(section: "answer", response: .null)),
            of: plugin, answering: RecordedHostServices(recorded))
        XCTAssertThrowsError(try delivered.result.get()) {
            XCTAssertEqual("\($0)", "Plugin Host Service failed: Host Service is unavailable: selection.readText works only while the script "
                           + "answers the user, not section_delivered")
        }
        XCTAssertEqual(delivered.requests, [], "It never reaches the Host Services")

        let submitted = helper.run(PluginTestInvocation("example.run", event: .submitted(values: .object([:]))),
                                   of: plugin, answering: RecordedHostServices(recorded))
        XCTAssertEqual(try submitted.result.get(), .string("hello"))
    }

    /// A recorded failure reaches the script as the Host's would: it ends
    /// the run with the Host's failure category, even if the script catches it.
    func testARecordedFailureEndsTheRunAsTheHostsWould() throws {
        let plugin = try writePlugin(capabilities: ["read_selected_text"], script: """
            (() => {
              try { return requestHostService("selection.readText"); } catch (error) { return "fallback"; }
            })()
            """)

        let run = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices([
            .readSelectedText: .failure(.unavailable("No readable selection"))
        ]))

        XCTAssertThrowsError(try run.result.get()) {
            XCTAssertEqual(($0 as? PluginRuntimeError)?.failureCategory, .hostServiceFailed)
        }
    }

    /// An answer can depend on what was asked, and a value the Host would
    /// encode, such as a focused window, can be recorded as that value.
    func testAnswersCanDependOnTheRequestOrEncodeAHostValue() throws {
        let plugin = try writePlugin(capabilities: ["read_selected_text", "write_clipboard", "position_focused_window"],
                                     script: """
            (() => {
              const window = requestHostService("window.read");
              return [requestHostService("clipboard.write", "a"), requestHostService("clipboard.write", "b"), window.frame.width];
            })()
            """)
        let window = FocusedWindow(frame: WindowRect(x: 0, y: 0, width: 300, height: 200),
                                   visibleFrame: WindowRect(x: 0, y: 25, width: 1440, height: 875))

        let run = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices([
            .readFocusedWindow: try .encoding(window),
            .writeClipboard: .answer { input in input }
        ]))

        XCTAssertEqual(try run.result.get(), .array([.string("a"), .string("b"), .number(300)]))
    }

    /// A request the test did not expect fails the run and says which
    /// service went unanswered.
    func testAnUnansweredServiceFailsTheRunNamingTheService() throws {
        let plugin = try writePlugin(capabilities: ["read_selected_text"], script: """
            requestHostService("selection.readText")
            """)

        let run = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices())

        XCTAssertThrowsError(try run.result.get()) {
            XCTAssertEqual(($0 as? PluginRuntimeError)?.failureCategory, .hostServiceFailed)
            XCTAssertTrue("\($0)".contains("selection.readText"), "\($0)")
        }
        XCTAssertEqual(run.requests.map(\.service), [.readSelectedText])
    }

    func testRunningACommandThePluginDoesNotDeclareFailsBeforeTheHelper() throws {
        let plugin = try writePlugin(capabilities: [], script: "null")
        let run = helper.run(PluginTestInvocation("example.missing"), of: plugin, answering: RecordedHostServices())
        XCTAssertThrowsError(try run.result.get()) {
            XCTAssertEqual($0 as? PluginTestKitError, .unknownCommand("example.missing"))
        }
    }

    /// A test finds its Plugin by package name in a parent directory of the
    /// test file, either beside it or in a `Plugins` directory, so the same
    /// test works in the Host repository and in a repository of Plugins.
    func testAPluginIsFoundByNameFromTheTestFile() throws {
        let repository = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetTestKitRepository-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: repository) }
        let testFile = repository.appendingPathComponent("Tests/ExampleTests/ExampleTests.swift").path
        try writePackage(at: repository.appendingPathComponent("Plugins/Nested.spinnetplugin"), id: "com.example.nested")
        try writePackage(at: repository.appendingPathComponent("Beside.spinnetplugin"), id: "com.example.beside")

        let nested = try PluginUnderTest(named: "Nested.spinnetplugin", searchingFrom: testFile)
        XCTAssertEqual(nested.manifest.id.rawValue, "com.example.nested")
        XCTAssertEqual(try PluginUnderTest(named: "Beside.spinnetplugin", searchingFrom: testFile).manifest.id.rawValue,
                       "com.example.beside")
        XCTAssertThrowsError(try PluginUnderTest(named: "Missing.spinnetplugin", searchingFrom: testFile)) {
            XCTAssertEqual($0 as? PluginTestKitError, .packageNotFound("Missing.spinnetplugin"))
        }
    }

    /// A script sees `event` and `state` as globals: both null when its
    /// Action starts, and the View Event and the state it last returned when
    /// it answers one (ADR 0010).
    func testAScriptReceivesTheViewEventAndStateAndNullForBothWhenItsActionStarts() throws {
        let plugin = try writePlugin(capabilities: [], script: "({ event: event, state: state })")

        let start = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices())
        XCTAssertEqual(try start.result.get(), .object(["event": .null, "state": .null]))

        let state: JSONValue = .object(["count": .number(2), "query": .string("hi")])
        let run = helper.run(PluginTestInvocation("example.run", event: .submitted(values: .object([
            "query": .string("hello")
        ])), state: state), of: plugin, answering: RecordedHostServices())
        XCTAssertEqual(try run.result.get(), .object([
            "event": .object(["type": .string("submitted"), "values": .object(["query": .string("hello")])]),
            "state": state
        ]))
    }

    /// A script's answer reads as the Host reads it, so a test can check the
    /// view and state a View Event produced and feed the state to the next.
    func testARunReadsTheScriptsAnswerAsTheHostDoes() throws {
        let plugin = try writePlugin(capabilities: [], script: """
            ({ view: { type: "detail", markdown: "Count " + ((state && state.count) || 0) },
               state: { count: ((state && state.count) || 0) + 1 }, toast: "Counted" })
            """)

        let first = try helper.run(PluginTestInvocation("example.run"), of: plugin,
                                   answering: RecordedHostServices()).answer()
        XCTAssertEqual(first.view, .object(["type": .string("detail"), "markdown": .string("Count 0")]))
        XCTAssertEqual(first.state, .object(["count": .number(1)]))
        XCTAssertEqual(first.toast, "Counted")

        let second = try helper.run(PluginTestInvocation("example.run", event: .actionChosen("again"),
                                                         state: first.state),
                                    of: plugin, answering: RecordedHostServices()).answer()
        XCTAssertEqual(second.state, .object(["count": .number(2)]))
    }

    /// Plugin Storage is answered by a real store over a directory the test
    /// chooses, so a later run over the same directory reads what an earlier
    /// one kept. A recorded answer still wins, and without a store the
    /// services are unanswered like any other.
    func testPluginStorageIsAnsweredByTheStoreTheTestSupplies() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetTestKitStorage-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let plugin = try writePlugin(capabilities: [], script: """
            (() => {
              const runs = (spinnet.storage.get("runs") ?? 0) + 1;
              spinnet.storage.set({ key: "runs", value: runs });
              return runs;
            })()
            """)

        for expected in 1...2 {
            let run = helper.run(PluginTestInvocation("example.run"), of: plugin,
                                 answering: RecordedHostServices(storage: PluginStorage(directory: directory)))
            XCTAssertEqual(try run.result.get(), .number(Double(expected)))
        }
        XCTAssertEqual(try PluginStorage(directory: directory).value(forKey: "runs", of: plugin.manifest.id),
                       .number(2))

        let recorded = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices(
            [.getStorageValue: .value(.number(41)), .setStorageValue: .value(.null)],
            storage: PluginStorage(directory: directory)
        ))
        XCTAssertEqual(try recorded.result.get(), .number(42))

        let unanswered = helper.run(PluginTestInvocation("example.run"), of: plugin, answering: RecordedHostServices())
        XCTAssertThrowsError(try unanswered.result.get()) {
            XCTAssertTrue("\($0)".contains("storage.get"), "\($0)")
        }
    }

    // MARK: - Host-Fetched Sections

    /// A view's fetched sections are sent as the Host sends them, to the
    /// recorded responses: with the Credential Uses applied, only to hosts
    /// the manifest declares or the test consented to, and read as the Host
    /// reads them, a `show` answer by its pointer and a `deliver` response
    /// as the event the script receives.
    func testAViewsFetchedSectionsAreSentAndShownAsTheHostWould() throws {
        let plugin = try writeFetchingPlugin()
        let view = try helper.run(PluginTestInvocation("example.run"), of: plugin,
                                  answering: RecordedHostServices()).answer().view
        let fetches = RecordedHostFetchedSections([
            "api.example.com": RecordedHostFetchedSections.json(#"{"text":"Hallo"}"#),
            "errors.example.com": RecordedHostFetchedSections.json(#"{"message":"No quota"}"#, status: 456)
        ], credentials: ["key": "s3cret"])

        let sections = try fetches.fetch(XCTUnwrap(view), of: plugin, for: PluginTestInvocation("example.run"))

        XCTAssertEqual(sections.map(\.id), ["shown", "failing", "delivered", "unconsented", "malformed"])
        XCTAssertEqual(sections[0].state, .text("Hallo"))
        XCTAssertEqual(sections[0].title, "Shown")
        XCTAssertEqual(sections[1].state, .failed("The quota is used up"))
        XCTAssertEqual(sections[2].state, .loading, "A delivered response waits for the script's answer")
        XCTAssertEqual(sections[2].delivery, .sectionDelivered(section: "delivered", response: .object([
            "status": .number(200), "headers": .object(["content-type": .string("application/json")]),
            "body": .string(#"{"text":"Hallo"}"#)
        ])))
        XCTAssertEqual(sections[3].state, .failed("Fetching may not contact self.example.com until it is allowed in its Plugin Settings"))
        guard case .failed = sections[4].state else { return XCTFail("\(sections[4].state)") }
        XCTAssertEqual(fetches.requests.map { $0.url.host }, ["api.example.com", "errors.example.com", "api.example.com"])
        XCTAssertEqual(fetches.requests.first?.headers["Authorization"], "Key s3cret")

        fetches.addedHosts = ["self.example.com"]
        fetches.responses["self.example.com"] = RecordedHostFetchedSections.json(#"{"text":"Mine"}"#)
        let consented = try fetches.fetch(XCTUnwrap(view), of: plugin, for: PluginTestInvocation("example.run"))
        XCTAssertEqual(consented[3].state, .text("Mine"))
        XCTAssertEqual(fetches.requests.count, 6, "Only the section with cache was answered from its last answer")
    }

    // MARK: - Support

    private func writeFetchingPlugin() throws -> PluginUnderTest {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetTestKit-\(UUID().uuidString).spinnetplugin", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try #"""
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"}, "id": "com.example.fetching", "name": "Fetching", "version": "1.0.0",
          "capabilities": ["contact_https"],
          "capability_scopes": [{
            "capability": "contact_https", "command_ids": ["example.run"], "data_types": [],
            "includes_existing_host_data": false, "https_hosts": ["api.example.com", "errors.example.com"],
            "external_apps": []
          }],
          "commands": [
            {"id": "example.run", "title": "Run", "execution": "javascript", "is_configurable": false, "script": "run.js"}
          ]
        }
        """#.write(to: root.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try #"""
        (() => {
          const ui = spinnet.ui;
          const request = (host) => ({ method: "GET", url: "https://" + host + "/t",
            credential_uses: [{ reference: "key", header: "Authorization", template: "Key {credential}" }] });
          return ui.show(ui.view({ title: "Fetching", detail: ui.detail({ sections: [
            ui.section({ id: "shown", title: "Shown",
                         fetch: { request: request("api.example.com"), mode: "show", pointer: "/text", cache: true } }),
            ui.section({ id: "failing", fetch: { request: request("errors.example.com"), mode: "show", pointer: "/text",
                                                 status_messages: { "456": "The quota is used up" } } }),
            ui.section({ id: "delivered", fetch: { request: request("api.example.com"), mode: "deliver" } }),
            ui.section({ id: "unconsented", fetch: { request: request("self.example.com"), mode: "show", pointer: "/text" } }),
            ui.section({ id: "malformed", fetch: { request: request("api.example.com"), mode: "show" } })
          ] }) }));
        })()
        """#.write(to: root.appendingPathComponent("run.js"), atomically: true, encoding: .utf8)
        return try PluginUnderTest(packageAt: root)
    }

    /// A one-Command package in a temporary directory, removed after the test.
    private func writePlugin(capabilities: [String], script: String) throws -> PluginUnderTest {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetTestKit-\(UUID().uuidString).spinnetplugin", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        try writePackage(at: root, capabilities: capabilities, script: script)
        return try PluginUnderTest(packageAt: root)
    }

    private func writePackage(at root: URL, id: String = "com.example.kit", capabilities: [String] = [],
                              script: String = "null") throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let list = capabilities.map { "\"\($0)\"" }.joined(separator: ", ")
        try """
        {
          "protocol_version": "1.0", "engines": {"spinnet":"^1.0.0"}, "id": "\(id)", "name": "Kit Example", "version": "1.0.0",
          "capabilities": [\(list)],
          "commands": [
            {"id": "example.run", "title": "Run", "execution": "javascript", "is_configurable": false, "script": "run.js"}
          ]
        }
        """.write(to: root.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try script.write(to: root.appendingPathComponent("run.js"), atomically: true, encoding: .utf8)
    }
}
