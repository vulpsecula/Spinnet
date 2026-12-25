import Foundation
import SpinnetCore
import SpinnetTestSupport
import SpinnetPluginTestKit
import XCTest
@testable import SpinnetHost

/// Keep Awake's effect and power authority across removal and owner changes.
/// Its saved data is restored by `SavedDataRegressionTests`.
final class KeepAwakeRegressionTests: XCTestCase {
    func testRemovingKeepAwakeStopsItsEffectAndInstallingItAgainAsksAgain() throws {
        let package = try OfficialPluginFixtures.named("Keep Awake")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let grants = PluginCapabilityGrantStore(), registry = PluginRegistry()
        let recorded = RecordedKeepAwake()
        let observation = registry.observeInvalidation { recorded.effects.invalidate($0) }
        defer { registry.removeInvalidationObserver(observation); recorded.effects.shutdown() }
        try registry.register(package)
        grants.agree(to: package.manifest)
        try recorded.effects.start(KeepAwakeRequest(), owner: package.manifest.id, pluginName: package.manifest.name)
        let store = PluginInstallationStore(directory: directory, registry: registry, grants: grants, persistGrants: {})
        try store.uninstall(package.manifest.id)
        XCTAssertEqual(recorded.power.count, 0)
        XCTAssertTrue(recorded.activities.list().isEmpty)
        XCTAssertNil(registry.package(for: package.manifest.id))
        XCTAssertEqual(Set(try store.review(package.rootURL).requestedAccess), [.keepAwake, .readFrontmostApp])
        try store.installAgreeing(from: package.rootURL)
        XCTAssertNotNil(registry.package(for: package.manifest.id))
        XCTAssertTrue(grants.allows(.keepAwake, in: package.manifest))
        XCTAssertTrue(recorded.activities.list().isEmpty, "Installing a copy never restores an effect")
    }

    func testRegistrationGrantsNoPowerAuthorityAndOwnerChangesReleaseResources() throws {
        let package = try OfficialPluginFixtures.named("Keep Awake")
        for change in ["revoke", "disable", "replace", "host-exit"] {
            let grants = PluginCapabilityGrantStore(), registry = PluginRegistry()
            let recorded = RecordedKeepAwake()
            let mutation = registry.observeInvalidation { recorded.effects.invalidate($0) }
            let revocation = grants.observeRevocation { recorded.effects.invalidate($0) }
            defer {
                registry.removeInvalidationObserver(mutation)
                grants.removeRevocationObserver(revocation)
                recorded.effects.shutdown()
            }
            try registry.register(package)
            let broker = CapabilityCheckedHostServiceBroker(
                grantStore: grants,
                systemPermissionCheck: { _ in false },
                clipboard: .init(selectedTextProvider: { "" }, clipboardWriter: { _ in }),
                keepAwakeEffects: recorded.effects,
                activities: recorded.activities,
                pluginRegistry: registry
            )
            let plugin = try PluginUnderTest(packageAt: package.rootURL)
            let action = try plugin.action(for: PluginTestInvocation("coffee.manual"))
            let request = PluginRuntimeHostServiceRequest(invocationID: "manual", actionID: action.id,
                service: .keepAwakeEffect, input: KeepAwakeRequest().json, operation: "system.keepAwake")
            XCTAssertThrowsError(try broker.execute(request: request, for: package, action: action))
            XCTAssertEqual(recorded.power.count, 0)
            grants.agree(to: package.manifest)
            _ = try broker.execute(request: request, for: package, action: action)
            XCTAssertEqual(recorded.power.count, 2)
            switch change {
            case "revoke": grants.removeConsent(for: package.manifest.id)
            case "disable": try registry.setEnabled(false, for: package.manifest.id)
            case "replace": try registry.replace(package)
            default: recorded.effects.shutdown()
            }
            XCTAssertEqual(recorded.power.count, 0, change)
            XCTAssertTrue(recorded.activities.list().isEmpty, change)
        }
    }
}
