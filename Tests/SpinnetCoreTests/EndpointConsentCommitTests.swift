import SpinnetCore
import XCTest

final class EndpointConsentCommitTests: XCTestCase {
    func testAddingAnEndpointNeverPromotesAnUnscopedHistoricalGrant() throws {
        let manifest = try NetworkPluginFixture.manifest()
        let prior = PluginConsent(pluginID: manifest.id, grants: [.init(.contactHTTPS)])
        let grants = PluginCapabilityGrantStore(consents: [prior])
        XCTAssertFalse(grants.allows(.contactHTTPS, in: manifest))
        try grants.addHTTPSHosts(["self.example"], for: manifest) { proposed in
            XCTAssertEqual(proposed.first?.grants, prior.grants)
            XCTAssertEqual(proposed.first?.addedHTTPSHosts, ["self.example"])
        }
        XCTAssertFalse(grants.allows(.contactHTTPS, in: manifest))
        XCTAssertEqual(grants.addedHTTPSHosts(for: manifest), ["self.example"])
    }

    func testAddingAnEndpointPreservesTheMatchingScopedConsent() throws {
        let manifest = try NetworkPluginFixture.manifest()
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let prior = grants.allConsents
        XCTAssertThrowsError(try grants.addHTTPSHosts(["self.example"], for: manifest) { _ in
            throw CocoaError(.fileWriteNoPermission)
        })
        XCTAssertEqual(grants.allConsents, prior)
        try grants.addHTTPSHosts(["SELF.EXAMPLE", "self.example", "api.example.com"], for: manifest)
        XCTAssertTrue(grants.allows(.contactHTTPS, in: manifest))
        XCTAssertEqual(grants.addedHTTPSHosts(for: manifest), ["self.example"])
        XCTAssertEqual(grants.consent(for: manifest.id)?.grants, prior.first?.grants)
    }
}
