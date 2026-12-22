import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class HostComponentBehaviorTests: XCTestCase {
    func testButtonClicksReleaseInsideAndIgnoreDragOut() throws {
        for makeButton in buttonFactories {
            var presses = 0
            let button = makeButton { presses += 1 }
            let window = mount(button)
            defer { window.close() }
            try click(button, releaseInside: true)
            XCTAssertEqual(presses, 1)
            try click(button, releaseInside: false)
            XCTAssertEqual(presses, 1)
        }
    }

    func testDisabledButtonsIgnoreMouseKeyboardAndAccessibilityPress() throws {
        for makeButton in buttonFactories {
            var presses = 0
            let button = makeButton { presses += 1 }
            let window = mount(button)
            defer { window.close() }
            button.keyEquivalent = "x"
            button.keyEquivalentModifierMask = []
            button.isEnabled = false
            try click(button, releaseInside: true)
            button.keyDown(with: try key(" ", code: 49, window: window))
            XCTAssertFalse(button.performKeyEquivalent(with: try key("x", code: 7, window: window)))
            _ = button.accessibilityPerformPress()
            XCTAssertEqual(presses, 0)
        }
    }

    func testSpacePressesFocusedButtons() throws {
        for makeButton in buttonFactories {
            var presses = 0
            let button = makeButton { presses += 1 }
            let window = mount(button)
            defer { window.close() }
            window.makeKeyAndOrderFront(nil)
            XCTAssertTrue(window.isKeyWindow)
            XCTAssertTrue(window.makeFirstResponder(button))
            XCTAssertTrue(window.firstResponder === button)
            window.sendEvent(try key(" ", code: 49, window: window))
            XCTAssertEqual(presses, 1)
        }
    }

    func testCapsuleShortcutsInKeyWindow() throws {
        var presses = 0
        let button = HostCapsuleButton(title: "Continue") { presses += 1 }
        let window = mount(button)
        defer { window.close() }
        window.makeKeyAndOrderFront(nil)
        XCTAssertTrue(window.isKeyWindow)
        button.shortcut = .defaultAction
        window.sendEvent(try key("\r", code: 36, window: window))
        XCTAssertEqual(presses, 1)
        button.shortcut = .cancelAction
        window.sendEvent(try key("\u{1B}", code: 53, window: window))
        XCTAssertEqual(presses, 2)
        button.shortcut = nil
        window.sendEvent(try key("\u{1B}", code: 53, window: window))
        XCTAssertEqual(presses, 2)
    }

    func testCapsulePressedAppearanceAndReduceMotion() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: HostStyle.reduceMotionDefaultsKey)
        defer { defaults.set(previous, forKey: HostStyle.reduceMotionDefaultsKey) }
        let button = HostCapsuleButton(title: "Apply", action: {})
        let window = mount(button)
        defer { window.close() }
        let surface = try XCTUnwrap(button.subviews.first?.layer)

        defaults.set(false, forKey: HostStyle.reduceMotionDefaultsKey)
        button.highlight(true)
        XCTAssertEqual(surface.opacity, 0.8, accuracy: 0.001)
        XCTAssertEqual(surface.transform.m11, HostStyle.reduceMotion ? 1 : 0.97, accuracy: 0.001)
        button.highlight(false)
        XCTAssertEqual(surface.opacity, 1, accuracy: 0.001)
        XCTAssertEqual(surface.transform.m11, 1, accuracy: 0.001)

        defaults.set(true, forKey: HostStyle.reduceMotionDefaultsKey)
        button.highlight(true)
        XCTAssertEqual(surface.opacity, 0.8, accuracy: 0.001)
        XCTAssertEqual(surface.transform.m11, 1, accuracy: 0.001)
    }

    func testCircleHoverFillAndDisabledAppearance() throws {
        let button = HostCircleButton(icon: .pushPin, label: "Pin", action: {})
        let window = mount(button)
        defer { window.close() }
        let layer = try XCTUnwrap(button.layer)
        let event = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
                                                       timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        button.effectiveAppearance.performAsCurrentDrawingAppearance {
            XCTAssertEqual(layer.backgroundColor, HostStyle.quietFill(0.07).cgColor)
            button.mouseEntered(with: event)
            XCTAssertEqual(layer.backgroundColor, HostStyle.quietFill(0.12).cgColor)
            button.mouseExited(with: event)
            XCTAssertEqual(layer.backgroundColor, HostStyle.quietFill(0.07).cgColor)
            button.isEnabled = false
            button.mouseEntered(with: event)
            XCTAssertEqual(layer.backgroundColor, HostStyle.quietFill(0.07).cgColor)
            XCTAssertEqual(button.alphaValue, 0.45)
        }
    }

    func testTitleBarKeyViewLoop() throws {
        let titleBar = HostTitleBar(title: "Clipboard History", closeLabel: "Close")
        titleBar.pin = .init(isPinned: false, label: "Pin", help: "Pin")
        let window = mount(titleBar, size: NSSize(width: 300, height: 44))
        defer { window.close() }
        window.makeKeyAndOrderFront(nil)
        window.recalculateKeyViewLoop()
        let buttons = titleBar.subviews.compactMap { $0 as? HostCircleButton }
        let close = try XCTUnwrap(buttons.first { $0.label == "Close" })
        let pin = try XCTUnwrap(buttons.first { $0.label == "Pin" })
        XCTAssertFalse(close.acceptsFirstResponder)
        XCTAssertTrue(pin.acceptsFirstResponder)
        window.selectNextKeyView(nil)
        XCTAssertTrue(window.firstResponder === pin)
    }

    func testTitleBarUpdatesTextAndPinOnTheNextLayout() throws {
        let titleBar = HostTitleBar(title: "Clipboard History", closeLabel: "Close")
        titleBar.pin = .init(isPinned: false, label: "Pin", help: "Pin")
        let window = mount(titleBar, size: NSSize(width: 300, height: 66))
        defer { window.close() }
        let before = try render(titleBar)
        titleBar.title = "Emoji"
        titleBar.subtitle = "Search"
        titleBar.pin?.isPinned = true
        titleBar.layoutSubtreeIfNeeded()
        let dump = accessibilityDump(of: titleBar)
        XCTAssertTrue(dump.contains("AXHeading label=\"Emoji\""))
        XCTAssertTrue(dump.contains("AXStaticText value=\"Search\""))
        XCTAssertTrue(dump.contains("AXButton label=\"Pin\" help=\"Pin\""))
        let pin = try XCTUnwrap(titleBar.subviews.compactMap { $0 as? HostCircleButton }.first { $0.label == "Pin" })
        XCTAssertTrue(pin.isAccessibilitySelected())
        XCTAssertEqual(titleBar.intrinsicContentSize.height, 66)
        XCTAssertGreaterThan(try BoardPixelDifference(before, render(titleBar)).changedRatio, 0)
        titleBar.pin = nil
        titleBar.layoutSubtreeIfNeeded()
        XCTAssertNil(pin.superview)
        XCTAssertFalse(accessibilityDump(of: titleBar).contains("label=\"Pin\""))
    }

    func testLabelTextSizeUpdatesInOneLayout() throws {
        let label = HostLabel("Launch at Login")
        let root = NSView()
        let window = mount(root, size: NSSize(width: 400, height: 200))
        defer { window.close() }
        label.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            label.topAnchor.constraint(equalTo: root.topAnchor)
        ])
        root.layoutSubtreeIfNeeded()
        let before = label.frame.size
        root.updateHostEnvironment { $0.textScale = 1.5 }
        root.layoutSubtreeIfNeeded()
        // SwiftUI rounds a text's width up to the pixel grid: 97 points at
        // 1x, 96.5 at 2x.
        let width = label.pixelRounded(96.5, .up)
        XCTAssertEqual(before, NSSize(width: width, height: 16))
        XCTAssertGreaterThan(label.frame.width, before.width)
        XCTAssertEqual(label.frame.height, 24)
        XCTAssertEqual(label.frame.size, label.intrinsicContentSize)
    }

    func testLabelReportsWrappedFittingSizeBeforeLayout() {
        let label = HostLabel("This is a sentence that wraps over several lines at a width of one hundred and sixty points.")
        let column = NSView()
        let window = mount(column, size: NSSize(width: 160, height: 80))
        defer { window.close() }
        label.translatesAutoresizingMaskIntoConstraints = false
        column.addSubview(label)
        NSLayoutConstraint.activate([
            column.widthAnchor.constraint(equalToConstant: 160),
            label.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            label.topAnchor.constraint(equalTo: column.topAnchor),
            label.bottomAnchor.constraint(equalTo: column.bottomAnchor)
        ])
        XCTAssertEqual(label.frame, .zero)
        XCTAssertEqual(column.fittingSize, NSSize(width: 160, height: 64))
        column.frame.size = column.fittingSize
        column.layoutSubtreeIfNeeded()
        XCTAssertEqual(label.frame.size, NSSize(width: 160, height: 64))
    }

    private var buttonFactories: [(@escaping () -> Void) -> NSButton] {
        [
            { HostCircleButton(icon: .pushPin, label: "Pin", action: $0) },
            { HostCapsuleButton(title: "Continue", action: $0) }
        ]
    }

    private func mount(_ view: NSView, size: NSSize? = nil) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        view.frame = NSRect(origin: NSPoint(x: 30, y: 30), size: size ?? view.intrinsicContentSize)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func click(_ button: NSButton, releaseInside: Bool) throws {
        let window = try XCTUnwrap(button.window)
        let inside = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        let outside = button.convert(NSPoint(x: button.bounds.maxX + 20, y: button.bounds.midY), to: nil)
        func mouse(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil,
                                            eventNumber: 0, clickCount: 1, pressure: 1))
        }
        // The native cell tracks events after mouseDown in its own loop.
        window.orderFrontRegardless()
        NSApp.postEvent(try mouse(.leftMouseUp, at: releaseInside ? inside : outside), atStart: true)
        if !releaseInside {
            NSApp.postEvent(try mouse(.leftMouseDragged, at: outside), atStart: true)
        }
        NSApp.postEvent(try mouse(.leftMouseDown, at: inside), atStart: true)
        let down = try XCTUnwrap(NSApp.nextEvent(matching: .leftMouseDown, until: Date(),
                                                 inMode: .default, dequeue: true))
        NSApp.sendEvent(down)
    }

    private func key(_ characters: String, code: UInt16, window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: characters,
                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }
}
