import XCTest
import CryptoKit
@testable import SpinnetCore
@testable import SpinnetReviewedTools

final class HomebrewSystemAuthorizationTests: XCTestCase {
    func testAppleIssuedSignerRequiresTheSameTeam() throws {
        let expression = try HomebrewSystemAuthorization.requirement(identifier: "com.vulpsecula.SpinnetHost.preview", signer: .team("3T85X744CB"))
        XCTAssertEqual(expression, "anchor apple generic and identifier \"com.vulpsecula.SpinnetHost.preview\" and certificate leaf[subject.OU] = \"3T85X744CB\"")
        var requirement: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(expression as CFString, [], &requirement), errSecSuccess)
    }

    func testSelfSignedReleaseSignerPinsTheExactLeafCertificate() throws {
        let hash = String(repeating: "ab", count: 20)
        let expression = try HomebrewSystemAuthorization.requirement(identifier: "com.vulpsecula.SpinnetHost.task-runner", signer: .certificate(sha1: hash))
        XCTAssertEqual(expression, "identifier \"com.vulpsecula.SpinnetHost.task-runner\" and certificate leaf = H\"\(hash)\"")
        var requirement: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(expression as CFString, [], &requirement), errSecSuccess)
    }

    func testMalformedSignerIdentitiesNeverBecomeRequirements() {
        for signer: HomebrewSystemAuthorization.Signer in [.team(""), .team("3t85x744cb"), .team("ABC\" or true"),
                                                           .certificate(sha1: ""), .certificate(sha1: "AB"), .certificate(sha1: String(repeating: "g", count: 40))] {
            XCTAssertThrowsError(try HomebrewSystemAuthorization.requirement(identifier: "com.vulpsecula.SpinnetHost.preview", signer: signer))
        }
    }

    func testSignerPrefersTeamAndRefusesAdHocSignatures() throws {
        let certificate = Data([0x30, 0x03, 0x02, 0x01, 0x01])
        XCTAssertEqual(HomebrewSystemAuthorization.signer(team: "3T85X744CB", leafCertificate: certificate), .team("3T85X744CB"))
        XCTAssertEqual(HomebrewSystemAuthorization.signer(team: nil, leafCertificate: certificate),
                       .certificate(sha1: Insecure.SHA1.hash(data: certificate).map { String(format: "%02X", $0) }.joined()))
        XCTAssertNil(HomebrewSystemAuthorization.signer(team: nil, leafCertificate: nil))
    }

    func testSigningIdentitiesUseTheHostPrefix() {
        let prefix = SpinnetBuildIdentity.current.hostBundleIdentifier
        XCTAssertEqual(HomebrewSystemAuthorization.hostIdentifier, prefix)
        XCTAssertEqual(HomebrewSystemAuthorization.runnerIdentifier, prefix + ".task-runner")
    }
}
