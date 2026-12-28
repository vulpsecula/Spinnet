import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

@MainActor
final class HostPointerFeedbackTests: XCTestCase {
    private var window: HostWindow!

    override func setUp() async throws {
        window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Another test may have left a mouse-up as the current event.
        try becomeCurrent(try key())
    }

    override func tearDown() async throws { window.close() }

    private func show(_ view: NSView) {
        window.contentView?.subviews.forEach { $0.removeFromSuperview() }
        let size = view.intrinsicContentSize
        view.frame = NSRect(x: 40, y: 40, width: size.width > 0 ? size.width : 200, height: size.height > 0 ? size.height : 40)
        window.contentView?.addSubview(view)
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func enterExit(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.enterExitEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func alpha(_ view: NSView) -> CGFloat { view.pointerFeedback?.layer?.backgroundColor?.alpha ?? 0 }

    func testEachKindOfButtonStepsUpUnderThePointerAndAgainWhenPressed() throws {
        let stage = SettingsStageActionsView(label: "Slots", title: "Add", content: HostLabel("Add"), action: {}, undoLabel: "Undo",
                                             redoLabel: "Redo", undo: {}, redo: {})
        show(stage)
        let views: [NSView] = [
            HostCapsuleButton(title: "Save", action: {}), HostCapsuleButton(title: "Save", role: .accent, action: {}),
            HostCircleButton(icon: .plus, label: "Add", action: {}), PluginLibraryToolButton(icon: .plus, label: "Add"),
            PluginLibraryToolButton(icon: .x, label: "Dismiss", quiet: true),
            AppearanceMenuCapsuleButton(label: "Font", titles: ["A", "B"], selectedIndex: 0) { _ in },
            SettingsColumnPopUpButton(label: "Column", width: 120, value: "A"),
            AppearanceThemeTile(title: "Light", theme: .light) {}, SettingsNavigationButton(page: .general, onSelect: {}),
            ClipboardHistoryButton("Copy", action: {}), ClipboardHistoryAppChip(name: "Safari", bundleID: nil),
            PluginActionButton(title: "Run"), PluginActionButton(title: "Run", prominent: true),
            PluginSheetButton("", symbol: "chevron.up", borderless: true, action: {}),
            PluginViewSymbolButton(icon: .copy, side: 24, glyphSize: 13, help: nil, accessibilityLabel: "Copy", onPress: {}),
            OpenMenuPlainButton(title: "None", artwork: HostLabel("None"), onPress: {}), HostToastActionButton(),
            MarketplaceInstallControl.button("Install") {}, MarketplaceInstallControl.button("Install", prominent: true) {},
            stage.primary, stage.undo, stage.redo
        ]
        for view in views {
            if view.window == nil { show(view) }
            let button = try XCTUnwrap(view as? NSButton)
            let feedback = try XCTUnwrap(view.pointerFeedback)
            let name = "\(type(of: view)) \(button.title)"
            XCTAssertEqual(alpha(view), 0, name)
            XCTAssertFalse(feedback.bounds.isEmpty, name)
            feedback.mouseEntered(with: try enterExit(.mouseEntered))
            let hovered = alpha(view)
            XCTAssertGreaterThan(hovered, 0.03, "\(name) under the pointer")
            button.highlight(true)
            XCTAssertEqual(feedback.state, .pressed, name)
            XCTAssertGreaterThan(alpha(view), hovered, "\(name) pressed")
            button.highlight(false)
            XCTAssertEqual(feedback.state, .hovered, name)
            feedback.mouseExited(with: try enterExit(.mouseExited))
            XCTAssertEqual(alpha(view), 0, name)
            feedback.mouseEntered(with: try enterExit(.mouseEntered))
            button.isEnabled = false
            XCTAssertEqual(feedback.state, .rest, "\(name) disabled under the pointer")
        }
    }

    func testLinksChangeTheirTextAlone() throws {
        let link = PrivacyFooterLink("Source") {}
        show(link)
        let rest = link.label.textColor
        link.pointerFeedback?.mouseEntered(with: try enterExit(.mouseEntered))
        XCTAssertNotEqual(link.label.textColor, rest)
        XCTAssertEqual(alpha(link), 0)
        link.pointerFeedback?.mouseExited(with: try enterExit(.mouseExited))
        XCTAssertEqual(link.label.textColor, rest)
    }

    func testAClickFromTheKeyboardLetsGo() {
        let button = HostCapsuleButton(title: "Save", action: {})
        show(button)
        button.performClick(nil)
        XCTAssertEqual(button.pointerFeedback?.state, .rest)
    }

    func testAPressDraggedAwayLeavesNoHoverBehind() throws {
        let button = HostCapsuleButton(title: "Save", action: {})
        show(button)
        button.pointerFeedback?.mouseEntered(with: try enterExit(.mouseEntered))
        button.highlight(true)
        XCTAssertEqual(button.pointerFeedback?.state, .pressed)
        // AppKit sends no exit while it tracks the press.
        try becomeCurrent(try mouse(.leftMouseDragged, at: NSPoint(x: -500, y: -500)))
        button.highlight(false)
        XCTAssertEqual(button.pointerFeedback?.state, .rest)
    }

    func testDraggingAwayCancelsThePressOfTheSwitch() throws {
        var changes: [Bool] = []
        let control = GlassStateSwitch(label: "Spinnet", offTitle: "Inactive", onTitle: "Active", isOn: true) { changes.append($0) }
        show(control)
        let halves = control.subviews.filter { $0.pointerFeedback != nil }
        XCTAssertEqual(halves.count, 2)
        func states() -> [HostFeedbackState?] { halves.map { $0.pointerFeedback?.state } }
        let left = control.convert(NSPoint(x: 30, y: control.bounds.midY), to: nil)
        let away = NSPoint(x: left.x, y: left.y + 200)
        halves[0].pointerFeedback?.mouseEntered(with: try enterExit(.mouseEntered))
        XCTAssertEqual(states(), [.hovered, .rest], "Only the half under the pointer")
        control.mouseDown(with: try mouse(.leftMouseDown, at: left))
        XCTAssertEqual(states(), [.pressed, .rest])
        control.mouseDragged(with: try mouse(.leftMouseDragged, at: away))
        XCTAssertEqual(states(), [.hovered, .rest])
        control.mouseUp(with: try mouse(.leftMouseUp, at: away))
        XCTAssertEqual(changes, [])
        control.mouseDown(with: try mouse(.leftMouseDown, at: left))
        control.mouseUp(with: try mouse(.leftMouseUp, at: left))
        XCTAssertEqual(changes, [false])
        XCTAssertNotEqual(states()[0], .pressed)
        control.isEnabled = false
        XCTAssertEqual(states(), [.rest, .rest])
    }

    func testTheSliderTintsItsThumbUnderThePointerAndWhileItIsDragged() throws {
        let slider = HostCapsuleSlider(value: 0, range: 0...1, step: 0.1) { _ in }
        show(slider)
        let feedback = try XCTUnwrap(slider.pointerFeedback)
        let away = slider.convert(NSPoint(x: 100, y: 300), to: nil)
        XCTAssertEqual(alpha(slider), 0)
        XCTAssertFalse(feedback.isHidden)
        slider.mouseEntered(with: try enterExit(.mouseEntered))
        let hovered = alpha(slider)
        XCTAssertGreaterThan(hovered, 0.03)
        slider.mouseDown(with: try mouse(.leftMouseDown, at: slider.convert(NSPoint(x: 100, y: 10), to: nil)))
        XCTAssertGreaterThan(alpha(slider), hovered)
        slider.mouseDragged(with: try mouse(.leftMouseDragged, at: away))
        XCTAssertEqual(feedback.state, .pressed, "The thumb still follows the pointer")
        slider.mouseUp(with: try mouse(.leftMouseUp, at: away))
        XCTAssertEqual(feedback.state, .rest)
        slider.layoutSubtreeIfNeeded()
        XCTAssertEqual(feedback.bounds.size, NSSize(width: 20, height: 20))
        slider.mouseEntered(with: try enterExit(.mouseEntered))
        slider.isEnabled = false
        XCTAssertEqual(feedback.state, .rest)
        XCTAssertTrue(slider.hitTest(slider.convert(NSPoint(x: 10, y: 10), to: slider.superview)) === slider)
    }

    func testTheSlidersTintShowsOnItsWhiteThumbInDark() throws {
        let slider = HostCapsuleSlider(value: 0, range: 0...1, step: 0.1) { _ in }
        window.appearance = NSAppearance(named: .darkAqua)
        show(slider)
        slider.mouseEntered(with: try enterExit(.mouseEntered))
        let tint = try XCTUnwrap(slider.pointerFeedback?.layer?.backgroundColor.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.sRGB))
        XCTAssertEqual(tint.brightnessComponent, 0, accuracy: 0.01)
        XCTAssertGreaterThan(tint.alphaComponent, 0.03)
    }

    func testReduceMotionKeepsTheTint() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: HostStyle.reduceMotionDefaultsKey)
        defer { defaults.set(previous, forKey: HostStyle.reduceMotionDefaultsKey) }
        defaults.set(true, forKey: HostStyle.reduceMotionDefaultsKey)
        let button = PluginLibraryToolButton(icon: .plus, label: "Add")
        show(button)
        button.pointerFeedback?.mouseEntered(with: try enterExit(.mouseEntered))
        XCTAssertGreaterThan(alpha(button), 0)
        XCTAssertEqual(button.content.layer?.transform.m11 ?? 0, 1, accuracy: 0.0001)
    }

    func testTheFocusRingComesWithTheKeyboardAlone() throws {
        let views: [NSControl] = [
            HostCapsuleButton(title: "Save", action: {}), HostCircleButton(icon: .plus, label: "Add", action: {}),
            PluginLibraryToolButton(icon: .plus, label: "Add"), PluginActionButton(title: "Run"),
            SettingsNavigationButton(page: .general, onSelect: {}), PanelPillButton(title: "Retry", prominent: false) {},
            GlassStateSwitch(label: "Spinnet", offTitle: "Off", onTitle: "On", isOn: true) { _ in },
            HostCapsuleSlider(value: 0, range: 0...1, step: 0.1) { _ in }
        ]
        for view in views {
            show(view)
            let name = "\(type(of: view))"
            view.refusesFirstResponder = false
            try becomeCurrent(try mouse(.leftMouseUp, at: .zero))
            guard window.makeFirstResponder(view) else { continue }
            XCTAssertEqual(view.focusRingType, .none, "\(name) focused by a click")
            _ = window.makeFirstResponder(nil)
            try becomeCurrent(try key())
            _ = window.makeFirstResponder(view)
            XCTAssertEqual(view.focusRingType, .exterior, "\(name) focused by Tab")
            // AppKit's own cells draw their ring themselves.
            if !(view is PanelPillButton) { XCTAssertFalse(view.focusRingMaskBounds.isEmpty, name) }
            _ = window.makeFirstResponder(nil)
            XCTAssertEqual(view.focusRingType, .none, "\(name) left")
        }
    }

    func testTabBringsAControlBelowTheFoldIntoView() throws {
        let scroll = HostScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let page = HostView()
        page.frame = NSRect(x: 0, y: 0, width: 200, height: 1_000)
        let button = HostCapsuleButton(title: "Save", action: {})
        button.frame = NSRect(x: 0, y: 600, width: 80, height: 28)
        page.addSubview(button)
        scroll.documentView = page
        show(scroll)
        XCTAssertFalse(scroll.documentVisibleRect.intersects(button.frame))
        try becomeCurrent(try key())
        button.refusesFirstResponder = false
        XCTAssertTrue(window.makeFirstResponder(button))
        XCTAssertTrue(scroll.documentVisibleRect.contains(button.frame), "\(scroll.documentVisibleRect)")
    }

    func testAPopUpStaysPressedWhileItsMenuIsOpen() throws {
        let popUp = SettingsCapsulePopUpButton(label: "Language", titles: ["A", "B"], selectedIndex: 0) { _ in }
        show(popUp)
        let feedback = try XCTUnwrap(popUp.pointerFeedback)
        XCTAssertEqual(feedback.hold { feedback.state }, .pressed)
        XCTAssertNotEqual(feedback.state, .pressed)
    }

    private func key() throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                       context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
    }

    /// AppKit's current event is the one it handed out last.
    private func becomeCurrent(_ event: NSEvent) throws {
        NSApplication.shared.postEvent(event, atStart: true)
        _ = NSApp.nextEvent(matching: [.keyDown, .leftMouseUp, .leftMouseDragged], until: Date(), inMode: .default, dequeue: true)
        XCTAssertEqual(NSApp.currentEvent?.type, event.type)
    }
}
