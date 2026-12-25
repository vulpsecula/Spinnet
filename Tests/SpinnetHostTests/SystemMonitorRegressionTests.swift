import XCTest
import SpinnetCore
import SpinnetTestSupport
@testable import SpinnetHost

final class SystemMonitorRegressionTests: XCTestCase {
    private static let baseline = TestRepository.tests
        .appendingPathComponent("RegressionBaseline/SystemMonitor")

    private var fixture: SavedDataRegressionFixture!

    override func setUpWithError() throws {
        fixture = try SavedDataRegressionFixture(baseline: Self.baseline)
    }

    override func tearDownWithError() throws {
        try fixture?.cleanup()
    }

    func testSavedDeniedMetricAccessSurvivesLaunchWithoutOriginPrivilege() throws {
        let package = try OfficialPluginFixtures.named("System Monitor")
        let grants = PluginCapabilityGrantStore()
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(package)
        try fixture.restoreConsents(into: grants, for: registry)
        XCTAssertTrue(grants.allows(.readSystemStatus, in: package.manifest))
        grants.removeConsent(for: package.manifest.id)
        try fixture.files.saveConsents(grants.allConsents)
        let restored = PluginCapabilityGrantStore()
        let relaunched = PluginRegistry(grantStore: restored)
        try relaunched.register(package)
        try fixture.restoreConsents(into: restored, for: relaunched)
        XCTAssertEqual(restored.missing(in: package.manifest), [.readSystemStatus])
        for action in try fixture.configuration().actions {
            XCTAssertEqual(relaunched.availability(for: action), .unavailable(.capabilityDenied))
        }
    }
}
