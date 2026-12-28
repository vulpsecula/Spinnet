import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

final class MenuDismissalTests: XCTestCase {
    func testAPressInTheCenterLeavesNothingToSeeOrClickUntilTheMenuOpensAgain() throws {
        _ = NSApplication.shared
        let menu = MenuPresentationController(items: [.empty, .empty, .empty])
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        menu.open(at: point)
        let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })

        try press(at: NSPoint(x: panel.frame.width / 2, y: panel.frame.height / 2), in: panel)

        XCTAssertFalse(menu.isOpen)
        XCTAssertFalse(panel.isVisible)
        XCTAssertEqual(panel.requestedAlphaValue, 0, "nothing is left to see")
        XCTAssertTrue(panel.requestedIgnoresMouseEvents, "nothing is left to click")

        menu.open(at: point)
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.requestedAlphaValue, 1)
        XCTAssertFalse(panel.requestedIgnoresMouseEvents)
    }

    /// The first frame can be drawn for a time before the opening animation
    /// begins. Without a backwards fill it shows the finished Menu, which then
    /// drops back to fade in.
    func testTheMenuDoesNotShowFinishedBeforeItsOpeningAnimationBegins() throws {
        _ = NSApplication.shared
        let menu = MenuPresentationController(items: [.empty, .empty, .empty])
        defer { menu.dismiss() }
        let screen = try XCTUnwrap(NSScreen.main)
        menu.open(at: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
        let panel = try XCTUnwrap(NSApp.windows.first { $0.level == .popUpMenu && $0.isVisible })
        let layer = try XCTUnwrap(panel.contentView?.layer)

        let keys = try XCTUnwrap(layer.animationKeys())
        XCTAssertTrue(keys.contains("materialise.opacity"))
        for key in keys {
            XCTAssertEqual(layer.animation(forKey: key)?.fillMode, .backwards, key)
        }
    }

    func testHostMotionHoldsItsFirstValueUntilItBegins() {
        XCTAssertEqual(HostMotion.settle.animation(keyPath: "opacity").fillMode, .backwards)
    }

    /// Delivers the press the way the running App does, through its event
    /// queue, so the Menu's event monitors see it.
    private func press(at point: NSPoint, in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        NSApp.postEvent(event, atStart: false)
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline,
              let next = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
            NSApp.sendEvent(next)
            if next.type == .leftMouseDown { break }
        }
    }
}
