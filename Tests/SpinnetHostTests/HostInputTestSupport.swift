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

    /// Presses at the first of `points` (in the window), drags through the
    /// others and releases at the last. Every event goes through the App:
    /// AppKit's controls follow a press either in a loop of their own, which
    /// reads the queue, or by gesture recognizers, which need each event sent.
    @MainActor
    func press(_ points: [NSPoint], in window: NSWindow) throws {
        waitForMouseRelease()
        window.orderFrontRegardless()
        let first = try XCTUnwrap(points.first), last = try XCTUnwrap(points.last)
        try post(.leftMouseDown, at: first, in: window)
        for point in points.dropFirst() { try post(.leftMouseDragged, at: point, in: window) }
        try post(.leftMouseUp, at: last, in: window)
        while let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp], until: Date(),
                                          inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
    }

    @MainActor
    func click(_ view: NSView, releaseInside: Bool = true) throws {
        let inside = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let outside = view.convert(NSPoint(x: view.bounds.maxX + 20, y: view.bounds.midY), to: nil)
        try press(releaseInside ? [inside] : [inside, outside], in: XCTUnwrap(view.window))
    }

    @MainActor
    private func post(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) throws {
        NSApp.postEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1)), atStart: false)
    }
}

extension NSWindow {
    /// Presses a key in this window. Users type only into the key window, and
    /// AppKit sends Space on a focused button to whichever window is key, not
    /// to the one that got the event. Other Apps can take that status from a
    /// test's window at any moment, so the window takes it back first.
    nonisolated func press(key event: NSEvent) {
        if !isKeyWindow { makeKey() }
        XCTAssertTrue(isKeyWindow, "Keys reach only the key window")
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
