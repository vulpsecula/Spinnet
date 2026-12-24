import SpinnetCore
import XCTest
@testable import SpinnetHost

/// What the access rows of the install, update and Plugin sheets say. The
/// interface promises that a grant names what it reaches, so nothing here
/// may go missing.
final class PluginAccessTests: XCTestCase {
    private func manifest(_ capability: String, scope: String = "", commands: String = #"["show"]"#, optional: Bool = false) throws -> PluginManifest {
        let scopes = scope.isEmpty ? "[]" : """
        [{"capability":"\(capability)","command_ids":\(commands),"data_types":[],"includes_existing_host_data":false,\(scope)}]
        """
        return try PluginManifestLoader.decode(Data("""
        {"protocol_version":"1.0","engines":{"spinnet":"^1.0.0"},"id":"example.access","name":"Access","version":"1.0.0",
        "capabilities":["\(capability)"],"optional_capabilities":[\(optional ? "\"\(capability)\"" : "")],"capability_scopes":\(scopes),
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
        let links = try access(manifest("control_external_app", scope: #"""
        "https_hosts":[],"external_apps":[{"bundle_id":"com.example.notes","name":"Notes Example","deep_link_templates":[
          {"id":"new","url":"notes-example://note/new"},
          {"id":"search","url":"notes-example://search?q={query}","parameters":[{"key":"query","kind":"text","max_length":100}]},
          {"id":"open","url":"notes-example://folder/{folder}","parameters":[{"key":"folder","kind":"choice","choices":["inbox","archive"]}]}]}]
        """#))
        XCTAssertEqual(lines("Links to Notes Example", in: links), [
            "notes-example://note/new",
            "notes-example://search?q={query} (query: text, at most 100 characters)",
            "notes-example://folder/{folder} (folder: inbox, archive)"
        ])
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
        let optional = try access(manifest("read_selected_text", optional: true))
        XCTAssertTrue(optional.isOptional)
        XCTAssertEqual(lines("Needs", in: optional), ["Accessibility in System Settings"])
        XCTAssertEqual(lines("Needs", in: try access(manifest("position_focused_window"))), ["Accessibility in System Settings"])
    }

    /// Every Capability the user can turn on says more than its title,
    /// except those whose title says it all.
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
