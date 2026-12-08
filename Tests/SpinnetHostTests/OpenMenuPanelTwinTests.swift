import AppKit
import Carbon
import SwiftUI
import XCTest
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
            try twin("drawing-\(name)-\(scale)", width: 288, scale: scale, appKit: {
                let view = OpenMenuGestureDrawingView(kind: kind, gesture: gesture, isOpen: true)
                view.heightAnchor.constraint(equalToConstant: 108).isActive = true
                return view
            }, swiftUI: {
                OpenMenuGestureDrawing(kind: kind, gesture: gesture, isOpen: true).frame(width: 288, height: 108)
            })
        }
    }

    private func comparePanel(_ name: String, column: OpenMenuPanel.Column, fixture: OpenMenuFixture, scale: CGFloat) throws {
        try twin("panel-\(name)-\(scale)", scale: scale, compareAccessibility: false, appKit: {
            fixture.panel(initiallyOpen: column, castsShadows: false)
        }, swiftUI: {
            OpenMenuPanel(trigger: fixture.trigger, privacy: fixture.privacy, openAccessibilitySettings: {}, initiallyOpen: column)
        })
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
    private let domain = "SpinnetHostTests.OpenMenu.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init(granted: Bool = false, boardTriggers: Bool = false, conflicts: Bool = false) {
        defaults = UserDefaults(suiteName: domain)!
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
                                          screenRecordingPermissionCheck: { false },
                                          backgroundOperationsCheck: { .notEnabled })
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
                    let originalFixture = OpenMenuFixture()
                    let nativeFixture = OpenMenuFixture()
                    let original = NSHostingView(rootView: OpenMenuPanel(
                        trigger: originalFixture.trigger, privacy: originalFixture.privacy,
                        openAccessibilitySettings: {}, initiallyOpen: .keyboard
                    ).environment(\.hostTextScale, scale).background(Color(nsColor: .windowBackgroundColor)))
                    let native = nativeFixture.panel(initiallyOpen: .keyboard)
                    native.updateHostEnvironment { $0.textScale = scale }
                    let originalWindow = mountTwin(original)
                    let nativeWindow = mountTwin(native)
                    defer { originalWindow.close(); nativeWindow.close() }
                    settleTwins()
                    let originalField = try XCTUnwrap(find(ShortcutCaptureView.self, in: original))
                    let nativeField = try XCTUnwrap(find(ShortcutCaptureView.self, in: native))
                    XCTAssertTrue(originalField.isRecording)
                    XCTAssertTrue(nativeField.isRecording)
                    let suffix = "\(scale)/\(mode == .aqua ? "light" : "dark")"

                    try compareInteractiveTwin("keyboard-recording-\(suffix)", original: original, native: native)

                    for (field, window) in [(originalField, originalWindow), (nativeField, nativeWindow)] {
                        field.keyDown(with: try keyboardEvent("k", code: kVK_ANSI_K, window: window))
                        field.keyDown(with: try keyboardEvent("\u{1b}", code: kVK_Escape, window: window))
                    }
                    settleTwins()
                    XCTAssertNil(originalFixture.trigger.keyboardShortcut)
                    XCTAssertNil(nativeFixture.trigger.keyboardShortcut)
                    XCTAssertEqual(originalField.keyLabel, "K")
                    XCTAssertEqual(nativeField.keyLabel, "K")
                    try compareInteractiveTwin("keyboard-incomplete-\(suffix)", original: original, native: native)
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
                        let original = NSHostingView(rootView: OpenMenuPanel(
                            trigger: fixture.trigger, privacy: fixture.privacy, openAccessibilitySettings: {}, initiallyOpen: column
                        ).environment(\.hostTextScale, scale))
                        let native = fixture.panel(initiallyOpen: column)
                        native.updateHostEnvironment { $0.textScale = scale }
                        let originalWindow = mountTwin(original)
                        let nativeWindow = mountTwin(native)
                        defer { originalWindow.close(); nativeWindow.close() }
                        settleTwins()
                        original.layoutSubtreeIfNeeded()
                        native.layoutSubtreeIfNeeded()
                        let swiftUI = accessibilityDump(of: original)
                        let appKit = accessibilityDump(of: native)
                        let differences = BoardAccessibilityDifference.compare(swiftUI, appKit)
                        let id = "\(column)-\(scale)/\(mode == .aqua ? "light" : "dark")"
                        FileHandle.standardOutput.write(Data("TWIN AX \(id)\n\(differences.joined(separator: "\n"))\n".utf8))

                        // Native controls report their own roles and help. SwiftUI
                        // also exposes embedded recorders and switches beside
                        // its semantic groups, including within folded columns.
                        // Compare the text that each user can reach in either UI.
                        func spokenText(_ dump: String) -> String {
                            dump.split(separator: "\n").filter { line in
                                guard line.hasPrefix("AXStaticText value="), let first = line.dropFirst(20).first else {
                                    return false
                                }
                                return first.isLetter || first.isNumber
                            }.joined(separator: "\n")
                        }
                        XCTAssertEqual(BoardAccessibilityDifference.compare(spokenText(swiftUI), spokenText(appKit)), [], id)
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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 900),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSApp.appearance
        window.contentView?.addSubview(view)
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func compareInteractiveTwin(_ name: String, original: NSView, native: NSView) throws {
        let reference = original.fittingSize
        let candidate = native.fittingSize
        let delta = NSSize(width: abs(reference.width - candidate.width), height: abs(reference.height - candidate.height))
        XCTAssertLessThanOrEqual(delta.width, 0.5, name)
        XCTAssertLessThanOrEqual(delta.height, 0.5, name)
        for view in [original, native] {
            view.frame.size = reference
            view.layoutSubtreeIfNeeded()
        }
        native.wantsLayer = true
        native.effectiveAppearance.performAsCurrentDrawingAppearance {
            native.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
        let originalBitmap = try render(original)
        let nativeBitmap = try render(native)
        let difference = try BoardPixelDifference(originalBitmap, nativeBitmap)
        if !difference.passes, let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
            let directory = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let stem = name.replacingOccurrences(of: "/", with: "-")
            for (kind, bitmap) in [("swiftui", originalBitmap), ("appkit", nativeBitmap)] {
                try bitmap.representation(using: .png, properties: [:])?
                    .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
            }
        }
        let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                             name, delta.width, delta.height, difference.changedRatio * 100, difference.largestRegion)
        FileHandle.standardOutput.write(Data(metrics.utf8))
        XCTAssertTrue(difference.passes, name)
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
