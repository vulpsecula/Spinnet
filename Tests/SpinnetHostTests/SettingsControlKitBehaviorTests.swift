import AppKit
import QuartzCore
import XCTest
@testable import SpinnetHost

@MainActor
final class SettingsControlKitBehaviorTests: XCTestCase {
    func testButtonTrackingLeavesOtherWindowsEventsAndAppMonitorsAlone() throws {
        var presses = 0
        let button = PanelPillButton(title: "Install", prominent: true) { presses += 1 }
        let window = mount(button)
        defer { window.close() }
        let other = makeKeyboardWindow()
        defer { other.close() }
        let pending = try mouse(.leftMouseUp, on: XCTUnwrap(other.contentView), x: 1)
        NSApp.postEvent(pending, atStart: true)
        let monitor = try XCTUnwrap(NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            event.window === window ? nil : event
        })
        defer { NSEvent.removeMonitor(monitor) }

        try click(button)

        XCTAssertEqual(presses, 1)
        let remaining = NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true)
        XCTAssertEqual(remaining?.windowNumber, other.windowNumber)
        XCTAssertEqual(remaining?.locationInWindow, pending.locationInWindow)
    }

    func testButtonsFireOnceOnReleaseAndCancelDragOut() throws {
        for makeButton in buttonFactories {
            var presses = 0
            let button = makeButton { presses += 1 }
            let window = mount(button)
            defer { window.close() }
            XCTAssertTrue(button.acceptsFirstMouse(for: nil))
            try click(button)
            XCTAssertEqual(presses, 1, "\(type(of: button))")
            try click(button, releaseInside: false)
            XCTAssertEqual(presses, 1, "\(type(of: button))")
        }
    }

    func testButtonActivationDispatchesOnce() {
        for makeButton in buttonFactories {
            var presses = 0
            let button = makeButton { presses += 1 }
            let window = mount(button)
            defer { window.close() }
            button.performClick(nil)
            XCTAssertEqual(presses, 1, "\(type(of: button))")
        }
    }

    func testDisabledButtonsIgnoreMouseKeysAndAccessibility() throws {
        for makeButton in buttonFactories {
            var presses = 0
            let button = makeButton { presses += 1 }
            let window = mount(button)
            defer { window.close() }
            button.keyEquivalent = "x"
            button.keyEquivalentModifierMask = []
            button.isEnabled = false
            try click(button)
            button.keyDown(with: try key(" ", code: 49, in: window))
            XCTAssertFalse(button.performKeyEquivalent(with: try key("x", code: 7, in: window)))
            _ = button.accessibilityPerformPress()
            XCTAssertEqual(presses, 0, "\(type(of: button))")
        }
    }

    func testPanelPillUsesNativeGlassAtSpecHeights() throws {
        let pill = PanelPillButton(title: "Install", prominent: false, action: {})
        let compact = PanelPillButton(title: "Show", prominent: true, height: 22, action: {})
        let root = NSView()
        let window = mount(root, size: NSSize(width: 240, height: 140))
        defer { window.close() }
        for button in [pill, compact] {
            root.addSubview(button)
            XCTAssertTrue(button.generalDescendants(of: HostLabel.self).isEmpty, "\(type(of: button))")
        }
        XCTAssertEqual(pill.intrinsicContentSize.height, HostStyle.Settings.Control.sm)
        XCTAssertEqual(compact.intrinsicContentSize.height, HostStyle.Settings.Control.xs)
        compact.setAccessibilityLabel("Show More")
        for (button, words) in [(pill, "title=\"Install\""), (compact, "label=\"Show More\"")] {
            let dump = accessibilityDump(of: button)
            XCTAssertTrue(dump.hasPrefix("AXButton ") && dump.contains(words), dump)
        }
        guard #available(macOS 26.0, *) else { return }
        for button in [pill, compact] {
            XCTAssertEqual(button.bezelStyle, .glass, "\(type(of: button))")
            XCTAssertEqual(button.borderShape, .roundedRectangle, "\(type(of: button))")
        }
        XCTAssertEqual(pill.tintProminence, .automatic)
        pill.prominent = true
        XCTAssertEqual(pill.tintProminence, .primary)
    }

    func testSwitchMouseSpaceDisabledAndProgrammaticChanges() throws {
        var changes: [Bool] = []
        let control = GlassStateSwitch(label: "Enable Spinnet", offTitle: "Off", onTitle: "On", isOn: false) {
            changes.append($0)
        }
        let window = mount(control)
        defer { window.close() }
        XCTAssertTrue(control.acceptsFirstMouse(for: nil))
        XCTAssertEqual(control.accessibilityValue() as? Int, 0)
        try clickHalf(control, x: 0.25)
        XCTAssertEqual(changes, [])
        try clickHalf(control, x: 0.75, release: 1.2)
        XCTAssertEqual(changes, [])
        try clickHalf(control, x: 0.75)
        try clickHalf(control, x: 0.75)
        XCTAssertEqual(changes, [true])
        XCTAssertEqual(control.accessibilityValue() as? Int, 1)

        try pressKey(" ", code: 49, focused: control, in: window)
        XCTAssertEqual(changes, [true, false])
        control.isOn = true
        XCTAssertEqual(changes, [true, false])
        XCTAssertEqual(control.accessibilityValue() as? Int, 1)

        control.isEnabled = false
        try clickHalf(control, x: 0.25)
        control.keyDown(with: try key(" ", code: 49, in: window))
        XCTAssertFalse(control.accessibilityPerformPress())
        XCTAssertEqual(changes, [true, false])
    }

    func testSwitchSweepsOnceOnTransitionAndHonorsReduceMotion() throws {
        try withReduceMotion(false) {
            let control = GlassStateSwitch(label: "Enable Spinnet", offTitle: "Off", onTitle: "On", isOn: true, onChange: { _ in })
            let window = mount(control)
            defer { window.close() }
            let root = try XCTUnwrap(control.layer)
            XCTAssertNil(animation(named: "lightSweep", under: root))
            control.isOn = false
            XCTAssertNil(animation(named: "lightSweep", under: root))
            control.isOn = true
            if !HostStyle.reduceMotion {
                let sweep = try XCTUnwrap(animation(named: "lightSweep", under: root) as? CAAnimationGroup)
                XCTAssertEqual(sweep.duration, 0.7)
                XCTAssertEqual(sweep.repeatCount, 0)
                let begin = sweep.beginTime
                control.isOn = true
                XCTAssertEqual(animation(named: "lightSweep", under: root)?.beginTime, begin)
                XCTAssertNotNil(animation(named: "position", under: root))
            }
            control.isOn = false
            XCTAssertNil(animation(named: "lightSweep", under: root))

            withReduceMotion(true) {
                control.isOn = true
                XCTAssertNil(animation(named: "lightSweep", under: root))
            }
        }
    }

    func testSliderMouseDragAndProgrammaticChanges() throws {
        var changes: [TimeInterval] = []
        let slider = HostCapsuleSlider(value: 1, range: 1...3, step: 0.25) { changes.append($0) }
        let window = mount(slider, size: NSSize(width: 288, height: 24))
        defer { window.close() }
        XCTAssertTrue(slider.acceptsFirstMouse(for: nil))
        slider.mouseDown(with: try mouse(.leftMouseDown, on: slider, x: 13 + 262 * 0.42))
        XCTAssertEqual(changes, [1.75])
        slider.mouseDragged(with: try mouse(.leftMouseDragged, on: slider, x: 13 + 262 * 0.68))
        XCTAssertEqual(changes, [1.75, 2.25])
        slider.mouseDragged(with: try mouse(.leftMouseDragged, on: slider, x: 320))
        XCTAssertEqual(changes, [1.75, 2.25, 3])
        slider.mouseUp(with: try mouse(.leftMouseUp, on: slider, x: 320))
        slider.mouseDragged(with: try mouse(.leftMouseDragged, on: slider, x: 0))
        XCTAssertEqual(slider.value, 3)
        slider.value = 1.25
        XCTAssertEqual(changes, [1.75, 2.25, 3])

        slider.isEnabled = false
        slider.mouseDown(with: try mouse(.leftMouseDown, on: slider, x: 100))
        slider.mouseDragged(with: try mouse(.leftMouseDragged, on: slider, x: 200))
        slider.keyDown(with: try key("\u{F703}", code: 124, in: window))
        XCTAssertFalse(slider.accessibilityPerformIncrement())
        XCTAssertFalse(slider.accessibilityPerformDecrement())
        XCTAssertEqual(slider.value, 1.25)
        XCTAssertEqual(changes, [1.75, 2.25, 3])
    }

    func testSliderArrowKeysAndAccessibilityValueAndLimits() throws {
        var changes: [TimeInterval] = []
        let slider = HostCapsuleSlider(value: 2, range: 1...3, step: 0.5) { changes.append($0) }
        let window = mount(slider, size: NSSize(width: 288, height: 24))
        defer { window.close() }
        XCTAssertEqual(slider.accessibilityRole(), .slider)
        XCTAssertTrue(accessibilityDump(of: slider).contains("AXSlider value=\"2\""))
        XCTAssertEqual(slider.accessibilityMinValue() as? Double, 1)
        XCTAssertEqual(slider.accessibilityMaxValue() as? Double, 3)
        try pressKey("\u{F703}", code: 124, focused: slider, in: window)
        try pressKey("\u{F700}", code: 126, focused: slider, in: window)
        XCTAssertTrue(slider.accessibilityPerformIncrement())
        XCTAssertEqual(slider.accessibilityValue() as? Double, 3)
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        try pressKey("\u{F702}", code: 123, focused: slider, in: window)
        try pressKey("\u{F701}", code: 125, focused: slider, in: window)
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        XCTAssertEqual(slider.accessibilityValue() as? Double, 1)
        XCTAssertEqual(changes, [2.5, 3, 2.5, 2, 1.5, 1])
    }

    func testSliderStopsIncludeBothEndsAndCatchValuesBetweenThem() throws {
        var changes: [TimeInterval] = []
        let slider = HostCapsuleSlider(value: 0.25, range: 0.25...1, step: 0.1) { changes.append($0) }
        let window = mount(slider, size: NSSize(width: 288, height: 24))
        defer { window.close() }
        XCTAssertEqual(slider.stops, [0.25, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1])
        XCTAssertEqual(HostCapsuleSlider(value: 0, range: 0...1, step: 0.1, onChange: { _ in }).stops,
                       [0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1])

        slider.mouseDown(with: try mouse(.leftMouseDown, on: slider, x: 200))
        slider.mouseDragged(with: try mouse(.leftMouseDragged, on: slider, x: 0))
        XCTAssertEqual(changes.last, 0.25, "Dragging back reaches an end that is not a multiple of the step")

        slider.value = 0.35
        XCTAssertEqual(slider.value, 0.35)
        XCTAssertTrue(slider.accessibilityPerformIncrement())
        XCTAssertEqual(slider.value, 0.4)
        slider.value = 0.35
        XCTAssertTrue(slider.accessibilityPerformDecrement())
        XCTAssertEqual(slider.value, 0.3)
    }

    func testSliderThumbFollowsThePointerBetweenStopsAndGlidesToTheNearest() throws {
        try withReduceMotion(false) {
            var changes: [TimeInterval] = []
            let slider = HostCapsuleSlider(value: 0, range: 0...1, step: 0.1) { changes.append($0) }
            let window = mount(slider, size: NSSize(width: 288, height: 20))
            defer { window.close() }
            func x(_ fraction: CGFloat) -> CGFloat { 10 + 268 * fraction }
            @MainActor func settle() {
                let limit = Date().addingTimeInterval(5)
                while slider.isGliding, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            }

            slider.mouseDown(with: try mouse(.leftMouseDown, on: slider, x: x(0.5)))
            XCTAssertEqual(slider.value, 0.5)
            XCTAssertLessThan(slider.shownPlace, 0.1, "A click starts the thumb from where it was")
            settle()
            XCTAssertEqual(slider.shownPlace, 0.5, accuracy: 0.001)

            slider.mouseDragged(with: try mouse(.leftMouseDragged, on: slider, x: x(0.53)))
            XCTAssertEqual(slider.shownPlace, 0.53, accuracy: 0.001, "Between stops the thumb stays under the pointer")
            slider.mouseDragged(with: try mouse(.leftMouseDragged, on: slider, x: x(0.57)))
            XCTAssertEqual(slider.shownPlace, 0.57, accuracy: 0.001)
            XCTAssertEqual(changes, [0.5, 0.6])
            slider.mouseUp(with: try mouse(.leftMouseUp, on: slider, x: x(0.57)))
            XCTAssertEqual(slider.shownPlace, 0.57, accuracy: 0.001, "Letting go does not jump")
            settle()
            XCTAssertEqual(slider.shownPlace, 0.6, accuracy: 0.001)

            XCTAssertTrue(slider.accessibilityPerformIncrement())
            XCTAssertEqual(slider.shownPlace, 0.6, accuracy: 0.001)
            settle()
            XCTAssertEqual(slider.shownPlace, 0.7, accuracy: 0.001)
            slider.value = 0.2
            XCTAssertEqual(slider.shownPlace, 0.2, accuracy: 0.001)
        }
    }

    func testSegmentsCallsOnceAndExposesSelectedButton() throws {
        var changes: [Int] = []
        let control = CapsuleSegmentedControl(titles: ["Left", "Centre", "Right"], selectedIndex: 0) {
            changes.append($0)
        }
        let window = mount(control, size: NSSize(width: 240, height: 26))
        defer { window.close() }
        let buttons = try XCTUnwrap(control.accessibilityChildren() as? [NSButton])
        XCTAssertEqual(buttons.map(\.title), ["Left", "Centre", "Right"])
        XCTAssertEqual(buttons.map { $0.isAccessibilitySelected() }, [true, false, false])
        XCTAssertTrue(buttons.allSatisfy { $0.acceptsFirstMouse(for: nil) })
        buttons[0].performClick(nil)
        XCTAssertEqual(changes, [])
        buttons[1].performClick(nil)
        buttons[1].performClick(nil)
        XCTAssertEqual(changes, [1])
        XCTAssertEqual(buttons.map { $0.isAccessibilitySelected() }, [false, true, false])
        control.selectedIndex = 2
        XCTAssertEqual(changes, [1])
        XCTAssertEqual(buttons.map { $0.isAccessibilitySelected() }, [false, false, true])
        buttons[0].isEnabled = false
        try click(buttons[0])
        XCTAssertTrue(window.makeFirstResponder(nil))
        buttons[0].keyDown(with: try key(" ", code: 49, in: window))
        XCTAssertEqual(changes, [1])
    }

    func testSegmentTitlesKeepClearOfTheThumbsEdges() throws {
        for titles in [["Icon and Name", "Icon Only"], ["Right Click", "Alternate Ring"], ["图标和名称", "仅图标"], ["Off", "3", "4", "5"]] {
            for index in titles.indices {
                let control = CapsuleSegmentedControl(titles: titles, selectedIndex: index) { _ in }
                for width in [control.intrinsicContentSize.width, 210] {
                    let window = mount(control, size: NSSize(width: width, height: 28))
                    defer { window.close() }
                    control.layoutSubtreeIfNeeded()
                    for button in try XCTUnwrap(control.accessibilityChildren() as? [NSButton]) {
                        button.layoutSubtreeIfNeeded()
                        let label = try XCTUnwrap(button.subviews.compactMap { $0 as? HostLabel }.first)
                        XCTAssertGreaterThanOrEqual(label.frame.minX, 5.5, "\(button.title) at \(width)")
                        XCTAssertLessThanOrEqual(label.frame.maxX, button.bounds.width - 5.5, "\(button.title) at \(width)")
                        XCTAssertEqual(label.style.size, 12, "\(button.title) shrank at \(width)")
                    }
                }
            }
        }
    }

    func testASlidingPartFadesInsteadUnderReduceMotion() throws {
        let defaults = UserDefaults.standard, previous = defaults.object(forKey: HostStyle.reduceMotionDefaultsKey)
        defer { defaults.set(previous, forKey: HostStyle.reduceMotionDefaultsKey) }
        func animations(in layer: CALayer?) -> [CAAnimation] {
            guard let layer else { return [] }
            return (layer.animationKeys() ?? []).compactMap(layer.animation(forKey:)) + (layer.sublayers ?? []).flatMap(animations)
        }
        for reduces in [true, false] {
            defaults.set(reduces, forKey: HostStyle.reduceMotionDefaultsKey)
            if !reduces, HostStyle.reduceMotion { continue }
            let segments = CapsuleSegmentedControl(titles: ["Left", "Centre", "Right"], selectedIndex: 0) { _ in }
            let toggle = GlassStateSwitch(label: "Spinnet", offTitle: "Off", onTitle: "On", isOn: false) { _ in }
            for (control, move) in [(segments as NSView, { segments.selectedIndex = 2 }), (toggle, { toggle.isOn = true })] {
                let window = mount(control, size: NSSize(width: 240, height: 44))
                defer { window.close() }
                move()
                let found = animations(in: control.layer), keys = found.compactMap { ($0 as? CAPropertyAnimation)?.keyPath }
                XCTAssertEqual(keys.contains("position"), !reduces, "\(type(of: control))")
                XCTAssertEqual(found.contains { $0 is CATransition }, reduces, "\(type(of: control))")
            }
        }
    }

    func testSegmentMouseReleaseChoosesOnlyThePressedTitle() throws {
        var changes: [Int] = []
        let control = CapsuleSegmentedControl(titles: ["Left", "Centre", "Right"], selectedIndex: 0) {
            changes.append($0)
        }
        let window = mount(control, size: NSSize(width: 240, height: 26))
        defer { window.close() }
        let buttons = try XCTUnwrap(control.accessibilityChildren() as? [NSButton])
        try click(buttons[0])
        try click(buttons[1], releaseInside: false)
        XCTAssertEqual(changes, [])
        try click(buttons[1])
        try click(buttons[1])
        XCTAssertEqual(changes, [1])
    }

    private var buttonFactories: [(@escaping () -> Void) -> NSButton] {
        [
            { PanelPillButton(title: "Install", prominent: true, action: $0) },
            { PanelPillButton(title: "Cancel", prominent: false, action: $0) },
            { RestartSpinnetLinkButton(action: $0) }
        ]
    }

    private func mount(_ view: NSView, size: NSSize? = nil) -> NSWindow {
        let window = makeKeyboardWindow()
        window.contentView?.addSubview(view)
        view.frame = NSRect(origin: NSPoint(x: 30, y: 30), size: size ?? view.intrinsicContentSize)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func clickHalf(_ control: GlassStateSwitch, x: CGFloat, release: CGFloat? = nil) throws {
        control.mouseDown(with: try mouse(.leftMouseDown, on: control, x: x * control.bounds.width))
        control.mouseUp(with: try mouse(.leftMouseUp, on: control, x: (release ?? x) * control.bounds.width))
    }

    private func mouse(_ type: NSEvent.EventType, on view: NSView, x: CGFloat) throws -> NSEvent {
        let point = view.convert(NSPoint(x: x, y: view.bounds.midY), to: nil)
        let window = try XCTUnwrap(view.window)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                               clickCount: 1, pressure: 1))
    }

    private func key(_ characters: String, code: UInt16, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: characters,
                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    private func pressKey(_ characters: String, code: UInt16, focused view: NSView, in window: NSWindow) throws {
        XCTAssertTrue(window.makeFirstResponder(view))
        XCTAssertTrue(window.firstResponder === view)
        window.firstResponder?.keyDown(with: try key(characters, code: code, in: window))
    }

    private func withReduceMotion(_ enabled: Bool, _ updates: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let key = HostStyle.reduceMotionDefaultsKey
        let previous = defaults.object(forKey: key)
        defaults.set(enabled, forKey: key)
        defer { defaults.set(previous, forKey: key) }
        try updates()
    }

    private func animation(named name: String, under layer: CALayer) -> CAAnimation? {
        layer.animation(forKey: name) ?? layer.sublayers?.lazy.compactMap { self.animation(named: name, under: $0) }.first
    }
}

