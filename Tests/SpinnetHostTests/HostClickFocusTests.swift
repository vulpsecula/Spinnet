import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

/// A click never leaves a focus ring on a button, switch or disclosure:
/// Host windows keep keyboard focus where it was on a pointer press unless
/// the clicked view takes text or keys (`HostClickFocusable`). Every window
/// is a HostWindow or HostPanel (HostWindowSpaceTests), so the rule holds
/// everywhere.
@MainActor
final class HostClickFocusTests: XCTestCase {
    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    func testThePolicyRefusesControlsOnAPressAndAllowsTextKeysAndLaterFocus() throws {
        let window = HostWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: .titled,
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.orderFront(nil)
        let button = NSButton(title: "Go", target: nil, action: nil)
        let field = NSTextField(string: "")
        let menu = RadialMenuView(slots: [.empty, .empty, .empty])
        for view in [button, field, menu] { window.contentView?.addSubview(view) }
        let now = ProcessInfo.processInfo.systemUptime
        func event(_ type: NSEvent.EventType, in other: NSWindow? = nil) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: now,
                               windowNumber: (other ?? window).windowNumber, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .leftMouseDragged] {
            XCTAssertFalse(HostClickFocus.allows(button, in: window, event: event(type), now: now), "\(type)")
            XCTAssertTrue(HostClickFocus.allows(field, in: window, event: event(type), now: now), "\(type)")
            XCTAssertTrue(HostClickFocus.allows(menu, in: window, event: event(type), now: now), "\(type)")
            XCTAssertTrue(HostClickFocus.allows(nil, in: window, event: event(type), now: now))
        }
        // Keyboard focus, a press long past and a press in another window move focus as before.
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: now,
                                                 windowNumber: window.windowNumber, context: nil, characters: "\t",
                                                 charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        XCTAssertTrue(HostClickFocus.allows(button, in: window, event: key, now: now))
        XCTAssertTrue(HostClickFocus.allows(button, in: window, event: event(.leftMouseDown), now: now + 5))
        let other = HostPanel(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: .titled,
                              backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        defer { other.close() }
        other.orderFront(nil)
        XCTAssertTrue(HostClickFocus.allows(button, in: window, event: event(.leftMouseDown, in: other), now: now))
    }

    func testClickingASwitchAndAButtonActsWithoutTakingFocusAndAFieldTakesIt() throws {
        let window = HostWindow(contentRect: NSRect(x: 200, y: 200, width: 400, height: 200), styleMask: .titled,
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        var switched: Bool?
        let toggle = GlassStateSwitch(label: "Active", offTitle: "Off", onTitle: "On", isOn: false) { switched = $0 }
        toggle.frame = NSRect(x: 20, y: 120, width: 120, height: 28)
        var pressed = 0
        let button = HostCapsuleButton(title: "Update All") { pressed += 1 }
        button.frame = NSRect(x: 20, y: 70, width: 120, height: 28)
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 20, y: 20, width: 200, height: 24)
        for view in [toggle, button, field] { content.addSubview(view) }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)
        content.layoutSubtreeIfNeeded()

        click(NSPoint(x: toggle.frame.maxX - 20, y: toggle.frame.midY), in: window)
        XCTAssertEqual(switched, true, "The click must still reach the switch")
        XCTAssertFalse(window.firstResponder === toggle, "A clicked switch must not keep a focus ring")

        click(NSPoint(x: button.frame.midX, y: button.frame.midY), in: window)
        XCTAssertEqual(pressed, 1, "The click must still press the button")
        XCTAssertFalse(window.firstResponder === button, "A clicked button must not keep a focus ring")

        click(NSPoint(x: field.frame.midX, y: field.frame.midY), in: window)
        XCTAssertTrue((window.firstResponder as? NSText)?.delegate === field, "A clicked field takes the keyboard")
    }

    private func click(_ point: NSPoint, in window: NSWindow) {
        let now = ProcessInfo.processInfo.systemUptime
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: now,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
        }
        // Dispatched as the run loop does, so NSApp.currentEvent is the
        // press; a tracking control reads the release from the queue.
        NSApp.postEvent(event(.leftMouseDown), atStart: false)
        NSApp.postEvent(event(.leftMouseUp), atStart: false)
        while let next = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp], until: Date(),
                                         inMode: .default, dequeue: true) {
            NSApp.sendEvent(next)
        }
    }
}
