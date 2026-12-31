import Carbon
import Combine
import XCTest
import SpinnetCore
@testable import SpinnetHost

final class ExternalAppConnectionsTests: XCTestCase {
    private struct Fixture {
        let manifest: PluginManifest
        let package: PluginPackage
        let registry: PluginRegistry
        let grants: PluginCapabilityGrantStore
        let service: HostExternalAppConnections
        var check: ExternalAppConnectionCheck { registry.externalAppConnectionChecks(for: manifest.id)[0] }
    }

    private func fixture(native: ExternalAppConnectionAdapter.Native) throws -> Fixture {
        let manifest = try PluginManifestLoader.decode(Data("""
        {"engines":{"spinnet":"^1.0.0"},"protocol_version":"1.0","id":"test.connection","name":"Connection","version":"1.0",

        "external_app_connections":[{"bundle_id":"com.spotify.client","command_ids":["control"]}],
        "app_scripts":[{"id":"control","file":"control.applescript","bundle_id":"com.spotify.client","command_ids":["control"]}],
        "capabilities":["control_external_app"],
        "capability_scopes":[{"capability":"control_external_app","command_ids":["control"],"data_types":[],"includes_existing_host_data":false,"https_hosts":[],"external_apps":[{"bundle_id":"com.spotify.client","name":"Spotify","scripting":true}]}],
        "preset":{"readiness":"ready_to_use","is_configurable":true,"default_primary_command_id":"control"},
        "commands":[{"id":"control","title":"Control","execution":"javascript","script":"control.js","is_configurable":false}]}
        """.utf8))
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let service = HostExternalAppConnections(adapter: ExternalAppConnectionAdapter(native: native))
        let registry = PluginRegistry(grantStore: grants, externalAppExists: { _ in true },
            externalAppConnectionStatus: { service.status($0) })
        let package = PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/connection-host-test"), manifest: manifest)
        try registry.register(package)
        service.observeAuthority(registry: registry, grants: grants)
        return Fixture(manifest: manifest, package: package, registry: registry, grants: grants, service: service)
    }

    func testAStoppedUncheckedTargetNeverQueriesPermissionOrClaimsAConnection() throws {
        let native = ExternalAppConnectionAdapter.Native(installed: { _ in true }, running: { _ in false },
            permission: { _, _ in XCTFail("A stopped App must not receive a permission query"); return noErr })
        let f = try fixture(native: native)
        let adapter = ExternalAppConnectionAdapter(native: native)
        XCTAssertEqual(adapter.status(f.check), .notRunningUnchecked)
        XCTAssertEqual(adapter.status(f.check, previouslyAuthorized: true), .notRunning)
        XCTAssertEqual(adapter.connect(f.check, authorized: { true }), .notRunningUnchecked)
    }

    func testStoppedAuthorizationIsSharedAndOnlyItsOwnAuthorityInvalidatesIt() throws {
        var running = true
        let f = try fixture(native: .init(installed: { _ in true }, running: { _ in running },
            permission: { _, prompt in XCTAssertFalse(prompt); return noErr }))
        func refresh() -> ExternalAppConnectionStatus? {
            let completed = expectation(description: "Passive refresh")
            var answer: ExternalAppConnectionStatus?
            f.service.refresh(registry: f.registry, checks: [f.check]) { answer = $0.first; completed.fulfill() }
            wait(for: [completed], timeout: 2)
            return answer
        }
        XCTAssertEqual(refresh(), .ready)
        running = false
        XCTAssertEqual(refresh(), .notRunning)
        let other = PluginConsent(pluginID: PluginID("test.unrelated"), grants: [.init(.writeClipboard)])
        f.grants.restore(other, for: other.pluginID)
        XCTAssertEqual(refresh(), .notRunning, "Unrelated Plugin grants must not erase the known connection")
        f.grants.removeConsent(for: f.manifest.id)
        f.grants.agree(to: f.manifest)
        XCTAssertEqual(refresh(), .notRunningUnchecked, "A revoke and regrant starts a new authority lifetime")
    }

    func testReplacementOrRegrantDuringConsentCannotReadOrCompleteSetup() throws {
        for replace in [false, true] {
            let consent = expectation(description: "Consent worker entered")
            let release = DispatchSemaphore(value: 0)
            var permissionPrompts: [Bool] = []
            let f = try fixture(native: .init(installed: { _ in true }, running: { _ in true },
                permission: { _, prompt in
                    XCTAssertFalse(Thread.isMainThread)
                    permissionPrompts.append(prompt)
                    if prompt { consent.fulfill(); _ = release.wait(timeout: .now() + 3); return noErr }
                    return OSStatus(-1744)
                }))
            let model = ExternalAppConnectionsModel(pluginID: f.manifest.id, registry: f.registry, grants: f.grants, service: f.service)
            let refreshed = expectation(description: "Refresh")
            model.refresh { _ in refreshed.fulfill() }
            wait(for: [refreshed], timeout: 2)
            let subscription = model.$rows.sink { rows in
                XCTAssertFalse(rows.contains { $0.status.isConnected })
            }
            model.connect("com.spotify.client")
            wait(for: [consent], timeout: 2)
            if replace { try f.registry.replace(f.package) }
            else {
                f.grants.removeConsent(for: f.manifest.id)
                f.grants.agree(to: f.manifest)
            }
            model.refresh() // Activation during consent must not replace the attempt.
            release.signal()
            flushConnectionWorker(f)
            XCTAssertEqual(permissionPrompts, [false, true], "Revoked consent must not trigger a follow-up check")
            XCTAssertEqual(model.rows.map(\.status), [.ownerInvalid])
            withExtendedLifetime(subscription) {}
        }
    }

    func testRetiredOpenConnectionSettingsRequireReopeningAndCannotConnect() throws {
        var allowed = false
        var reads = 0
        let f = try fixture(native: .init(installed: { _ in true }, running: { _ in true },
            permission: { _, _ in reads += 1; return allowed ? noErr : OSStatus(-1744) }))
        let empty = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))
        let editor = HostConfigurationEditor(registry: f.registry, configuration: empty)
        let settings = SettingsWindowModel(editor: editor, metadata: .current,
            capabilityGrantStore: f.grants, accessibilityPermissionCheck: { true }, mouseInputConflictCheck: { _ in [] })
        settings.privacy.connectionSettings = { id in
            ExternalAppConnectionsModel(pluginID: id, registry: f.registry, grants: f.grants, service: f.service)
        }
        settings.privacy.showPluginSettings(f.manifest.id)
        let model = try XCTUnwrap(settings.renewConnectionSettings(for: f.manifest))
        flushConnectionWorker(f)
        f.grants.removeConsent(for: f.manifest.id)
        f.grants.agree(to: f.manifest)
        allowed = true
        let refreshed = expectation(description: "Retired settings refreshed")
        // Let the grant notifications start their refreshes before this final
        // observation; their superseded callbacks are intentionally retired.
        DispatchQueue.main.async {
            model.refresh { rows in XCTAssertEqual(rows.count, 0); refreshed.fulfill() }
        }
        wait(for: [refreshed], timeout: 2)
        XCTAssertEqual(model.rows.map(\.status), [.ownerInvalid], "Show the existing close-and-reopen guidance")
        flushConnectionWorker(f)
        let beforeConnect = reads
        model.connect("com.spotify.client")
        flushConnectionWorker(f)
        XCTAssertEqual(reads, beforeConnect, "A retired setup cannot start a new connection read")
        XCTAssertEqual(model.rows.map(\.status), [.ownerInvalid])
        settings.closePluginSettings()
        let reopened = try XCTUnwrap(settings.renewConnectionSettings(for: f.manifest))
        let reopenedReady = expectation(description: "Reopened settings use fresh lifetime")
        reopened.refresh { rows in XCTAssertEqual(rows.map(\.status), [.ready]); reopenedReady.fulfill() }
        wait(for: [reopenedReady], timeout: 2)
        XCTAssertEqual(reopened.rows.map(\.status), [.ready])
        XCTAssertGreaterThan(reads, beforeConnect)
        XCTAssertEqual(editor.configuration, empty)
    }

    private func flushConnectionWorker(_ fixture: Fixture) {
        let flushed = expectation(description: "Connection worker flushed")
        fixture.service.refresh(registry: fixture.registry, checks: []) { _ in flushed.fulfill() }
        wait(for: [flushed], timeout: 2)
    }

    func testAnUnconnectedAppIsAddedAndThenReminded() throws {
        for (status, reminded) in [(OSStatus(-1744), true), (OSStatus(-1743), true), (noErr, false)] {
            let f = try fixture(native: .init(installed: { _ in true }, running: { _ in true }, permission: { _, _ in status }))
            let empty = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))
            let settings = SettingsWindowModel(editor: HostConfigurationEditor(registry: f.registry, configuration: empty),
                metadata: .current, capabilityGrantStore: f.grants, accessibilityPermissionCheck: { true },
                mouseInputConflictCheck: { _ in [] })
            settings.privacy.connectionSettings = { id in
                ExternalAppConnectionsModel(pluginID: id, registry: f.registry, grants: f.grants, service: f.service)
            }
            XCTAssertTrue(settings.menuEditor.placePreset(pluginID: f.manifest.id.rawValue, at: 0))
            XCTAssertNotNil(settings.menuEditor.editedSlots[0].item, "Adding does not wait for the connection")
            settings.menuEditor.editingMenuIndex = nil
            let deadline = Date().addingTimeInterval(5)
            while settings.accessReview != nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            XCTAssertEqual(settings.undo.shown?.title, reminded ? "Spotify is not connected" : nil)
            XCTAssertNil(settings.privacy.pluginSettingsManifest)
            if reminded {
                settings.openURL = { _ in XCTFail("Connect is in Plugin Settings"); return false }
                XCTAssertEqual(settings.undo.shownAction?.title, "Connect")
                settings.undo.shownAction?.performClick(nil)
                XCTAssertEqual(settings.privacy.pluginSettingsManifest?.id, f.manifest.id)
                XCTAssertNil(settings.privacy.pluginAwaitingAgreement)
                XCTAssertNil(settings.undo.shown)
            }
        }
    }
}
