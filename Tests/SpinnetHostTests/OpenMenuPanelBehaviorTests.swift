import SpinnetTestSupport
import AppKit
import Carbon
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class OpenMenuPanelBehaviorTests: XCTestCase {
    func testHoverAndClickRedirectTheColumnSpringFromItsCurrentWidth() throws {
        let fixture = OpenMenuFixture()
        let panel = fixture.panel()
        let window = mount(panel)
        defer { window.close() }
        let mouse = panel.columns[0]
        let keyboard = panel.columns[1]
        let trackpad = panel.columns[2]
        XCTAssertEqual(mouse.frame.width, OpenMenuPanel.openWidth)

        let entered = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
                                                           timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: 0, trackingNumber: 0, userData: nil))
        keyboard.mouseEntered(with: entered)
        XCTAssertEqual(panel.open, .keyboard)
        XCTAssertEqual(keyboard.frame.width, OpenMenuPanel.closedWidth)
        wait(0.08)
        panel.layoutSubtreeIfNeeded()
        let intermediate = keyboard.frame.width
        XCTAssertGreaterThan(intermediate, OpenMenuPanel.closedWidth)
        XCTAssertLessThan(intermediate, OpenMenuPanel.openWidth)

        trackpad.mouseDown(with: try click(window))
        panel.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.open, .trackpad)
        XCTAssertEqual(keyboard.frame.width, intermediate, accuracy: 1)
        wait(0.85)
        panel.layoutSubtreeIfNeeded()
        XCTAssertEqual(trackpad.frame.width, OpenMenuPanel.openWidth)
        XCTAssertEqual(keyboard.frame.width, OpenMenuPanel.closedWidth)
        XCTAssertTrue(allViews(in: panel).allSatisfy { !$0.hasAmbiguousLayout })
    }

    func testLeavingReturningDraggingAndDetaching() {
        var closes = 0
        var pressed = 0
        let fixture = OpenMenuFixture()
        let panel = fixture.panel(onPointerLeft: { closes += 1 }, pressedMouseButtons: { pressed })
        let window = mount(panel)
        defer { window.close() }
        panel.pointerInWindow = { NSPoint(x: -500, y: -500) }

        panel.pointerMoved(inside: true)
        panel.pointerMoved(inside: false)
        XCTAssertEqual(closes, 0)
        waitForClose { closes == 1 }
        XCTAssertEqual(closes, 1)

        panel.pointerMoved(inside: false)
        panel.pointerMoved(inside: true)
        wait(OpenMenuPanel.leaveDelay + 0.05)
        XCTAssertEqual(closes, 1)

        pressed = 1
        panel.pointerMoved(inside: false)
        wait(OpenMenuPanel.leaveDelay + 0.1)
        XCTAssertEqual(closes, 1)
        pressed = 0
        waitForClose { closes == 2 }
        XCTAssertEqual(closes, 2)

        panel.pointerMoved(inside: false)
        panel.removeFromSuperview()
        wait(OpenMenuPanel.leaveDelay + 0.05)
        XCTAssertEqual(closes, 2)
    }

    func testPointingFromColumnToColumnKeepsThePanelsHeight() throws {
        var closes = 0
        let fixture = OpenMenuFixture()
        let panel = fixture.panel(onPointerLeft: { closes += 1 })
        let window = mount(panel)
        defer { window.close() }
        var pointer = NSPoint.zero
        panel.pointerInWindow = { pointer }
        let height = panel.intrinsicContentSize.height
        let entered = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
                                                           timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                           eventNumber: 0, trackingNumber: 0, userData: nil))
        panel.pointerMoved(inside: true)
        for column in [panel.columns[1], panel.columns[2], panel.columns[0], panel.columns[1]] {
            column.mouseEntered(with: entered)
            panel.layoutSubtreeIfNeeded()
            XCTAssertEqual(panel.intrinsicContentSize.height, height, "\(column.kind) changed the panel's height")
            XCTAssertEqual(column.frame.maxY, panel.columns[0].frame.maxY)
        }

        pointer = panel.convert(NSPoint(x: panel.columns[1].frame.midX, y: height + 40), to: nil)
        panel.pointerMoved(inside: false)
        waitForClose { closes == 1 }
        XCTAssertEqual(closes, 1, "Nothing shrank, so leaving closes the panel")
    }

    func testAnExitWithThePointerStillOverThePanelKeepsItOpen() throws {
        var closes = 0
        let fixture = OpenMenuFixture()
        let panel = fixture.panel(onPointerLeft: { closes += 1 })
        let window = mount(panel)
        defer { window.close() }
        let keyboard = panel.columns[1]
        var pointer = panel.convert(NSPoint(x: keyboard.frame.midX, y: keyboard.frame.midY), to: nil)
        panel.pointerInWindow = { pointer }
        panel.pointerMoved(inside: true)
        panel.pointerMoved(inside: false)
        wait(2 * OpenMenuPanel.leaveDelay + 0.1)
        XCTAssertEqual(closes, 0, "The pointer never left the panel")

        pointer = panel.convert(NSPoint(x: -40, y: keyboard.frame.midY), to: nil)
        panel.pointerMoved(inside: false)
        waitForClose { closes == 1 }
        XCTAssertEqual(closes, 1)
    }

    func testLeavingClosesThePanelOnceAfterTheMainThreadWasBusy() {
        var closes = 0
        let fixture = OpenMenuFixture()
        let panel = fixture.panel(onPointerLeft: { closes += 1 })
        let window = mount(panel)
        defer { window.close() }
        panel.pointerInWindow = { NSPoint(x: -500, y: -500) }
        panel.pointerMoved(inside: true)
        panel.pointerMoved(inside: false)
        DispatchQueue.main.async { Thread.sleep(forTimeInterval: 3 * OpenMenuPanel.leaveDelay) }
        waitForClose { closes == 1 }
        XCTAssertEqual(closes, 1)
    }

    func testEscapeAndEnableActions() throws {
        var exits = 0
        var enables = 0
        let fixture = OpenMenuFixture()
        let panel = fixture.panel(onEnable: { enables += 1 }, onExit: { exits += 1 })
        let window = mount(panel)
        defer { window.close() }
        XCTAssertTrue(panel.performKeyEquivalent(with: try key(kVK_Escape, "\u{1b}", window: window)))
        XCTAssertEqual(exits, 1)
        let button = try XCTUnwrap(allViews(in: panel).compactMap { $0 as? PanelPillButton }.first)
        button.performClick(nil)
        XCTAssertEqual(enables, 1)
    }

    func testEscapeClosesTheNativePanelInSettings() throws {
        _ = NSApplication.shared
        let domain = TestDefaults.suite("SpinnetHostTests.OpenMenu.Escape")
        let defaults = TestDefaults.open(domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        let controller = SettingsWindowController(editor: try makeEditor(), defaults: defaults)
        defer { controller.close() }
        controller.present()
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        controller.model.isOpenMenuPanelOpen = true
        root.layoutSubtreeIfNeeded()

        let panel = try XCTUnwrap(allViews(in: root).compactMap { $0 as? OpenMenuPanelView }.first)
        XCTAssertTrue(window.makeFirstResponder(panel))
        window.sendEvent(try key(kVK_Escape, "\u{1b}", window: window))
        XCTAssertFalse(controller.model.isOpenMenuPanelOpen)
    }

    func testTriggerControlsAndCaptureSession() throws {
        var captureStates: [Bool] = []
        var session: MouseButtonCaptureSession?
        let fixture = OpenMenuFixture()
        let panel = fixture.panel(onMouseCaptureChanged: { isRecording, active in
            captureStates.append(isRecording)
            session = active
        })
        let window = mount(panel)
        defer { window.close() }

        let mouseViews = allViews(in: panel.columns[0])
        let recorder = try XCTUnwrap(mouseViews.compactMap { $0 as? MouseButtonCaptureView }.first)
        recorder.mouseDown(with: try click(window))
        XCTAssertEqual(captureStates, [true])
        session?.capture(4)
        XCTAssertEqual(captureStates, [true, false])
        XCTAssertEqual(fixture.trigger.mouseButton, 4)
        let mouseSwitch = try XCTUnwrap(mouseViews.compactMap { $0 as? NSSwitch }.first)
        flip(mouseSwitch)
        XCTAssertEqual(fixture.trigger.mouseClickDragEnabled, mouseSwitch.state == .on)
        let mouseSlider = try XCTUnwrap(mouseViews.compactMap { $0 as? HostCapsuleSlider }.first)
        let initialMouseDelay = fixture.trigger.mouseOpeningDelay
        XCTAssertTrue(mouseSlider.accessibilityPerformIncrement())
        XCTAssertEqual(fixture.trigger.mouseOpeningDelay, initialMouseDelay + OpenMenuDelayRowView.step, accuracy: 0.0001)

        panel.columns[2].mouseDown(with: try click(window))
        let trackpadViews = allViews(in: panel.columns[2])
        let trackpadSwitch = try XCTUnwrap(trackpadViews.compactMap { $0 as? NSSwitch }.first)
        let trackpadSlider = try XCTUnwrap(trackpadViews.compactMap { $0 as? HostCapsuleSlider }.first)
        XCTAssertTrue(trackpadSwitch.isHiddenOrHasHiddenAncestor, "How it opens shows once it is set")
        XCTAssertTrue(trackpadSlider.isHiddenOrHasHiddenAncestor)
        let fingers = try XCTUnwrap(trackpadViews.compactMap { $0 as? CapsuleSegmentedControl }.first)
        let segments = fingers.subviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(segments.count, TrackpadTrigger.allCases.count)
        for (segment, trigger) in zip(segments.dropFirst(), TrackpadTrigger.allCases.dropFirst()) {
            segment.performClick(nil)
            XCTAssertEqual(fixture.trigger.trackpadTrigger, trigger)
        }
        panel.layoutSubtreeIfNeeded()
        wait(0.02)
        XCTAssertFalse(trackpadSwitch.isHiddenOrHasHiddenAncestor)
        XCTAssertFalse(trackpadSlider.isHiddenOrHasHiddenAncestor)
        flip(trackpadSwitch)
        XCTAssertEqual(fixture.trigger.trackpadClickDragEnabled, trackpadSwitch.state == .on)
        let initialTrackpadDelay = fixture.trigger.trackpadOpeningDelay
        XCTAssertTrue(trackpadSlider.accessibilityPerformIncrement())
        XCTAssertEqual(initialTrackpadDelay, 0.25)
        XCTAssertEqual(fixture.trigger.trackpadOpeningDelay, 0.3)
        XCTAssertTrue(trackpadSlider.accessibilityPerformDecrement())
        XCTAssertEqual(fixture.trigger.trackpadOpeningDelay, 0.25, "The shortest rest stays reachable")

        panel.columns[0].mouseDown(with: try click(window))
        recorder.mouseDown(with: try click(window))
        panel.removeFromSuperview()
        XCTAssertEqual(captureStates, [true, false, true, false])
        XCTAssertFalse(recorder.isRecording)
    }

    func testKeyboardTakesFocusAndKeepsIncompleteShortcutUntilItCanBeSaved() throws {
        let fixture = OpenMenuFixture()
        let panel = fixture.panel()
        let window = mount(panel)
        defer { window.close() }
        let row = try XCTUnwrap(allViews(in: panel).compactMap { $0 as? OpenMenuShortcutRowView }.first)
        let field = row.shortcut
        XCTAssertFalse(field.wantsKeyboard)
        XCTAssertFalse(accessibilityDump(of: panel).contains("Keyboard shortcut"))

        panel.columns[1].mouseDown(with: try click(window))
        wait(0.08)
        XCTAssertTrue(field.wantsKeyboard)
        XCTAssertTrue(window.firstResponder === field)
        XCTAssertTrue(field.isRecording)
        XCTAssertTrue(accessibilityDump(of: panel).contains("Keyboard shortcut"))

        field.keyDown(with: try key(kVK_ANSI_K, "k", window: window))
        wait(0.02)
        XCTAssertNil(fixture.trigger.keyboardShortcut)
        XCTAssertEqual(field.keyLabel, "K")
        let modifier = try XCTUnwrap(field.accessibilityCustomActions()?.first)
        XCTAssertTrue(modifier.handler?() == true)
        XCTAssertEqual(fixture.trigger.keyboardShortcut?.modifiers, UInt32(controlKey))
        XCTAssertEqual(fixture.trigger.keyboardShortcut?.keyCode, UInt32(kVK_ANSI_K))

        field.flagsChanged(with: try key(kVK_Option, "", window: window, flags: .option, type: .flagsChanged))
        wait(0.02)
        XCTAssertEqual(field.modifiers, UInt32(optionKey))
        field.flagsChanged(with: try key(kVK_Option, "", window: window, type: .flagsChanged))
        XCTAssertEqual(fixture.trigger.keyboardShortcut?.modifiers, UInt32(optionKey))
        field.keyDown(with: try key(kVK_ANSI_J, "j", window: window, flags: .shift))
        XCTAssertEqual(fixture.trigger.keyboardShortcut?.modifiers, UInt32(shiftKey))
        XCTAssertEqual(fixture.trigger.keyboardShortcut?.keyCode, UInt32(kVK_ANSI_J))

        wait(0.02)
        row.clear.performClick(nil)
        wait(0.02)
        XCTAssertNil(fixture.trigger.keyboardShortcut)
        XCTAssertNil(field.keyLabel)
        XCTAssertEqual(field.modifiers, 0)
        XCTAssertFalse(row.clear.isEnabled)

        panel.columns[0].mouseDown(with: try click(window))
        XCTAssertFalse(field.wantsKeyboard)
        XCTAssertFalse(field.isRecording)
        XCTAssertFalse(accessibilityDump(of: panel).contains("Keyboard shortcut"))
    }

    func testDelayScaleNamesItsEndsAndMarksTheChosenStop() throws {
        let row = OpenMenuDelayRowView(title: "Rest for", note: "", range: MenuTriggerConfiguration.trackpadOpeningDelayRange) { _ in }
        let window = mount(row, size: NSSize(width: 288, height: row.height(at: 288)))
        defer { window.close() }
        func chosen() -> [String] {
            allViews(in: row).compactMap { $0 as? HostLabel }.filter { $0.textColor == HostStyle.accent }.map(\.text)
        }
        row.update(value: 0.25)
        row.layoutSubtreeIfNeeded()
        let names = allViews(in: row).compactMap { $0 as? HostLabel }.filter { ["0.25", "0.5", "1"].contains($0.text) }
        XCTAssertEqual(names.map(\.text), ["0.25", "0.5", "1"])
        for name in names { XCTAssertTrue(row.bounds.contains(name.frame), "\(name.text) \(name.frame)") }
        XCTAssertEqual(chosen(), ["0.25"])
        row.update(value: 0.5)
        XCTAssertEqual(chosen(), ["0.5"])
        row.update(value: 0.6)
        XCTAssertEqual(chosen(), [])
    }

    func testDelayScaleShowsOnlyWhileThePointerIsOnTheSlider() throws {
        let row = OpenMenuDelayRowView(title: "Hold for", note: "", range: MenuTriggerConfiguration.openingDelayRange) { _ in }
        let height = row.height(at: 288)
        let window = mount(row, size: NSSize(width: 288, height: height))
        defer { window.close() }
        XCTAssertEqual(row.scale.alphaValue, 0)
        row.slider.mouseEntered(with: try click(window))
        XCTAssertTrue(row.slider.isEngaged)
        wait(0.4)
        XCTAssertEqual(row.scale.alphaValue, 1)
        XCTAssertEqual(row.height(at: 288), height, "The panel holds still")

        row.slider.mouseDown(with: try click(window))
        row.slider.mouseExited(with: try click(window))
        XCTAssertTrue(row.slider.isEngaged, "A drag that leaves the slider keeps its scale")
        row.slider.isHidden = true
        XCTAssertFalse(row.slider.isEngaged, "A hidden slider is not told that the pointer left")
        wait(0.4)
        XCTAssertEqual(row.scale.alphaValue, 0)
    }

    func testIntrinsicSizeChangesForHoldSliderAndConflictWarnings() throws {
        let fixture = OpenMenuFixture(conflicts: true)
        let panel = fixture.panel(initiallyOpen: .keyboard)
        let shell = SettingsOpenMenuPanelLayer(content: panel, onOutsideClick: {})
        let window = mount(shell, size: NSSize(width: 900, height: 700))
        defer { window.close() }
        shell.open(motion: nil)
        let hold = try XCTUnwrap(allViews(in: panel).compactMap { $0 as? OpenMenuKeyboardHoldRowView }.first)
        let originalHeight = panel.intrinsicContentSize.height
        XCTAssertEqual(panel.frame.height, originalHeight)
        hold.none.performClick(nil)
        wait(0.02)
        shell.layoutSubtreeIfNeeded()
        let delayHeight = panel.intrinsicContentSize.height
        XCTAssertGreaterThanOrEqual(delayHeight, originalHeight, "A taller Keyboard column grows the panel; within the tallest it keeps it")
        XCTAssertEqual(panel.frame.height, delayHeight)
        XCTAssertTrue(hold.delay.slider.accessibilityPerformIncrement())
        XCTAssertEqual(fixture.trigger.keyboardOpeningDelay, OpenMenuDelayRowView.step, accuracy: 0.0001)

        panel.columns[0].mouseDown(with: try click(window))
        wait(0.02)
        shell.layoutSubtreeIfNeeded()
        let mouseHeight = panel.intrinsicContentSize.height
        XCTAssertEqual(panel.frame.height, mouseHeight)

        fixture.trigger.mouseOpeningDelay = 0.2
        wait(0.02)
        shell.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(panel.intrinsicContentSize.height, mouseHeight)
        XCTAssertEqual(panel.frame.height, panel.intrinsicContentSize.height)
        fixture.trigger.mouseOpeningDelay = 0
        wait(0.02)
        shell.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.intrinsicContentSize.height, mouseHeight)
        XCTAssertEqual(panel.frame.height, mouseHeight)
    }

    func testDrawingUpdatesOnlyInAnOpenColumnInAVisibleWindowWithoutReduceMotion() throws {
        let key = HostStyle.reduceMotionDefaultsKey
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            UserDefaults.standard.set(previous, forKey: key)
            NotificationCenter.default.post(name: HostStyle.reduceMotionDidChange, object: nil)
        }
        UserDefaults.standard.set(false, forKey: key)
        try XCTSkipIf(HostStyle.reduceMotion, "The system has Reduce Motion enabled")
        let fixture = OpenMenuFixture()
        let panel = fixture.panel()
        let window = mount(panel)
        defer { window.close() }
        let mouse = panel.columns[0].drawing
        let keyboard = panel.columns[1].drawing

        XCTAssertFalse(mouse.isAnimating)
        window.orderFront(nil)
        window.displayIfNeeded()
        wait(0.1)
        XCTAssertTrue(mouse.isAnimating, "Window visible: \(window.isVisible), has screen: \(window.screen != nil)")
        XCTAssertFalse(keyboard.isAnimating)
        panel.columns[1].mouseDown(with: try click(window))
        XCTAssertFalse(mouse.isAnimating)
        XCTAssertTrue(keyboard.isAnimating)

        UserDefaults.standard.set(true, forKey: key)
        NotificationCenter.default.post(name: HostStyle.reduceMotionDidChange, object: nil)
        XCTAssertFalse(keyboard.isAnimating)
        UserDefaults.standard.set(false, forKey: key)
        NotificationCenter.default.post(name: HostStyle.reduceMotionDidChange, object: nil)
        XCTAssertTrue(keyboard.isAnimating)

        window.orderOut(nil)
        wait(0.08)
        XCTAssertFalse(keyboard.isAnimating)
        panel.removeFromSuperview()
        XCTAssertFalse(keyboard.isAnimating)
    }

    func testPanelMatchesTheTriggersBoard() throws {
        let fixture = OpenMenuFixture()
        let panel = fixture.panel(initiallyOpen: .mouse)
        let shell = SettingsOpenMenuPanelLayer(content: panel, onOutsideClick: {})
        let window = mount(shell, size: NSSize(width: 900, height: 700))
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        shell.open(motion: nil)
        shell.refreshLayerColors()
        shell.layoutSubtreeIfNeeded()

        let tint = try XCTUnwrap(shell.tint.layer?.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) })
        XCTAssertEqual(tint.redComponent * 255, 250, accuracy: 0.5)
        XCTAssertEqual(tint.greenComponent * 255, 251, accuracy: 0.5)
        XCTAssertEqual(tint.blueComponent * 255, 255, accuracy: 0.5)
        XCTAssertEqual(tint.alphaComponent, 0.86, accuracy: 0.001)
        XCTAssertEqual(shell.tint.layer?.cornerRadius, HostStyle.Settings.Radius.x2l)
        let tintIndex = try XCTUnwrap(shell.tint.superview?.subviews.firstIndex { $0 === shell.tint })
        let contentIndex = try XCTUnwrap(shell.tint.superview?.subviews.firstIndex { $0 === panel })
        XCTAssertLessThan(tintIndex, contentIndex, "The tint sits over the glass and under the panel's content")
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            XCTAssertEqual(OpenMenuPanel.foldedFill.usingColorSpace(.sRGB)?.alphaComponent ?? 0, 0.04, accuracy: 0.001)
        }

        let mouse = panel.columns[0]
        let views = allViews(in: mouse)
        let heading = try XCTUnwrap(views.compactMap { $0 as? HostLabel }.first { $0.text == "Mouse" })
        let rows = views.compactMap { $0 as? OpenMenuRowView }.filter { $0.frame.height > 0 }
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(heading.frame.minX, OpenMenuColumnView.rowInset)
        for row in rows {
            XCTAssertEqual(row.frame.minX, OpenMenuColumnView.rowInset)
            let own = Set(row.subviews.compactMap { $0.layer.map(ObjectIdentifier.init) })
            XCTAssertTrue((row.layer?.sublayers ?? []).allSatisfy { own.contains(ObjectIdentifier($0)) },
                          "No separator layers between the rows")
        }
        XCTAssertEqual(heading.frame.maxY + OpenMenuColumnView.headingGap, rows[0].frame.minY, accuracy: 0.5)

        let recorder = try XCTUnwrap(views.compactMap { $0 as? MouseButtonCaptureView }.first)
        recorder.layoutSubtreeIfNeeded()
        XCTAssertEqual(recorder.intrinsicContentSize.height, HostStyle.Settings.Control.sm)
        XCTAssertEqual(recorder.intrinsicContentSize.width,
                       ceil(recorder.compactLabel.size(forWidth: .infinity).width) + 2 * HostStyle.Settings.Space.s3)
        XCTAssertEqual(recorder.compactLabel.style, HostStyle.Settings.Font.bodyStrong)
        let chrome = try XCTUnwrap(recorder.subviews.lazy.compactMap { $0.layer?.sublayers?.first as? SettingsCapsuleLayer }.first)
        XCTAssertEqual(chrome.shapeRadius, HostStyle.Settings.Radius.sm)
        XCTAssertGreaterThan(chrome.shadowOpacity, 0)
        XCTAssertTrue(recorder.hitTest(NSPoint(x: recorder.frame.midX, y: recorder.frame.midY)) === recorder)
    }

    private func mount(_ panel: OpenMenuPanelView) -> NSWindow {
        mount(panel, size: panel.intrinsicContentSize)
    }

    private func mount(_ view: NSView, size: NSSize) -> NSWindow {
        _ = NSApplication.shared
        let frame = NSRect(origin: .zero, size: size)
        let window = HostWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view.frame = frame
        window.contentView?.addSubview(view)
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func allViews(in root: NSView) -> [NSView] { [root] + root.subviews.flatMap(allViews) }

    private func flip(_ toggle: NSSwitch) {
        toggle.state = toggle.state == .on ? .off : .on
        _ = toggle.sendAction(toggle.action, to: toggle.target)
    }

    private func click(_ window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                         clickCount: 1, pressure: 1))
    }

    private func key(_ code: Int, _ text: String, window: NSWindow, flags: NSEvent.ModifierFlags = [],
                     type: NSEvent.EventType = .keyDown) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                                        windowNumber: window.windowNumber, context: nil, characters: text,
                                        charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code)))
    }

    /// Waits for a close however busy the Mac is, then long enough to see a
    /// second one that should not come.
    private func waitForClose(_ arrived: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !arrived(), Date() < deadline { wait(0.01) }
        wait(OpenMenuPanel.leaveDelay + 0.05)
    }

    private func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
}
