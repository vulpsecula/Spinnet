import SpinnetTestSupport
import XCTest
import SpinnetCore
@testable import SpinnetHost

final class PrivacyPermissionsModelTests: XCTestCase {
    private var suiteName = ""
    private var defaults = UserDefaults.standard

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = TestDefaults.suite("SpinnetHostTests.Privacy")
        defaults = TestDefaults.open(suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func manifest(
        id: String = "com.example.reader",
        version: String = "1.0.0",
        capabilities: [PluginCapability] = [.readSelectedText]
    ) throws -> PluginManifest {
        try PluginManifest(
            protocolVersion: "1.0",
            id: PluginID(id),
            name: "Reader",
            version: version,
            capabilities: capabilities,
            commands: [CommandDeclaration(id: CommandID("reader.run"), title: "Run",
                                          execution: .javascript, script: "run.js")]
        )
    }

    private func makeModel(
        manifests: [PluginManifest],
        grantStore: PluginCapabilityGrantStore = PluginCapabilityGrantStore(),
        accessibilityGranted: @escaping () -> Bool = { false }
    ) -> PrivacyPermissionsModel {
        PrivacyPermissionsModel(
            grantStore: grantStore,
            manifests: { manifests },
            accessibilityPermissionCheck: accessibilityGranted,
            defaults: defaults
        )
    }

    func testEveryDeclaredCapabilityStartsUndecided() throws {
        let model = makeModel(manifests: [try manifest(capabilities: [.readSelectedText, .writeClipboard])])

        XCTAssertEqual(Set(model.missingAccess(of: try manifest(capabilities: [.readSelectedText, .writeClipboard]))),
                       [.readSelectedText, .writeClipboard])
    }

    func testADecisionNotifiesThatAuthorityChanged() throws {
        let m = try manifest()
        let store = PluginCapabilityGrantStore()
        let model = makeModel(manifests: [m], grantStore: store)
        var authorityChanges = 0
        model.onAuthorityChanged = { authorityChanges += 1 }
        model.agreeToPlugin = { store.agree(to: $0) }
        model.reviewAccess(of: m.id)
        model.agree()
        XCTAssertEqual(authorityChanges, 1)
        XCTAssertEqual(store.consent(for: m.id), PluginConsent(to: m))
        XCTAssertTrue(model.missingAccess(of: m).isEmpty)
    }

    func testRefreshingSystemPermissionsNotifiesThatAuthorityChanged() throws {
        var granted = false
        let model = makeModel(manifests: [try manifest()], accessibilityGranted: { granted })
        var authorityChanges = 0
        model.onAuthorityChanged = { authorityChanges += 1 }
        XCTAssertFalse(model.accessibilityPermissionGranted)

        granted = true
        model.refreshSystemPermissionStatus()

        XCTAssertTrue(model.accessibilityPermissionGranted)
        XCTAssertEqual(authorityChanges, 1)
    }

    func testRefreshingUnchangedSystemPermissionsDoesNotSignalAuthority() throws {
        let model = PrivacyPermissionsModel(grantStore: .init(), manifests: { [] },
            accessibilityPermissionCheck: { true }, defaults: defaults,
            screenRecordingPermissionCheck: { false })
        var authorityChanges = 0
        model.onAuthorityChanged = { authorityChanges += 1 }

        model.refreshSystemPermissionStatus()
        XCTAssertEqual(authorityChanges, 0)
    }

    func testCancellingAReviewPreservesPartialConsentAndAllowAgreesToEverything() throws {
        let m = try manifest(capabilities: [.readSelectedText, .writeClipboard])
        let store = PluginCapabilityGrantStore()
        store.agree(only: .readSelectedText, to: m)
        let model = makeModel(manifests: [m], grantStore: store)
        model.agreeToPlugin = { store.agree(to: $0) }
        let previous = store.consent(for: m.id)

        model.reviewAccess(of: m.id)
        XCTAssertEqual(model.pluginAwaitingAgreement, m)
        XCTAssertEqual(model.missingAccess(of: m), [.writeClipboard])
        model.cancelAgreement()
        XCTAssertNil(model.pluginAwaitingAgreement)
        XCTAssertEqual(store.consent(for: m.id), previous)

        model.reviewAccess(of: m.id)
        model.agree()
        XCTAssertNil(model.pluginAwaitingAgreement)
        XCTAssertEqual(store.consent(for: m.id), PluginConsent(to: m))
        XCTAssertTrue(model.missingAccess(of: m).isEmpty)
        model.reviewAccess(of: m.id)
        XCTAssertNil(model.pluginAwaitingAgreement)
    }

    func testPluginSettingsOpensForTheChosenPlugin() throws {
        let m = try manifest()
        let model = makeModel(manifests: [m])

        model.showPluginSettings(m.id)

        XCTAssertEqual(model.pluginSettingsManifest?.id, m.id)
    }

    func testAGrantChangedElsewhereRefreshesAuthority() throws {
        let m = try manifest()
        let store = PluginCapabilityGrantStore()
        let model = makeModel(manifests: [m], grantStore: store)
        var authorityChanges = 0
        model.onAuthorityChanged = { authorityChanges += 1 }

        store.agree(to: m)

        XCTAssertTrue(model.missingAccess(of: m).isEmpty)
        XCTAssertGreaterThan(authorityChanges, 0)
    }

    func testScreenRecordingIsNeverRequestedWithoutAnExplicitAction() throws {
        var requests = 0
        var granted = false
        let model = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(), manifests: { [] },
            accessibilityPermissionCheck: { true }, defaults: defaults,
            screenRecordingPermissionCheck: { granted },
            screenRecordingPermissionRequest: { requests += 1; return granted }
        )
        model.refreshSystemPermissionStatus()
        XCTAssertFalse(model.screenRecordingPermissionGranted)
        XCTAssertFalse(model.isGranted(.screenRecording))
        XCTAssertTrue(model.isGranted(.accessibility))
        XCTAssertEqual(requests, 0)

        var authorityChanges = 0
        model.onAuthorityChanged = { authorityChanges += 1 }
        granted = true
        model.requestScreenRecordingPermission()
        XCTAssertEqual(requests, 1)
        XCTAssertTrue(model.screenRecordingPermissionGranted)
        XCTAssertEqual(authorityChanges, 1)
    }

    func testAccessibilityIsRequestedOnceFromTheGuideButton() throws {
        var requests = 0
        var opened: [URL] = []
        let model = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(), manifests: { [] },
            accessibilityPermissionCheck: { false },
            accessibilityPermissionRequest: { requests += 1 },
            defaults: defaults
        )
        model.refreshSystemPermissionStatus()
        XCTAssertEqual(requests, 0)

        model.performAction(for: .accessibility) { opened.append($0); return true }
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(opened, [])

        model.performAction(for: .accessibility) { opened.append($0); return true }
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(opened, [try XCTUnwrap(PluginSystemPermission.accessibility.systemSettingsURL)])
    }

    func testADeclinedScreenRecordingRequestStaysMissing() throws {
        var requests = 0
        let model = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(), manifests: { [] },
            accessibilityPermissionCheck: { true }, defaults: defaults,
            screenRecordingPermissionCheck: { false },
            screenRecordingPermissionRequest: { requests += 1; return false }
        )
        XCTAssertTrue(model.requestScreenRecordingPermission())
        XCTAssertEqual(requests, 1)
        XCTAssertFalse(model.screenRecordingPermissionGranted)

        XCTAssertFalse(model.requestScreenRecordingPermission(), "the caller opens System Settings")
        XCTAssertEqual(requests, 2, "Asking again lists Spinnet in System Settings if the first request went astray")
    }

    func testAScreenRecordingRequestThisSessionAwaitsARestartUntilGranted() throws {
        var granted = false
        let model = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(), manifests: { [] },
            accessibilityPermissionCheck: { true }, defaults: defaults,
            screenRecordingPermissionCheck: { granted },
            screenRecordingPermissionRequest: { false }
        )
        XCTAssertFalse(model.screenRecordingAwaitsRestart, "nothing was asked for yet")

        model.requestScreenRecordingPermission()
        XCTAssertTrue(model.screenRecordingAwaitsRestart)

        model.requestScreenRecordingPermission()
        XCTAssertTrue(model.screenRecordingAwaitsRestart)

        granted = true
        model.refreshSystemPermissionStatus()
        XCTAssertFalse(model.screenRecordingAwaitsRestart)
    }

    func testAScreenRecordingRequestPointsToSystemSettingsAndOffersARestart() throws {
        var opened: [URL] = []
        var relaunches = 0
        let model = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(), manifests: { [] },
            accessibilityPermissionCheck: { true }, defaults: defaults,
            screenRecordingPermissionCheck: { false },
            screenRecordingPermissionRequest: { false }
        )
        model.canRelaunch = true
        model.relaunch = { relaunches += 1 }
        XCTAssertEqual(model.actionTitle(for: .screenRecording), "Enable Screen Recording")
        XCTAssertFalse(model.offersRestart(for: .screenRecording))

        model.performAction(for: .screenRecording) { opened.append($0); return true }
        XCTAssertEqual(opened, [], "the first press asks macOS")
        XCTAssertEqual(model.actionTitle(for: .screenRecording), "Open Screen Recording Settings")
        XCTAssertEqual(model.statusTitle(for: .screenRecording),
                       "Turn on Spinnet in System Settings, then choose Quit & Reopen")
        XCTAssertTrue(model.offersRestart(for: .screenRecording))
        XCTAssertFalse(model.offersRestart(for: .accessibility))

        model.performAction(for: .screenRecording) { opened.append($0); return true }
        XCTAssertEqual(opened, [try XCTUnwrap(PluginSystemPermission.screenRecording.systemSettingsURL)])
        XCTAssertEqual(relaunches, 0, "only the restart link relaunches")

        model.restart()
        XCTAssertEqual(relaunches, 1)
    }

    func testAHostThatCannotRelaunchOffersNoRestart() throws {
        var relaunches = 0
        let model = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(), manifests: { [] },
            accessibilityPermissionCheck: { true }, defaults: defaults,
            screenRecordingPermissionCheck: { false },
            screenRecordingPermissionRequest: { false }
        )
        model.canRelaunch = false
        model.relaunch = { relaunches += 1 }
        model.requestScreenRecordingPermission()

        XCTAssertFalse(model.offersRestart(for: .screenRecording))
        XCTAssertEqual(model.statusTitle(for: .screenRecording),
                       "Turn on Spinnet in System Settings, then choose Quit & Reopen")
        model.restart()
        XCTAssertEqual(relaunches, 0)
    }

    func testAnEarlierSessionsRequestDoesNotAwaitARestart() throws {
        defaults.set(true, forKey: "privacy.screen-recording-requested")
        let model = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(), manifests: { [] },
            accessibilityPermissionCheck: { true }, defaults: defaults,
            screenRecordingPermissionCheck: { false },
            screenRecordingPermissionRequest: { false }
        )
        XCTAssertFalse(model.screenRecordingAwaitsRestart)
    }
}
