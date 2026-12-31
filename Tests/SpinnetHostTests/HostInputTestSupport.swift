import AppKit
import SpinnetWindowing
import XCTest

/// Clicks and keys as macOS delivers them, without Spinnet becoming the front
/// App: tests run in the background and must not take the user's focus.
extension XCTestCase {
    // Synthetic events don't reset the system-wide mouse button state.
    // A real drag can suppress hover selection or interrupt a control tracking a press.
    @MainActor
    func waitForMouseRelease(file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(5)
        while NSEvent.pressedMouseButtons != 0 && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(NSEvent.pressedMouseButtons, 0, "A held mouse button prevents hover selection", file: file, line: line)
    }

    /// A window that takes the keyboard while another App is in front. An
    /// ordinary window becomes key only in the front App.
    @MainActor
    func makeKeyboardWindow(size: NSSize = NSSize(width: 420, height: 260)) -> NSWindow {
        _ = NSApplication.shared
        let window = HostPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @MainActor
    func press(_ points: [NSPoint], in window: NSWindow) throws {
        waitForMouseRelease()
        window.orderFrontRegardless()
        try deliverPress(points, in: window, send: NSApp.sendEvent)
    }

    @MainActor
    func drag(_ slider: NSSlider, to x: CGFloat) throws {
        let window = try XCTUnwrap(slider.window)
        window.contentView?.layoutSubtreeIfNeeded()
        slider.scrollToVisible(slider.bounds)

        let original = try XCTUnwrap(slider.cell as? NSSliderCell)
        let cell = SliderDragCell()
        cell.minValue = original.minValue
        cell.maxValue = original.maxValue
        cell.doubleValue = original.doubleValue
        cell.numberOfTickMarks = original.numberOfTickMarks
        cell.isContinuous = original.isContinuous
        cell.target = original.target
        cell.action = original.action
        cell.endX = x
        slider.cell = cell
        defer {
            original.doubleValue = cell.doubleValue
            slider.cell = original
        }
        let knob = cell.knobRect(flipped: slider.isFlipped)
        XCTAssertFalse(knob.isEmpty, "The native thumb must have a frame")
        let start = NSPoint(x: knob.midX, y: knob.midY)
        XCTAssertTrue(slider.visibleRect.contains(start))
        XCTAssertTrue(slider.visibleRect.contains(NSPoint(x: x, y: start.y)))
        slider.mouseDown(with: try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: slider.convert(start, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
    }

    @MainActor
    func click(_ button: NSButton, releaseInside: Bool = true) throws {
        let window = try XCTUnwrap(button.window)
        window.orderFrontRegardless()
        window.contentView?.layoutSubtreeIfNeeded()
        let inside = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let outside = button.convert(NSPoint(x: button.bounds.maxX + 20, y: button.bounds.midY), to: nil)
        // App-wide dismissal monitors must not swallow another window's button test.
        try deliverPress(releaseInside ? [inside] : [inside, outside], in: window, send: window.sendEvent)
    }

    @MainActor
    private static var pressNumber = 0

    @MainActor
    private func deliverPress(_ points: [NSPoint], in window: NSWindow, send: (NSEvent) -> Void) throws {
        Self.pressNumber = Self.pressNumber % Int(Int16.max) + 1
        let number = Self.pressNumber
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: number, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1))
        }
        var events = [try mouse(.leftMouseDown, XCTUnwrap(points.first))]
        for point in points.dropFirst() { events.append(try mouse(.leftMouseDragged, point)) }
        events.append(try mouse(.leftMouseUp, XCTUnwrap(points.last)))

        // Native tracking loops can consume drag and release. The queue copies events,
        // so identify the ones still needed by gesture recognizers by their press number.
        for event in events.reversed() { NSApp.postEvent(event, atStart: true) }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        while let next = NSApp.nextEvent(matching: mask, until: Date(), inMode: .default, dequeue: false),
              next.windowNumber == window.windowNumber, next.eventNumber == number {
            send(try XCTUnwrap(NSApp.nextEvent(matching: mask, until: Date(), inMode: .default, dequeue: true)))
        }
    }
}

// Keep mouseDown and AppKit's thumb tracking, without depending on the
// background window's event queue to deliver a drag before the release.
private final class SliderDragCell: NSSliderCell {
    var endX: CGFloat = 0

    override func trackMouse(with event: NSEvent, in cellFrame: NSRect,
                             of controlView: NSView, untilMouseUp flag: Bool) -> Bool {
        let start = controlView.convert(event.locationInWindow, from: nil)
        let end = NSPoint(x: endX, y: start.y)
        guard let slider = controlView as? NSSlider, startTracking(at: start, in: slider) else { return false }
        defer { stopTracking(last: start, current: end, in: slider, mouseIsUp: true) }
        guard continueTracking(last: start, current: end, in: slider) else { return false }
        return slider.sendAction(slider.action, to: slider.target)
    }
}

extension NSWindow {
    /// Presses a key in this window. Users type only into the key window, and
    /// AppKit sends Space on a focused button to whichever window is key, not
    /// to the one that got the event. Other Apps can take that status from a
    /// test's window at any moment, so the window takes it back first.
    func press(key event: NSEvent) {
        if !isKeyWindow { makeKey() }
        guard isKeyWindow else { return XCTFail("Keys reach only the key window") }
        // A native pop-up menu waits for a real selection or dismissal.
        if firstResponder is NSPopUpButton, [36, 49, 76].contains(event.keyCode) {
            return XCTFail("Unexpected pop-up button focus before Return or Space")
        }
        sendEvent(event)
    }
}

/// A pointer that rests on a window while the views under it move.
///
/// A window in a test run takes no mouse events, so AppKit follows no pointer
/// over it. `follow()` does what AppKit does each time views have moved: it
/// has them bring their tracking areas up to date, then tells each area that
/// the pointer left it or came over it since the last time. It is silent
/// where AppKit (seen on macOS 27) is:
/// - An area its view removed is not told that the pointer left.
/// - Nor is the area of a view that was taken out of the window, here one that
///   is no longer in the same views. If the pointer is over that area again,
///   as it was the last time, the area hears nothing until it is elsewhere.
@MainActor
final class RestingPointer {
    private struct Target {
        let area: NSTrackingArea
        let path: [NSView]
        var view: NSView { path[0] }
    }

    private let window: NSWindow
    private let location: NSPoint
    private var under: [Target] = []
    private var entered: [Target] = []

    init(over view: NSView) throws {
        window = try XCTUnwrap(view.window)
        location = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    func isOver(_ view: NSView) -> Bool {
        // A view that does not clip has a visible rect larger than itself.
        view.visibleRect.intersection(view.bounds).contains(view.convert(location, from: nil))
    }

    /// Call after anything under the pointer moved.
    func follow() throws {
        let content = try XCTUnwrap(window.contentView)
        content.layoutSubtreeIfNeeded()
        let views = tree(content)
        views.forEach { $0.updateTrackingAreas() }
        let before = under
        under = views.filter(isOver).flatMap(targets)
        entered.removeAll { target in !targets(target.view).contains { $0.area === target.area && $0.path == target.path } }
        for target in entered where !under.contains(where: { $0.area === target.area }) {
            target.view.mouseExited(with: try event(.mouseExited))
        }
        entered.removeAll { target in !under.contains { $0.area === target.area } }
        for target in under where !before.contains(where: { $0.area === target.area }) {
            entered.append(target)
            target.view.mouseEntered(with: try event(.mouseEntered))
        }
    }

    private func targets(_ view: NSView) -> [Target] {
        view.trackingAreas.filter { $0.owner === view && $0.options.contains([.mouseEnteredAndExited, .inVisibleRect]) }
            .map { Target(area: $0, path: Array(sequence(first: view, next: \.superview))) }
    }

    private func tree(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(tree) }

    private func event(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.enterExitEvent(with: type, location: location, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    }
}
