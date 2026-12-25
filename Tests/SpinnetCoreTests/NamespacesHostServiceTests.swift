import Foundation
import XCTest
@testable import SpinnetCore
import SpinnetPluginTestKit

/// A Plugin calls catalogue IDs through the real helper and the Host's
/// broker, which checks authority before dispatching to its implementation.
final class NamespacesHostServiceTests: XCTestCase {
    private var helper: PluginTestHelper!
    private let grants = PluginCapabilityGrantStore()

    override func setUpWithError() throws {
        helper = try PluginTestHelper(contracts: NamespacesProbeFixture.host)
    }

    override func tearDown() {
        helper?.shutdown()
        helper = nil
    }

    private func run(_ script: String, capabilities: [PluginCapability] = [.readSelectedText, .writeClipboard],
                     granting granted: [PluginCapability]? = nil,
                     broker: CapabilityCheckedHostServiceBroker) throws -> PluginTestRun {
        let plugin = try PluginUnderTest(packageAt: NamespacesProbeFixture.write(scripts: ["shout.js": script]) {
            $0["capabilities"] = .array(capabilities.map { .string($0.rawValue) })
        })
        if let granted {
            let consent = PluginConsent(pluginID: plugin.manifest.id, grants: granted.map { PluginCapabilityGrant($0) })
            grants.restore(consent, for: plugin.manifest.id)
        } else {
            grants.agree(to: plugin.manifest)
        }
        return helper.run(PluginTestInvocation("probe.shout"), of: plugin, answering: broker)
    }

    private func broker(clipboard: @escaping (String) -> Void = { _ in },
                        application: @escaping (String) -> Void = { _ in },
                        filePanel: @escaping (URL) throws -> Bool = { _ in false },
                        accessibility: Bool = true,
                        capture: @escaping (ScreenCaptureRequest) -> Void = { _ in },
                        preferredCapture: @escaping (ScreenCaptureSource) -> Void = { _ in }) -> CapabilityCheckedHostServiceBroker {
        CapabilityCheckedHostServiceBroker(
            grantStore: grants,
            systemPermissionCheck: { _ in accessibility },
            clipboard: .init(selectedTextProvider: { "selected" }, clipboardWriter: clipboard),
            windows: .init(filePanelNavigator: filePanel),
            workspace: .init(applicationOpener: application),
            screenCapture: .init(screenCapturer: capture, preferredScreenCapturer: preferredCapture)
        )
    }

    func testACallIsPerformedByTheHostImplementation() throws {
        var copied: [String] = []

        let run = try run(#"spinnet.clipboard.write({ text: spinnet.selection.readText() }); null"#,
                          broker: broker(clipboard: { copied.append($0) }))

        XCTAssertEqual(try run.result.get(), .null)
        XCTAssertEqual(copied, ["selected"])
    }

    /// `open.application` launches by bundle identifier or path under the
    /// `open_local_path` grant, and nothing without it.
    func testOpeningAnApplicationIsAuthorizedAsOpeningALocalPath() throws {
        var opened: [String] = []
        let script = #"spinnet.open.application("com.apple.TextEdit")"#

        let refused = try run(script, capabilities: [.writeClipboard, .openLocalPath], granting: [.writeClipboard],
                              broker: broker(application: { opened.append($0) }))
        let granted = try run(script, capabilities: [.writeClipboard, .openLocalPath],
                              broker: broker(application: { opened.append($0) }))

        XCTAssertEqual(try granted.result.get(), .null)
        XCTAssertThrowsError(try refused.result.get()) {
            XCTAssertEqual(($0 as? PluginRuntimeError)?.failureCategory, .capabilityDenied)
        }
        XCTAssertEqual(opened, ["com.apple.TextEdit"])
    }

    /// The script learns whether an Open or Save panel was in front, and names
    /// nothing but the folder.
    func testGoingToAFolderInAFilePanelNeedsItsOwnGrantAndAccessibility() throws {
        var folders: [String] = []
        func answer(_ call: String, granting: [PluginCapability] = [.navigateFilePanels],
                    accessibility: Bool = true, shown: Bool = true) throws -> PluginTestRun {
            let host = broker(filePanel: { folders.append($0.path); return shown }, accessibility: accessibility)
            return try run("spinnet.window.goToFolder(\(call)).shown", capabilities: [.writeClipboard, .navigateFilePanels],
                           granting: granting, broker: host)
        }
        func category(_ run: PluginTestRun) -> ActionFailureCategory? {
            do { _ = try run.result.get(); return nil } catch { return (error as? PluginRuntimeError)?.failureCategory }
        }
        XCTAssertEqual(category(try answer(#""/Library""#, granting: [.writeClipboard])), .capabilityDenied)
        XCTAssertEqual(category(try answer(#""/Library""#, accessibility: false)), .systemPermissionDenied)
        for refused in [#""Library""#, "null", #"{ path: "/Library", application: "com.apple.finder" }"#] {
            XCTAssertNotNil(category(try answer(refused)), refused)
        }
        XCTAssertEqual(folders, [])
        XCTAssertEqual(try answer(#""/Library""#).result.get(), .bool(true))
        XCTAssertEqual(try answer(#"{ path: "~/" }"#, shown: false).result.get(), .bool(false))
        XCTAssertEqual(folders, ["/Library", NSHomeDirectory()])
    }

    /// Decision N9: a capture naming only its source follows the user's
    /// screenshot preferences; one stating both options keeps them explicit.
    func testACaptureNamingOnlyItsSourceFollowsThePreferences() throws {
        var preferred: [ScreenCaptureSource] = []
        var explicit: [ScreenCaptureRequest] = []
        let broker = broker(capture: { explicit.append($0) }, preferredCapture: { preferred.append($0) })

        let run = try run("""
            spinnet.screen.capture("area");
            spinnet.screen.capture({ source: "window" });
            spinnet.screen.capture({ source: "fullscreen", copy_to_clipboard: true, save: null }); null
            """, capabilities: [.writeClipboard, .captureScreen], broker: broker)

        XCTAssertEqual(try run.result.get(), .null)
        XCTAssertEqual(preferred, [.area, .window])
        XCTAssertEqual(explicit, [ScreenCaptureRequest(source: .fullScreen, copyToClipboard: true, saveFolder: nil,
                                                       saveFormat: .png)])
    }

    /// Invalid input is reported in the words of the ID the script called.
    func testInvalidInputNamesTheID() throws {
        let run = try run(#"spinnet.selection.readText("please")"#, broker: broker())

        XCTAssertThrowsError(try run.result.get()) {
            XCTAssertEqual($0 as? PluginRuntimeError, .hostServiceFailed(
                #"Host Service input is invalid: selection.readText expects null or {"best_effort": true}"#
            ))
        }
    }
}
