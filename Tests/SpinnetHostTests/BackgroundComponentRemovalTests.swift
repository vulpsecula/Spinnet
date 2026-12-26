import XCTest
@testable import SpinnetHost

final class BackgroundComponentRemovalTests: XCTestCase {
    func testNothingIsStartedWithoutAnInstalledComponent() {
        XCTAssertNil(BackgroundComponentRemoval.run(isInstalled: { false }) { _ in XCTFail("Most Macs never had it") })
    }

    /// beta.1 and beta.2 listen only to the identity they shipped with.
    func testTheEarlierIdentityIsTriedOnlyWhenThisHostsIsRefused() {
        for accepting in BackgroundComponentRemoval.offers {
            var installed = true, tried: [String] = []
            let removed = BackgroundComponentRemoval.run(isInstalled: { installed }) { offer in
                tried.append(offer)
                if offer == accepting { installed = false }
            }
            XCTAssertEqual(removed, true)
            XCTAssertEqual(tried, Array(BackgroundComponentRemoval.offers.prefix { $0 != accepting }) + [accepting])
        }
    }

    func testAComponentThatCannotBeReachedIsLeftForTheNextLaunch() {
        XCTAssertEqual(BackgroundComponentRemoval.run(isInstalled: { true }) { _ in throw CocoaError(.fileNoSuchFile) }, false)
    }
}
