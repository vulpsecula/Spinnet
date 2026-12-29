import SpinnetTestSupport
import AppKit
import Carbon
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class OpenMenuPanelTwinTests: XCTestCase {
    func testEachColumnWithBoardTriggersAndDefaults() throws {
        try withStillMotion {
            for scale: CGFloat in [1, 1.5] {
                for granted in [false, true] {
                    for boardTriggers in [false, true] {
                        let fixture = OpenMenuFixture(granted: granted, boardTriggers: boardTriggers)
                        for column in OpenMenuPanel.Column.allCases {
                            try comparePanel("\(column)-\(boardTriggers ? "board" : "defaults")-\(granted ? "granted" : "missing")",
                                             column: column, fixture: fixture, scale: scale)
                        }
                    }
                }
            }
        }
    }

    func testConflictsAndKeyboardHoldSlider() throws {
        try withStillMotion {
            let fixture = OpenMenuFixture(granted: false, boardTriggers: true, conflicts: true)
            fixture.trigger.keyboardOpeningDelay = 0.15
            for scale: CGFloat in [1, 1.5] {
                for column in OpenMenuPanel.Column.allCases {
                    try comparePanel("\(column)-conflicts-and-keyboard-hold", column: column, fixture: fixture, scale: scale)
                }
            }
        }
    }

    func testMouseGestureStillMoments() throws {
        try withStillMotion {
            for button in [2, 3, 4] {
                for drag in [false, true] {
                    var gesture = Self.gesture
                    gesture.mouseButton = button
                    gesture.mouseClickDrag = drag
                    try compareDrawing("mouse-\(button)-drag-\(drag)", kind: .mouse, gesture: gesture)
                }
            }
        }
    }

    func testKeyboardGestureStillMoments() throws {
        try withStillMotion {
            let keys = ["⌃", "⌥", "⇧", "Space"]
            for count in 1...4 {
                var gesture = Self.gesture
                gesture.shortcut = Array(keys.suffix(count))
                try compareDrawing("keyboard-\(count)-keys", kind: .keyboard, gesture: gesture)
            }
        }
    }

    func testTrackpadGestureStillMoments() throws {
        try withStillMotion {
            for fingers in 2...4 {
                for drag in [false, true] {
                    var gesture = Self.gesture
                    gesture.fingers = fingers
                    gesture.trackpadClickDrag = drag
                    try compareDrawing("trackpad-\(fingers)-drag-\(drag)", kind: .trackpad, gesture: gesture)
                }
            }
        }
    }

    private func compareDrawing(_ name: String, kind: OpenMenuPanel.Column, gesture: OpenMenuGesture) throws {
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("drawing-\(name)-\(scale)", width: 288, scale: scale) {
                let view = OpenMenuGestureDrawingView(kind: kind, gesture: gesture, isOpen: true)
                view.heightAnchor.constraint(equalToConstant: 108).isActive = true
                return view
            }
        }
    }

    private func comparePanel(_ name: String, column: OpenMenuPanel.Column, fixture: OpenMenuFixture, scale: CGFloat) throws {
        try checkAppearance("panel-\(name)-\(scale)", scale: scale, compareAccessibility: false) {
            fixture.panel(initiallyOpen: column, castsShadows: false)
        }
    }

    private func withStillMotion(_ body: () throws -> Void) rethrows {
        let key = HostStyle.reduceMotionDefaultsKey
        let previous = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(true, forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        try body()
    }

    private static let gesture = OpenMenuGesture(mouseButton: 3, mouseClickDrag: false, mouseHold: 0.2,
                                                shortcut: [], shortcutKeyCode: UInt16(kVK_Space), keyboardHold: 0,
                                                fingers: 3, trackpadClickDrag: false, trackpadRest: 0.25)
}

@MainActor
final class OpenMenuFixture {
    let trigger: MenuTriggerModel
    let privacy: PrivacyPermissionsModel
    private let domain = TestDefaults.suite("SpinnetHostTests.OpenMenu")
    private let defaults: UserDefaults

    init(granted: Bool = false, boardTriggers: Bool = false, conflicts: Bool = false) {
        defaults = TestDefaults.open(domain)
        trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { button, delay in
            guard conflicts, button == 3, delay > 0 else { return [] }
            let conflict = MouseInputConflictDetector.knownDrivers[0]
            return [MouseInputConflict(id: conflict.id, applicationName: conflict.applicationName, guidance: conflict.guidance)]
        }, trackpadConflictCheck: { configuration in
            guard conflicts else { return [] }
            return TrackpadGestureConflictDetector(setting: { _ in
                TrackpadGestureConflictDetector.lookUpOnThreeFingerTap
            }).detect(configuration)
        })
        privacy = PrivacyPermissionsModel(grantStore: .init(), manifests: { [] },
                                          accessibilityPermissionCheck: { granted }, defaults: defaults,
                                          screenRecordingPermissionCheck: { false })
        if boardTriggers {
            trigger.keyboardShortcut = MenuKeyboardShortcut(manualText: "⌃⌥Space")
            trigger.trackpadTrigger = .threeFingers
            trigger.mouseOpeningDelay = 0.2
        }
    }

    deinit { defaults.removePersistentDomain(forName: domain) }

    func panel(initiallyOpen: OpenMenuPanel.Column = .mouse, castsShadows: Bool = false,
               onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)? = nil,
               onEnable: @escaping () -> Void = {}, onPointerLeft: (() -> Void)? = nil, onExit: @escaping () -> Void = {},
               pressedMouseButtons: @escaping () -> Int = { 0 }) -> OpenMenuPanelView {
        OpenMenuPanelView(trigger: trigger, privacy: privacy, onMouseCaptureChanged: onMouseCaptureChanged,
                          openAccessibilitySettings: onEnable, onPointerLeft: onPointerLeft, onExit: onExit,
                          initiallyOpen: initiallyOpen, castsShadows: castsShadows, pressedMouseButtons: pressedMouseButtons)
    }
}

extension OpenMenuPanelTwinTests {
    func testInteractiveKeyboardStates() throws {
        try withStillMotion {
            for scale: CGFloat in [1, 1.5] {
                let previousAppearance = NSApplication.shared.appearance
                defer { NSApp.appearance = previousAppearance }
                for mode: NSAppearance.Name in [.aqua, .darkAqua] {
                    let appearance = try XCTUnwrap(NSAppearance(named: mode))
                    NSApp.appearance = appearance
                    let nativeFixture = OpenMenuFixture()
                    let native = nativeFixture.panel(initiallyOpen: .keyboard)
                    native.updateHostEnvironment { $0.textScale = scale }
                    let nativeWindow = mountTwin(native)
                    defer { nativeWindow.close() }
                    settleTwins()
                    let nativeField = try XCTUnwrap(find(ShortcutCaptureView.self, in: native))
                    XCTAssertTrue(nativeField.isRecording)
                    let suffix = "\(scale)/\(mode == .aqua ? "light" : "dark")"

                    XCTAssertTrue(accessibilityDump(of: native).contains("Keyboard shortcut"), suffix)
                    nativeField.keyDown(with: try keyboardEvent("k", code: kVK_ANSI_K, window: nativeWindow))
                    nativeField.keyDown(with: try keyboardEvent("\u{1b}", code: kVK_Escape, window: nativeWindow))
                    settleTwins()
                    XCTAssertNil(nativeFixture.trigger.keyboardShortcut)
                    XCTAssertEqual(nativeField.keyLabel, "K")
                }
            }
        }
    }

    func testPanelAccessibility() {
        withStillMotion {
            let previousAppearance = NSApplication.shared.appearance
            defer { NSApp.appearance = previousAppearance }
            let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
            for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
                _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
            }
            for scale: CGFloat in [1, 1.5] {
                for mode: NSAppearance.Name in [.aqua, .darkAqua] {
                    NSApp.appearance = NSAppearance(named: mode)
                    for column in OpenMenuPanel.Column.allCases {
                        let fixture = OpenMenuFixture(boardTriggers: true)
                        let native = fixture.panel(initiallyOpen: column)
                        native.updateHostEnvironment { $0.textScale = scale }
                            let nativeWindow = mountTwin(native)
                        defer { nativeWindow.close() }
                        settleTwins()
                        native.layoutSubtreeIfNeeded()
                        let appKit = accessibilityDump(of: native)
                        assertControlsAreNamed(in: native, "Open Menu panel")
                        let id = "\(column)-\(scale)/\(mode == .aqua ? "light" : "dark")"
                        XCTAssertTrue(appKit.contains("Open Menu"), id)
                        XCTAssertEqual(native.accessibilityHelp(), "Point at a trigger to set it up", id)
                        XCTAssertTrue(appKit.contains("AXGroup label=\"Menu Trigger\""), id)
                        for (index, view) in native.columns.enumerated() {
                            XCTAssertEqual(view.isAccessibilitySelected(), OpenMenuPanel.Column.allCases[index] == column, id)
                            XCTAssertEqual(view.accessibilityCustomActions()?.map(\.name), ["Set Up"], id)
                        }
                        XCTAssertEqual(appKit.contains("label=\"Keyboard shortcut\""), column == .keyboard, id)
                        XCTAssertEqual(appKit.contains("label=\"Mouse trigger:"), column == .mouse, id)
                        XCTAssertTrue(appKit.contains("label=\"Open Accessibility Settings\""), id)
                    }
                }
            }
        }
    }

    private func mountTwin(_ view: NSView) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 900),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSApp.appearance
        window.contentView?.addSubview(view)
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func settleTwins() { RunLoop.main.run(until: Date().addingTimeInterval(0.08)) }

    private func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func keyboardEvent(_ text: String, code: Int, window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: window.windowNumber, context: nil, characters: text,
                                       charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code)))
    }
}
