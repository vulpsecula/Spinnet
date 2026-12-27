import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class PluginAccessTests: XCTestCase {
    private func manifest(_ capability: String, scope: String = "", commands: String = #"["show"]"#) throws -> PluginManifest {
        let scopes = scope.isEmpty ? "[]" : """
        [{"capability":"\(capability)","command_ids":\(commands),"data_types":[],"includes_existing_host_data":false,\(scope)}]
        """
        return try PluginManifestLoader.decode(Data("""
        {"protocol_version":"1.0","engines":{"spinnet":"^1.0.0"},"id":"example.access","name":"Access","version":"1.0.0",
        "capabilities":["\(capability)"],"capability_scopes":\(scopes),
        "commands":[{"id":"show","title":"Show","execution":"javascript","script":"show.js"}]}
        """.utf8))
    }

    private func access(_ manifest: PluginManifest) throws -> PluginAccess {
        try XCTUnwrap(PluginAccess.all(of: manifest, appName: { _ in nil }).first)
    }

    private func lines(_ label: String, in access: PluginAccess) -> [String]? {
        access.details.first { $0.label == label }?.lines
    }

    func testEveryLinkIntoAnAppIsListed() throws {
        let links = try access(manifest("open_app_links", scope: #"""
        "https_hosts":[],"external_apps":[{"bundle_id":"com.example.notes","name":"Notes Example","deep_link_templates":[
          {"id":"new","url":"notes-example://note/new"},
          {"id":"search","url":"notes-example://search?q={query}","parameters":[{"key":"query","kind":"text","max_length":100}]},
          {"id":"open","url":"notes-example://folder/{folder}","parameters":[{"key":"folder","kind":"choice","choices":["inbox","archive"]}]}]}]
        """#))
        XCTAssertEqual(links.title, "Open Notes Example Links")
        XCTAssertEqual(lines("Links to Notes Example", in: links), [
            "notes-example://note/new",
            "notes-example://search?q={query} (query: text, at most 100 characters)",
            "notes-example://folder/{folder} (folder: inbox, archive)"
        ])
    }

    func testRowsShowSeverityPurposeAndCommandsWithOnlyDisclosureControls() throws {
        let manifest = try PluginManifestLoader.decode(Data("""
        {"protocol_version":"1.0","engines":{"spinnet":"^1.0.0"},"id":"example.rows","name":"Rows","version":"1.0.0",
         "capabilities":["write_clipboard","read_selected_text","insert_into_focused_app","control_external_app"],
         "capability_purposes":{"control_external_app":"Creates a note."},
         "app_scripts":[{"id":"notes","file":"notes.applescript","bundle_id":"com.example.notes","command_ids":["show"]}],
         "capability_scopes":[
          {"capability":"control_external_app","command_ids":["show"],"data_types":[],"includes_existing_host_data":false,
           "https_hosts":[],"external_apps":[{"bundle_id":"com.example.notes","name":"Notes","scripting":true}]},
          {"capability":"insert_into_focused_app","command_ids":["show"],"data_types":["text"],"includes_existing_host_data":false,
           "https_hosts":[],"external_apps":[]},
          {"capability":"read_selected_text","command_ids":["show"],"data_types":["text"],"includes_existing_host_data":false,
           "https_hosts":[],"external_apps":[]}],
         "commands":[{"id":"show","title":"Show","execution":"javascript","script":"show.js"},
                     {"id":"copy","title":"Copy","execution":"javascript","script":"copy.js"}]}
        """.utf8))
        let access = PluginAccess.all(of: manifest, appName: { _ in "Notes Pro" })
        XCTAssertEqual(access.map(\.capability), [.controlExternalApp, .insertIntoFocusedApp, .readSelectedText, .writeClipboard])
        XCTAssertEqual(access.first?.title, "Control Notes Pro")
        XCTAssertEqual(access.first?.purpose, "Creates a note.")
        XCTAssertEqual(lines("Used by", in: try XCTUnwrap(access.first)), ["Show"])
        XCTAssertEqual(access[2].purpose, "Used by Show")
        let list = PluginAccessListView(access)
        for (index, row) in list.rows.enumerated() {
            XCTAssertEqual(row.subviews.contains { $0 is PluginHighRiskMarkView }, index < 2)
            XCTAssertEqual(row.accessibilityLabel()?.contains("High Risk"), index < 2)
            XCTAssertEqual(row.subviews.compactMap { $0 as? NSControl }.count, 1)
            let caret = try XCTUnwrap(row.subviews.compactMap { $0 as? PluginAccessCaretButton }.first)
            XCTAssertTrue(caret.accessibilityPerformPress())
            XCTAssertTrue(row.isExpanded)
        }
        XCTAssertTrue(PluginCapability.allCases.allSatisfy { !$0.title.isEmpty && !$0.explanation.isEmpty })
    }

    private func homebrew(_ operations: String...) throws -> [String]? {
        let names = operations.map { "\"\($0)\"" }.joined(separator: ",")
        return lines("Contacts", in: try access(manifest("read_reviewed_tools", scope: """
        "https_hosts":[],"external_apps":[],"reviewed_tools":[{"tool":"homebrew","operations":[\(names)],"kinds":["formula"]}]
        """)))
    }

    func testReadsOfAReviewedToolSayWhatLeavesTheMac() throws {
        XCTAssertNil(try homebrew("installed"), "Nothing is sent")
        XCTAssertEqual(try homebrew("vulnerabilities", "vulnerabilityDetail"),
                       ["api.osv.dev: source repositories and versions of installed packages"])
        XCTAssertEqual(try homebrew("vulnerabilityDetail"), ["api.osv.dev: the advisory you open"])
        XCTAssertEqual(try homebrew("packageAnalytics", "previewInstall"),
                       ["formulae.brew.sh: the package you look at", "ghcr.io: names and versions of the packages in a preview"])
    }

    func testAccessThatNeedsASystemPermissionSaysSo() throws {
        let selection = try access(manifest("read_selected_text"))
        XCTAssertEqual(lines("Needs", in: selection), ["Accessibility in System Settings"])
        XCTAssertEqual(lines("Needs", in: try access(manifest("position_focused_window"))), ["Accessibility in System Settings"])
        XCTAssertEqual(lines("Needs", in: try access(manifest("pin_focused_window"))),
                       ["Accessibility in System Settings", "Screen Recording in System Settings"])
    }

    func testEveryCommandIsNamedAsOneInASentenceAndOnItsOwnLine() throws {
        func access(purposes: String) throws -> PluginAccess {
            try self.access(PluginManifestLoader.decode(Data("""
            {"protocol_version":"1.0","engines":{"spinnet":"^1.0.0"},"id":"example.every","name":"Every","version":"1.0.0",
             "capabilities":["read_system_status"],"capability_purposes":{\(purposes)},
             "commands":[{"id":"show","title":"Show","execution":"javascript","script":"show.js"},
                         {"id":"watch","title":"Watch","execution":"javascript","script":"watch.js"}]}
            """.utf8)))
        }
        XCTAssertEqual(try access(purposes: "").purpose, "Used by every Command")
        let stated = try access(purposes: #""read_system_status":"Shows the battery.""#)
        XCTAssertEqual(stated.purpose, "Shows the battery.")
        XCTAssertEqual(lines("Used by", in: stated), ["Every Command"])
    }

    func testCapturingTheScreenSaysThePluginNeverGetsTheImage() throws {
        let capture = try PluginManifestLoader.decode(Data("""
        {"protocol_version":"1.0","engines":{"spinnet":"^1.0.0"},"id":"example.capture","name":"Capture","version":"1.0.0",
        "capabilities":["capture_screen"],"commands":[{"id":"shoot","title":"Shoot","execution":"host","is_configurable":false,
        "host_command":"screen.capture","input":{"source":"area"}}]}
        """.utf8))
        let row = try access(capture)
        XCTAssertEqual(lines("Needs", in: row), ["Screen Recording in System Settings"])
        XCTAssertEqual(lines("Allows", in: row)?.first?.contains("image"), true)
        XCTAssertFalse(row.details.flatMap(\.lines).contains { $0.contains("screen.capture") })
    }
}
