import Foundation
import SpinnetTestSupport
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// A local update waits only when it reaches beyond the installed Plugin’s consent.
final class PluginUpgradeAccessTests: XCTestCase {
    private func package(in directory: URL, version: String,
                         capabilities: [String] = ["keep_awake", "read_frontmost_app"],
                         hosts: [String]? = nil) throws -> URL {
        let url = directory.appendingPathComponent("v\(version).spinnetplugin")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var manifest: [String: Any] = [
            "protocol_version": "1.0", "engines": ["spinnet":"^1.0.0"],
            "id": "com.example.upgrade", "name": "Upgrade", "version": version,
            "capabilities": capabilities,
            "commands": [["id": "upgrade.run", "title": "Run", "execution": "javascript", "script": "run.js"]]
        ]
        if let hosts {
            manifest["capability_scopes"] = [[
                "capability": "contact_https", "command_ids": ["upgrade.run"],
                "data_types": [], "includes_existing_host_data": false,
                "https_hosts": hosts, "external_apps": []
            ] as [String: Any]]
        }
        try JSONSerialization.data(withJSONObject: manifest).write(to: url.appendingPathComponent("manifest.json"))
        try Data("null".utf8).write(to: url.appendingPathComponent("run.js"))
        return url
    }

    func testSameAccessUpdatesImmediatelyAndNewAccessWaitsForConfirmation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "PluginUpgradeAccess." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        let installer = PluginInstallationStore(directory: directory.appendingPathComponent("Installed"),
            registry: registry, grants: grants, persistGrants: {})
        let original = try installer.installAgreeing(from: package(in: directory, version: "1"))
        let configuration = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))
        let settings = SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration),
            metadata: .current, capabilityGrantStore: grants, defaults: defaults,
            accessibilityPermissionCheck: { true }, mouseInputConflictCheck: { _ in [] })
        settings.pluginInstaller.store = InstalledPluginFiles(installer, registry: registry)

        settings.pluginInstaller.installPackage(at: try package(in: directory, version: "2"))

        XCTAssertNil(settings.pluginInstaller.pendingInstallation, "Unchanged access needs no further consent")
        XCTAssertEqual(registry.package(for: original.id)?.manifest.version, "2")
        XCTAssertTrue(grants.missing(in: original).isEmpty)

        let expanded = ["keep_awake", "read_frontmost_app", "quit_frontmost_app"]
        let next = try package(in: directory, version: "3", capabilities: expanded)
        settings.pluginInstaller.installPackage(at: next)
        // The new version asks for more, so it asks before it replaces the old.
        let pending = try XCTUnwrap(settings.pluginInstaller.pendingInstallation)
        XCTAssertEqual(pending.installed?.version, "2")
        XCTAssertEqual(pending.review.requestedAccess, [.quitFrontmostApp])
        XCTAssertEqual(registry.package(for: original.id)?.manifest.version, "2")
        let previous = grants.consent(for: original.id)
        settings.pluginInstaller.cancelPendingInstallation()
        XCTAssertNil(settings.pluginInstaller.pendingInstallation)
        XCTAssertEqual(registry.package(for: original.id)?.manifest.version, "2")
        XCTAssertEqual(grants.consent(for: original.id), previous)
        XCTAssertTrue(settings.pluginUpdates.history.allSatisfy { $0.toVersion != "3" })

        settings.pluginInstaller.installPackage(at: next)
        settings.pluginInstaller.confirmPendingInstallation()
        XCTAssertNil(settings.pluginInstaller.pendingInstallation)
        XCTAssertNil(settings.pluginInstaller.installationResult)
        let active = try XCTUnwrap(registry.package(for: original.id)?.manifest)
        XCTAssertEqual(active.version, "3")
        XCTAssertTrue(grants.missing(in: active).isEmpty)
        XCTAssertTrue(grants.allows(.quitFrontmostApp, in: active))
        XCTAssertEqual(settings.pluginUpdates.history.first?.toVersion, "3")
    }

    func testAHostAddedToTheScopeAloneNeedsAgreementEvenWithTheSameVersion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        let installer = PluginInstallationStore(directory: directory.appendingPathComponent("Installed"),
            registry: registry, grants: grants, persistGrants: {})
        let original = try installer.installAgreeing(from: package(in: directory, version: "1",
            capabilities: ["contact_https"], hosts: ["api.example.com"]))
        let configuration = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))
        let settings = SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration),
            metadata: .current, capabilityGrantStore: grants, defaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)),
            accessibilityPermissionCheck: { true }, mouseInputConflictCheck: { _ in [] })
        settings.pluginInstaller.store = InstalledPluginFiles(installer, registry: registry)

        let hosts = ["api.example.com", "images.example.com"]
        let changed = try package(in: directory, version: "1", capabilities: ["contact_https"], hosts: hosts)
        settings.pluginInstaller.installPackage(at: changed)
        XCTAssertEqual(settings.pluginInstaller.pendingInstallation?.review.requestedAccess, [.contactHTTPS])
        XCTAssertEqual(registry.package(for: original.id)?.manifest, original)
        settings.pluginInstaller.cancelPendingInstallation()
        XCTAssertEqual(grants.consent(for: original.id), PluginConsent(to: original))
        settings.pluginInstaller.installPackage(at: changed)
        settings.pluginInstaller.confirmPendingInstallation()
        let active = try XCTUnwrap(registry.package(for: original.id)?.manifest)
        XCTAssertEqual(active.scope(for: .contactHTTPS)?.httpsHosts, hosts)
        XCTAssertTrue(grants.allows(.contactHTTPS, in: active))
    }
}
