import AppKit
import Carbon

final class KeyboardShortcutCaptureView: NSView {
    func configure(shortcut: MenuKeyboardShortcut?, onChange: @escaping (MenuKeyboardShortcut?) -> Void) {
        self.shortcut = shortcut
        self.onChange = onChange
        needsDisplay = true
    }

    var shortcut: MenuKeyboardShortcut? {
        didSet {
            updateRecordingPresentation()
        }
    }
    var onChange: ((MenuKeyboardShortcut?) -> Void)?
    private var isRecording = false {
        didSet { updateRecordingPresentation() }
    }
    private var recordingModifiers: NSEvent.ModifierFlags = [] {
        didSet { updateRecordingPresentation() }
    }
    private var keyboardEventTap: CFMachPort?
    private var keyboardEventTapSource: CFRunLoopSource?

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 164, height: 30) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(localized("Record keyboard shortcut"))
        setAccessibilityHelp(localized("Click, then press a keyboard shortcut with at least one modifier key. Accessibility lets Spinnet block other apps while recording."))
    }

    required init?(coder: NSCoder) {
        fatalError("KeyboardShortcutCaptureView is not decoded from a nib")
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        recordingModifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        isRecording = true
        installKeyboardEventTap()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            if isClearEvent(event) {
                clearShortcut()
            } else {
                super.keyDown(with: event)
            }
            return
        }
        _ = record(event)
    }

    override func flagsChanged(with event: NSEvent) {
        if isRecording {
            updateRecordingModifiers(event.modifierFlags)
        }
        super.flagsChanged(with: event)
    }

    /// A local responder sees only events that survive another application's
    /// global shortcut handling. While recording, use a short-lived session
    /// event tap to consume key events before global utilities can act on
    /// them. If Accessibility is unavailable the local responder remains a
    /// usable fallback, and the manual chooser provides a deterministic path.
    private func installKeyboardEventTap() {
        removeKeyboardEventTap()
        let eventMask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
            | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let view = Unmanaged<KeyboardShortcutCaptureView>
                    .fromOpaque(context)
                    .takeUnretainedValue()
                return view.interceptKeyboardEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        keyboardEventTap = tap
        keyboardEventTapSource = source
    }

    func interceptKeyboardEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let keyboardEventTap {
                CGEvent.tapEnable(tap: keyboardEventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        guard isRecording else { return Unmanaged.passUnretained(event) }
        if let window, !window.isKeyWindow {
            DispatchQueue.main.async { [weak self] in
                self?.cancelRecording()
            }
            return Unmanaged.passUnretained(event)
        }
        if type == .flagsChanged {
            if let appKitEvent = NSEvent(cgEvent: event) {
                updateRecordingModifiers(appKitEvent.modifierFlags)
            }
            // Let the system receive modifier transitions so a modifier does
            // not remain logically pressed after the recorder is dismissed.
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown || type == .keyUp else {
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown, let appKitEvent = NSEvent(cgEvent: event) {
            _ = record(appKitEvent)
        }
        // Consume both halves of the key event while the recorder is active
        // so another application's global shortcut cannot run concurrently.
        return nil
    }

    /// AppKit routes Command-key equivalents through this method before it
    /// reaches `keyDown`. Without handling it here, common shortcuts such as
    /// Command-V and Command-C are consumed by the window's edit menu and the
    /// recorder never sees them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else {
            return super.performKeyEquivalent(with: event)
        }
        return record(event)
    }

    @discardableResult
    private func record(_ event: NSEvent) -> Bool {
        updateRecordingModifiers(event.modifierFlags)
        if event.keyCode == 53 {
            cancelRecording()
            return true
        }
        if isClearEvent(event) {
            clearShortcut()
            return true
        }
        guard let recorded = MenuKeyboardShortcut(event: event) else {
            NSSound.beep()
            return false
        }
        shortcut = recorded
        onChange?(recorded)
        finishRecording()
        return true
    }

    private func isClearEvent(_ event: NSEvent) -> Bool {
        guard event.keyCode == 51 || event.keyCode == 117 else { return false }
        return event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
    }

    private func clearShortcut() {
        shortcut = nil
        onChange?(nil)
        finishRecording()
    }

    private func cancelRecording() {
        isRecording = false
        recordingModifiers = []
        removeKeyboardEventTap()
    }

    private func finishRecording() {
        isRecording = false
        recordingModifiers = []
        removeKeyboardEventTap()
    }

    /// The value shown in the recorder while a shortcut is being composed.
    /// Modifier symbols appear as soon as their flags change, before the
    /// primary key is pressed.
    var recordingDisplayValue: String {
        guard isRecording else { return shortcut?.displayValue ?? localized("Not Set") }
        let symbols = Self.modifierSymbols(for: recordingModifiers)
        return symbols.isEmpty ? localized("Press shortcut…") : "\(symbols)…"
    }

    private func updateRecordingModifiers(_ flags: NSEvent.ModifierFlags) {
        recordingModifiers = flags.intersection(.deviceIndependentFlagsMask)
    }

    private func updateRecordingPresentation() {
        setAccessibilityValue(recordingDisplayValue)
        needsDisplay = true
    }

    private static func modifierSymbols(for flags: NSEvent.ModifierFlags) -> String {
        var symbols = ""
        if flags.contains(.control) { symbols += "⌃" }
        if flags.contains(.option) { symbols += "⌥" }
        if flags.contains(.shift) { symbols += "⇧" }
        if flags.contains(.command) { symbols += "⌘" }
        return symbols
    }

    private func removeKeyboardEventTap() {
        if let keyboardEventTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), keyboardEventTapSource, .commonModes)
        }
        if let keyboardEventTap {
            CGEvent.tapEnable(tap: keyboardEventTap, enable: false)
            CFMachPortInvalidate(keyboardEventTap)
        }
        keyboardEventTap = nil
        keyboardEventTapSource = nil
    }

    override func resignFirstResponder() -> Bool {
        cancelRecording()
        return super.resignFirstResponder()
    }

    deinit {
        removeKeyboardEventTap()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // The boards' shortcut well: a quiet rounded fill, the accent while
        // recording.
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75),
                                xRadius: HostStyle.Settings.Radius.xs, yRadius: HostStyle.Settings.Radius.xs)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.12)
            : HostStyle.dynamicNSColor(light: 0x162450, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.08)).setFill()
        path.fill()
        if isRecording {
            NSColor.controlAccentColor.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }

        let title = recordingDisplayValue
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13.5),
            .kern: 0.54,
            .foregroundColor: shortcut == nil && !isRecording ? NSColor.secondaryLabelColor : NSColor.labelColor
        ]
        let string = NSAttributedString(string: title, attributes: attributes)
        let size = string.size()
        string.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

enum ManualShortcutModifier: String, CaseIterable, Hashable, Identifiable {
    case command
    case option
    case shift
    case control

    var id: String { rawValue }

    var title: String {
        switch self {
        case .command: return localized("Command")
        case .option: return localized("Option")
        case .shift: return localized("Shift")
        case .control: return localized("Control")
        }
    }

    var symbol: String {
        switch self {
        case .command: return "⌘"
        case .option: return "⌥"
        case .shift: return "⇧"
        case .control: return "⌃"
        }
    }

    var carbonValue: UInt32 {
        switch self {
        case .command: return UInt32(cmdKey)
        case .option: return UInt32(optionKey)
        case .shift: return UInt32(shiftKey)
        case .control: return UInt32(controlKey)
        }
    }
}

struct ManualShortcutKey: Identifiable, Hashable {
    let title: String
    let keyCode: UInt16

    var id: UInt16 { keyCode }
}
