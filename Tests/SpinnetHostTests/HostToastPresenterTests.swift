import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

/// A toast without a view, and every Action feedback chip, sits at the bottom
/// centre of a screen, its foot 48 above the visible frame (DESIGN.md,
/// Action feedback). The screen is the one the Command acted on (where a
/// moved window ends up), else the one with the pointer.
final class HostToastPresenterTests: XCTestCase {
    /// The primary display, its Dock at the bottom, and a second display to
    /// its right that sits 200 higher.
    private let left = FocusedWindowScreen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                           visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805))
    private let right = FocusedWindowScreen(frame: CGRect(x: 1440, y: 200, width: 1920, height: 1080),
                                            visibleFrame: CGRect(x: 1440, y: 200, width: 1920, height: 1055))
    private let size = NSSize(width: 200, height: 32)

    func testTheChipSitsCentredFortyEightAboveTheVisibleFrame() {
        let frame = HostFeedbackPlacement.frame(of: size, in: left.visibleFrame)
        XCTAssertEqual(frame.midX, left.visibleFrame.midX)
        XCTAssertEqual(frame.minY, left.visibleFrame.minY + 48)
        XCTAssertEqual(frame.size, size)
        let other = HostFeedbackPlacement.frame(of: size, in: right.visibleFrame)
        XCTAssertEqual(other.midX, right.visibleFrame.midX)
        XCTAssertEqual(other.minY, 248)
    }

    /// Undo and Retry are only offered here, so VoiceOver must say them.
    @MainActor
    func testTheChipsButtonIsReadByItsName() {
        let chip = HostToastChip(text: "Slot deleted")
        chip.setAction("Undo", accessibilityLabel: "Undo deleting the Slot") {}
        assertControlsAreNamed(in: chip, "Toast")
        XCTAssertEqual(chip.actionControl?.cell?.accessibilityLabel(), "Undo deleting the Slot")
    }

    func testAWideChipKeepsTheSideMargins() {
        let narrow = CGRect(x: 100, y: 0, width: 300, height: 600)
        let frame = HostFeedbackPlacement.frame(of: NSSize(width: 290, height: 32), in: narrow)
        XCTAssertEqual(frame.midX, narrow.midX, "Wider than the margins allow: still centred")
        let fits = HostFeedbackPlacement.frame(of: NSSize(width: 284, height: 32), in: narrow)
        XCTAssertEqual(fits.minX, narrow.minX + HostFeedbackPlacement.screenMargin)
    }

    func testTheScreenIsThePointersWithoutACommandsScreen() {
        var pointer = NSPoint(x: 2000, y: 600)
        let placement = HostFeedbackPlacement(screens: { [left, right] in [left, right] }, pointer: { pointer })
        XCTAssertEqual(placement.takeVisibleFrame(), right.visibleFrame)
        pointer = NSPoint(x: 300, y: 300)
        XCTAssertEqual(placement.takeVisibleFrame(), left.visibleFrame)
        pointer = NSPoint(x: -500, y: -500)
        XCTAssertEqual(placement.takeVisibleFrame(), left.visibleFrame, "Off every screen: the primary display")
    }

    /// A window management Command moved the window to the other display:
    /// its feedback shows there, not where the pointer is, once.
    func testAWindowMovedToAnotherScreenTakesItsFeedbackThere() {
        var now: TimeInterval = 100
        let placement = HostFeedbackPlacement(screens: { [left, right] in [left, right] },
                                              pointer: { NSPoint(x: 300, y: 300) }, now: { now })
        // Accessibility's top-left coordinates: the right display's top is
        // 900 - 1280 = -380.
        placement.commandPlacedWindow(at: WindowRect(x: 1500, y: -300, width: 1200, height: 800))
        XCTAssertEqual(placement.takeVisibleFrame(), right.visibleFrame)
        XCTAssertEqual(placement.takeVisibleFrame(), left.visibleFrame, "Used once; then the pointer's screen")

        // Mostly on the left display, though it reaches into the right one.
        placement.commandPlacedWindow(at: WindowRect(x: 400, y: 100, width: 1200, height: 600))
        XCTAssertEqual(placement.takeVisibleFrame(), left.visibleFrame)

        placement.commandPlacedWindow(at: WindowRect(x: 1500, y: -300, width: 1200, height: 800))
        now += HostFeedbackPlacement.actedOnLifetime + 0.1
        XCTAssertEqual(placement.takeVisibleFrame(), left.visibleFrame, "A stale Command screen is ignored")
    }

    func testShowingAToastPresentsItAtTheScreensFootAndItGoesAway() throws {
        _ = NSApplication.shared
        var dismissals: [() -> Void] = []
        let placement = HostFeedbackPlacement(screens: { [left] in [left] }, pointer: { NSPoint(x: 400, y: 400) })
        let presenter = HostToastPresenter(placement: placement, schedule: { _, dismiss in dismissals.append(dismiss) })
        defer { presenter.dismiss() }

        presenter.show("Copied")

        let snapshot = presenter.presentationSnapshot
        XCTAssertEqual(snapshot.message, "Copied")
        XCTAssertTrue(snapshot.isVisible)
        XCTAssertEqual(snapshot.frame.midX, left.visibleFrame.midX, accuracy: 1)
        XCTAssertEqual(snapshot.frame.minY, left.visibleFrame.minY + HostFeedbackPlacement.bottomInset)
        XCTAssertFalse(presenter.canTakeFocus)
        XCTAssertFalse(presenter.takesClicks, "Only a chip with an action takes clicks")
        XCTAssertEqual(dismissals.count, 1)
        dismissals[0]()
        XCTAssertFalse(presenter.presentationSnapshot.isVisible)
    }

    /// The chip fills its window, so a shadow of its own would be cut off
    /// there and show as square corners, and the system's window shadow puts
    /// a dark line around the chip. A window behind it draws the chip's own.
    func testTheShadowHasRoomAroundTheChipAndNoDarkLine() throws {
        _ = NSApplication.shared
        let presenter = HostToastPresenter(schedule: { _, _ in })
        defer { presenter.dismiss() }
        let shadow = presenter.shadow
        for (name, dark) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
            presenter.window.appearance = NSAppearance(named: name)
            presenter.show("Copied")
            XCTAssertFalse(presenter.window.hasShadow, "The system's shadow draws a dark line")
            XCTAssertFalse(shadow.window.hasShadow)
            XCTAssertNil(presenter.shownChip.shadow, "\(name.rawValue)")
            XCTAssertTrue(shadow.window.isVisible)
            XCTAssertTrue(shadow.window.requestedIgnoresMouseEvents, "Clicks beside the chip reach what is there")

            let given = HostToastChip.shadow(dark: dark)
            let reach = given.shadowBlurRadius * 2 + abs(given.shadowOffset.height)
            XCTAssertGreaterThanOrEqual(presenter.window.frame.minY - shadow.window.frame.minY, reach)
            XCTAssertEqual(shadow.window.frame.midX, presenter.window.frame.midX)
            XCTAssertEqual(shadow.window.frame.midY, presenter.window.frame.midY)

            shadow.view.layoutSubtreeIfNeeded()
            let cast = try XCTUnwrap(shadow.view.layer?.sublayers?.first)
            XCTAssertEqual(cast.shadowColor, given.shadowColor?.cgColor, "\(name.rawValue)")
            XCTAssertEqual(cast.shadowRadius, given.shadowBlurRadius)
            XCTAssertEqual(cast.shadowPath?.boundingBox.size, presenter.window.frame.size)
        }
        presenter.dismiss()
        XCTAssertFalse(shadow.window.isVisible, "It goes away with the chip")
    }

    /// The shadow falls below the chip, and none is drawn under the
    /// translucent chip itself, which it would darken.
    func testTheShadowFallsBelowTheChipAndNotUnderIt() throws {
        let view = HostToastShadowView()
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 112)
        view.layoutSubtreeIfNeeded()
        let mask = try XCTUnwrap(view.layer?.mask as? CAShapeLayer)
        let drawn = try XCTUnwrap(mask.path)
        XCTAssertEqual(mask.fillRule, .evenOdd)
        XCTAssertFalse(drawn.contains(CGPoint(x: 100, y: 56), using: .evenOdd), "None under the chip")
        XCTAssertTrue(drawn.contains(CGPoint(x: 100, y: 78), using: .evenOdd))
        XCTAssertTrue(drawn.contains(CGPoint(x: 41, y: 41), using: .evenOdd), "Outside the round corner")
        let cast = try XCTUnwrap(view.layer?.sublayers?.first)
        XCTAssertEqual(cast.shadowOffset.height, view.isFlipped ? 8 : -8, "Downwards on the screen")
    }

    /// It floats over every app's windows, full-screen Spaces included, and
    /// stays out of window cycling.
    func testTheChipFloatsOverEveryAppAndDesktop() {
        _ = NSApplication.shared
        let presenter = HostToastPresenter(schedule: { _, _ in })
        defer { presenter.dismiss() }
        presenter.show("Copied")
        let window = presenter.window
        XCTAssertEqual(window.level, .statusBar)
        XCTAssertGreaterThan(window.level.rawValue, NSWindow.Level.floating.rawValue)
        for behavior: NSWindow.CollectionBehavior in [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle] {
            XCTAssertTrue(window.collectionBehavior.contains(behavior), "\(behavior)")
        }
        XCTAssertFalse(window.collectionBehavior.contains(.moveToActiveSpace))
        window.level = .normal
        window.collectionBehavior = []
        XCTAssertEqual(window.level, .statusBar, "The feedback panel's level is fixed")
        XCTAssertTrue(window.collectionBehavior.contains(.canJoinAllSpaces), "Its Desktop scope is fixed")
    }
}
