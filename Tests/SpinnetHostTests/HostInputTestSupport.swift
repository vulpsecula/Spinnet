import AppKit
import SpinnetWindowing
import XCTest

/// Clicks and keys as macOS delivers them, without Spinnet becoming the front
/// App: tests run in the background and must not take the user's focus.
extension XCTestCase {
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

    /// Clicks the middle of `view`, or presses there and lets go outside it.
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
