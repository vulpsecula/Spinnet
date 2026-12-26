import CoreGraphics
import XCTest
@testable import SpinnetHost

final class StageManagerStripTests: XCTestCase {
    private let main = FocusedWindowScreen(
        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1050)
    )
    private let side = FocusedWindowScreen(
        frame: CGRect(x: 1920, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 1920, y: 0, width: 1440, height: 875)
    )

    func testTheStripIsReservedOnTheLeftWhenNoThumbnailIsShowing() {
        let strip = StageManagerStrip(dockSide: .bottom, thumbnails: [])
        XCTAssertEqual(
            strip.excluded(from: main).visibleFrame,
            CGRect(x: 190, y: 0, width: 1730, height: 1050)
        )
    }

    func testThumbnailsWithinTheReservedWidthDoNotMoveItsEdge() {
        let narrow = StageManagerStrip(dockSide: .bottom, thumbnails: [CGRect(x: 15, y: 300, width: 131, height: 135)])
        let wide = StageManagerStrip(dockSide: .bottom, thumbnails: [CGRect(x: 15, y: 500, width: 162, height: 151)])
        XCTAssertEqual(narrow.excluded(from: main), wide.excluded(from: main))
    }

    func testThumbnailsReachingPastTheReservedWidthWidenIt() {
        let strip = StageManagerStrip(dockSide: .bottom, thumbnails: [CGRect(x: 15, y: 300, width: 220, height: 200)])
        XCTAssertEqual(strip.excluded(from: main).visibleFrame.minX, 235)
    }

    func testTheStripMovesRightWhenTheDockIsOnTheLeft() {
        let docked = FocusedWindowScreen(
            frame: main.frame,
            visibleFrame: CGRect(x: 70, y: 0, width: 1850, height: 1050)
        )
        let strip = StageManagerStrip(dockSide: .left, thumbnails: [])
        XCTAssertEqual(
            strip.excluded(from: docked).visibleFrame,
            CGRect(x: 70, y: 0, width: 1660, height: 1050)
        )
    }

    func testThumbnailsShowWhichSideTheStripIsOn() {
        let strip = StageManagerStrip(dockSide: .bottom, thumbnails: [CGRect(x: 1700, y: 300, width: 200, height: 150)])
        XCTAssertEqual(
            strip.excluded(from: main).visibleFrame,
            CGRect(x: 0, y: 0, width: 1700, height: 1050)
        )
    }

    func testEachDisplayIsJudgedByItsOwnThumbnails() {
        let strip = StageManagerStrip(dockSide: .bottom, thumbnails: [
            CGRect(x: 15, y: 300, width: 250, height: 150),
            CGRect(x: 3200, y: 300, width: 140, height: 150)
        ])
        XCTAssertEqual(strip.excluded(from: main).visibleFrame.minX, 265)
        XCTAssertEqual(
            strip.excluded(from: side).visibleFrame,
            CGRect(x: 1920, y: 0, width: 1250, height: 875)
        )
    }

    func testThumbnailsAreAssignedByTheirCentreNotTheirOverhang() {
        let strip = StageManagerStrip(dockSide: .bottom, thumbnails: [CGRect(x: -7, y: 400, width: 66, height: 82)])
        XCTAssertEqual(strip.excluded(from: main).visibleFrame.minX, 190)
    }

    func testAWindowAsWideAsAQuarterOfTheDisplayIsNotAThumbnail() {
        let strip = StageManagerStrip(dockSide: .bottom, thumbnails: [CGRect(x: 450, y: 100, width: 1013, height: 819)])
        XCTAssertEqual(strip.excluded(from: main).visibleFrame.minX, 190)
    }

    func testTheFrameIsLeftAloneOnADisplayTooNarrowForTheStrip() {
        let tiny = FocusedWindowScreen(
            frame: CGRect(x: 0, y: 0, width: 180, height: 300),
            visibleFrame: CGRect(x: 0, y: 0, width: 180, height: 300)
        )
        let strip = StageManagerStrip(dockSide: .bottom, thumbnails: [])
        XCTAssertEqual(strip.excluded(from: tiny), tiny)
    }

    func testWindowServerBoundsAreFlippedIntoAppKitCoordinates() {
        XCTAssertEqual(
            StageManagerStrip.appKitRect(fromWindowServer: CGRect(x: 15, y: 100, width: 162, height: 150), primaryHeight: 1080),
            CGRect(x: 15, y: 830, width: 162, height: 150)
        )
    }

    func testTheStripIsReservedOnlyWhileStageManagerShowsRecentApps() {
        XCTAssertTrue(StageManagerStrip.isShown(globallyEnabled: true, autoHide: false))
        XCTAssertFalse(StageManagerStrip.isShown(globallyEnabled: true, autoHide: true))
        XCTAssertFalse(StageManagerStrip.isShown(globallyEnabled: false, autoHide: false))
        XCTAssertFalse(StageManagerStrip.isShown(globallyEnabled: nil, autoHide: nil))
        XCTAssertTrue(StageManagerStrip.isShown(globallyEnabled: true, autoHide: nil))
    }
}
