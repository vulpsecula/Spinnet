@testable import SpinnetHost
import SpinnetTestSupport
import XCTest

final class DockSpaceTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1728, height: 1117)

    /// macOS 27.3 went on reporting a hidden Dock's 101 points as taken, so
    /// Maximise Window and the Menu stopped short of the bottom edge.
    func testAHiddenDockTakesNoSpace() {
        let stale = CGRect(x: 0, y: 101, width: 1728, height: 983)
        XCTAssertEqual(DockSettings(side: .bottom, hidesItself: true).usableFrame(visible: stale, of: display),
                       CGRect(x: 0, y: 0, width: 1728, height: 1084), "The menu bar's space stays")
        XCTAssertEqual(DockSettings(side: .left, hidesItself: true)
                        .usableFrame(visible: CGRect(x: 90, y: 0, width: 1638, height: 1084), of: display),
                       CGRect(x: 0, y: 0, width: 1728, height: 1084))
        XCTAssertEqual(DockSettings(side: .right, hidesItself: true)
                        .usableFrame(visible: CGRect(x: 0, y: 0, width: 1638, height: 1084), of: display),
                       CGRect(x: 0, y: 0, width: 1728, height: 1084))
    }

    func testAShownDockKeepsItsSpace() {
        let visible = CGRect(x: 0, y: 101, width: 1728, height: 983)
        XCTAssertEqual(DockSettings(side: .bottom, hidesItself: false).usableFrame(visible: visible, of: display), visible)
    }

    func testAnotherDisplayReachesItsOwnEdge() {
        let second = CGRect(x: 1728, y: -200, width: 1920, height: 1080)
        XCTAssertEqual(DockSettings(side: .bottom, hidesItself: true)
                        .usableFrame(visible: CGRect(x: 1728, y: -99, width: 1920, height: 954), of: second),
                       CGRect(x: 1728, y: -200, width: 1920, height: 1055))
    }

    /// `visibleFrame` is a screen's only in `NSScreen.usableFrame`; the other
    /// files here read `FocusedWindowScreen`'s, which is made from that.
    func testTheHostLaysOutWithinTheUsableFrame() throws {
        let allowed: Set = ["DockSpace.swift", "FocusedWindowScreen.swift", "StageManagerStrip.swift", "HostToastPresenter.swift"]
        let sources = TestRepository.root.appendingPathComponent("Sources/SpinnetHost")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" && !allowed.contains(file.lastPathComponent) {
            XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains(".visibleFrame"),
                           "\(file.lastPathComponent): use NSScreen.usableFrame, which leaves out a hidden Dock")
        }
    }
}
