import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import SpinnetHost

/// The Open Menu panel's shortcut field records from the keyboard: once
/// the field is chosen, each modifier lights as it is pressed, letting go
/// keeps the most that were held, and a key pressed with them sets the
/// whole shortcut. Events go through the window, as the keyboard's do.
@MainActor
final class OpenMenuShortcutRecordingTests: XCTestCase {
    private var suiteName = ""
    private var defaults = UserDefaults.standard

    override func setUpWithError() throws {
        try super.setUpWithError()
        _ = NSApplication.shared
        suiteName = "SpinnetHostTests.ShortcutRecording.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makePanel(_ trigger: MenuTriggerModel) -> (NSWindow, ModifierCaptureView, KeyCaptureView)? {
        let privacy = PrivacyPermissionsModel(grantStore: .init(), manifests: { [] },
                                              accessibilityPermissionCheck: { true }, defaults: defaults,
                                              screenRecordingPermissionCheck: { false },
                                              backgroundOperationsCheck: { .notEnabled })
        let host = NSHostingView(rootView: OpenMenuPanel(trigger: trigger, privacy: privacy, openAccessibilitySettings: {},
                                                         initiallyOpen: .keyboard))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        func find<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
            if let match = view as? View { return match }
            for subview in view.subviews { if let match = find(type, in: subview) { return match } }
            return nil
        }
        guard let modifiers = find(ModifierCaptureView.self, in: host),
              let key = find(KeyCaptureView.self, in: host) else { return nil }
        return (window, modifiers, key)
    }

    private func flags(_ flags: NSEvent.ModifierFlags, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                         isARepeat: false, keyCode: UInt16(kVK_Control))!
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

    func testHeldModifiersLightAsTheyArePressedAndStayWhenLetGo() throws {
        let trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        trigger.keyboardShortcut = MenuKeyboardShortcut(manualText: "⌘Space")
        let (window, field, _) = try XCTUnwrap(makePanel(trigger), "No shortcut field in the panel")
        defer { window.close() }

        field.startRecording()
        XCTAssertTrue(window.firstResponder === field, "Choosing the field must give it the keyboard")
        XCTAssertTrue(field.isRecording)

        window.sendEvent(flags([.control], in: window))
        settle()
        XCTAssertEqual(field.modifiers, UInt32(controlKey), "⌃ lights while it is held")
        window.sendEvent(flags([.control, .option], in: window))
        settle()
        XCTAssertEqual(field.modifiers, UInt32(controlKey | optionKey), "⌥ lights beside ⌃")
        XCTAssertEqual(trigger.keyboardShortcut?.modifiers, UInt32(cmdKey), "Nothing is saved while keys are held")

        window.sendEvent(flags([], in: window))
        settle()
        XCTAssertEqual(trigger.keyboardShortcut?.modifiers, UInt32(controlKey | optionKey),
                       "Letting go keeps the most that were held")
        XCTAssertEqual(field.modifiers, UInt32(controlKey | optionKey))
        XCTAssertEqual(trigger.keyboardShortcut?.keyCode, UInt32(kVK_Space), "The key stays")
    }

    func testAKeyPressedWithModifiersSetsTheWholeShortcut() throws {
        let trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] })
        let (window, field, _) = try XCTUnwrap(makePanel(trigger), "No shortcut field in the panel")
        defer { window.close() }

        field.startRecording()
        window.sendEvent(flags([.control, .shift], in: window))
        settle()
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .shift],
                                                 timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                 characters: "k", charactersIgnoringModifiers: "k", isARepeat: false,
                                                 keyCode: UInt16(kVK_ANSI_K)))
        window.sendEvent(key)
        settle()
        XCTAssertEqual(trigger.keyboardShortcut?.modifiers, UInt32(controlKey | shiftKey))
        XCTAssertEqual(trigger.keyboardShortcut?.keyCode, UInt32(kVK_ANSI_K))
        XCTAssertFalse(field.isRecording, "Recording ends with the key")
    }
}
