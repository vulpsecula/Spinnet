import XCTest
@testable import SpinnetHost

final class HostSingleInstanceTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func instance(_ pid: Int32, launchedAfter seconds: TimeInterval) -> HostSingleInstance.Instance {
        .init(processIdentifier: pid, launchDate: start.addingTimeInterval(seconds))
    }

    func testAloneSpinnetKeepsRunning() {
        XCTAssertNil(HostSingleInstance.instance(toDeferTo: [], from: instance(10, launchedAfter: 0)))
    }

    func testALaterSpinnetDefersToTheOneAlreadyRunning() {
        let earlier = instance(10, launchedAfter: 0)
        XCTAssertEqual(HostSingleInstance.instance(toDeferTo: [earlier], from: instance(11, launchedAfter: 0.2)), earlier)
    }

    func testTheEarlierSpinnetStays() {
        XCTAssertNil(HostSingleInstance.instance(toDeferTo: [instance(11, launchedAfter: 0.2)],
                                                 from: instance(10, launchedAfter: 0)))
    }

    func testALaunchTieKeepsExactlyOne() {
        let low = instance(10, launchedAfter: 0)
        let high = instance(11, launchedAfter: 0)
        XCTAssertNil(HostSingleInstance.instance(toDeferTo: [high], from: low))
        XCTAssertEqual(HostSingleInstance.instance(toDeferTo: [low], from: high), low)
    }

    func testAnUndatedSpinnetCountsAsEarlier() {
        let undated = HostSingleInstance.Instance(processIdentifier: 12, launchDate: nil)
        XCTAssertEqual(HostSingleInstance.instance(toDeferTo: [undated], from: instance(10, launchedAfter: 0)), undated)
    }
}
