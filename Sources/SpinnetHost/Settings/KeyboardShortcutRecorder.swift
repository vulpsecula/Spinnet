import AppKit
import Carbon
import SwiftUI

struct KeyboardShortcutRecorder: NSViewRepresentable {
    @Binding var shortcut: MenuKeyboardShortcut?

    func makeNSView(context: Context) -> KeyboardShortcutCaptureView {
        let view = KeyboardShortcutCaptureView()
        view.configure(shortcut: shortcut) { shortcut = $0 }
        return view
    }

    func updateNSView(_ nsView: KeyboardShortcutCaptureView, context: Context) {
        nsView.configure(shortcut: shortcut) { shortcut = $0 }
    }
}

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
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 9, yRadius: 9)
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

/// Offers a deterministic chooser fallback when another utility intercepts a
/// shortcut while the recorder is focused. The recorder remains the primary
/// macOS interaction; the fallback stores the same key code and modifier bits
/// after choosing modifier and key lists.
struct KeyboardShortcutEditor: View {
    @Binding var shortcut: MenuKeyboardShortcut?
    /// Opens with the manual chooser shown, as the Open Menu panel's
    /// Choose Manually… does.
    var startsWithManualChooser = false
    @State var manualEntryVisible = false
    @State private var manualModifiers: Set<ManualShortcutModifier> = []
    @State private var manualKeyCode = UInt16(kVK_ANSI_A)
    @State var manualError: String?

    static var manualKeys: [ManualShortcutKey] { [
        ManualShortcutKey(title: "A", keyCode: UInt16(kVK_ANSI_A)),
        ManualShortcutKey(title: "B", keyCode: UInt16(kVK_ANSI_B)),
        ManualShortcutKey(title: "C", keyCode: UInt16(kVK_ANSI_C)),
        ManualShortcutKey(title: "D", keyCode: UInt16(kVK_ANSI_D)),
        ManualShortcutKey(title: "E", keyCode: UInt16(kVK_ANSI_E)),
        ManualShortcutKey(title: "F", keyCode: UInt16(kVK_ANSI_F)),
        ManualShortcutKey(title: "G", keyCode: UInt16(kVK_ANSI_G)),
        ManualShortcutKey(title: "H", keyCode: UInt16(kVK_ANSI_H)),
        ManualShortcutKey(title: "I", keyCode: UInt16(kVK_ANSI_I)),
        ManualShortcutKey(title: "J", keyCode: UInt16(kVK_ANSI_J)),
        ManualShortcutKey(title: "K", keyCode: UInt16(kVK_ANSI_K)),
        ManualShortcutKey(title: "L", keyCode: UInt16(kVK_ANSI_L)),
        ManualShortcutKey(title: "M", keyCode: UInt16(kVK_ANSI_M)),
        ManualShortcutKey(title: "N", keyCode: UInt16(kVK_ANSI_N)),
        ManualShortcutKey(title: "O", keyCode: UInt16(kVK_ANSI_O)),
        ManualShortcutKey(title: "P", keyCode: UInt16(kVK_ANSI_P)),
        ManualShortcutKey(title: "Q", keyCode: UInt16(kVK_ANSI_Q)),
        ManualShortcutKey(title: "R", keyCode: UInt16(kVK_ANSI_R)),
        ManualShortcutKey(title: "S", keyCode: UInt16(kVK_ANSI_S)),
        ManualShortcutKey(title: "T", keyCode: UInt16(kVK_ANSI_T)),
        ManualShortcutKey(title: "U", keyCode: UInt16(kVK_ANSI_U)),
        ManualShortcutKey(title: "V", keyCode: UInt16(kVK_ANSI_V)),
        ManualShortcutKey(title: "W", keyCode: UInt16(kVK_ANSI_W)),
        ManualShortcutKey(title: "X", keyCode: UInt16(kVK_ANSI_X)),
        ManualShortcutKey(title: "Y", keyCode: UInt16(kVK_ANSI_Y)),
        ManualShortcutKey(title: "Z", keyCode: UInt16(kVK_ANSI_Z)),
        ManualShortcutKey(title: "0", keyCode: UInt16(kVK_ANSI_0)),
        ManualShortcutKey(title: "1", keyCode: UInt16(kVK_ANSI_1)),
        ManualShortcutKey(title: "2", keyCode: UInt16(kVK_ANSI_2)),
        ManualShortcutKey(title: "3", keyCode: UInt16(kVK_ANSI_3)),
        ManualShortcutKey(title: "4", keyCode: UInt16(kVK_ANSI_4)),
        ManualShortcutKey(title: "5", keyCode: UInt16(kVK_ANSI_5)),
        ManualShortcutKey(title: "6", keyCode: UInt16(kVK_ANSI_6)),
        ManualShortcutKey(title: "7", keyCode: UInt16(kVK_ANSI_7)),
        ManualShortcutKey(title: "8", keyCode: UInt16(kVK_ANSI_8)),
        ManualShortcutKey(title: "9", keyCode: UInt16(kVK_ANSI_9)),
        ManualShortcutKey(title: "-", keyCode: UInt16(kVK_ANSI_Minus)),
        ManualShortcutKey(title: "=", keyCode: UInt16(kVK_ANSI_Equal)),
        ManualShortcutKey(title: "[", keyCode: UInt16(kVK_ANSI_LeftBracket)),
        ManualShortcutKey(title: "]", keyCode: UInt16(kVK_ANSI_RightBracket)),
        ManualShortcutKey(title: "\\", keyCode: UInt16(kVK_ANSI_Backslash)),
        ManualShortcutKey(title: ";", keyCode: UInt16(kVK_ANSI_Semicolon)),
        ManualShortcutKey(title: "'", keyCode: UInt16(kVK_ANSI_Quote)),
        ManualShortcutKey(title: ",", keyCode: UInt16(kVK_ANSI_Comma)),
        ManualShortcutKey(title: ".", keyCode: UInt16(kVK_ANSI_Period)),
        ManualShortcutKey(title: "/", keyCode: UInt16(kVK_ANSI_Slash)),
        ManualShortcutKey(title: "`", keyCode: UInt16(kVK_ANSI_Grave)),
        ManualShortcutKey(title: localized("Return"), keyCode: UInt16(kVK_Return)),
        ManualShortcutKey(title: localized("Escape"), keyCode: UInt16(kVK_Escape)),
        ManualShortcutKey(title: localized("Tab"), keyCode: UInt16(kVK_Tab)),
        ManualShortcutKey(title: localized("Space"), keyCode: UInt16(kVK_Space)),
        ManualShortcutKey(title: localized("Delete"), keyCode: UInt16(kVK_Delete)),
        ManualShortcutKey(title: localized("Forward Delete"), keyCode: UInt16(kVK_ForwardDelete)),
        ManualShortcutKey(title: localized("Left"), keyCode: UInt16(kVK_LeftArrow)),
        ManualShortcutKey(title: localized("Right"), keyCode: UInt16(kVK_RightArrow)),
        ManualShortcutKey(title: localized("Up"), keyCode: UInt16(kVK_UpArrow)),
        ManualShortcutKey(title: localized("Down"), keyCode: UInt16(kVK_DownArrow)),
        ManualShortcutKey(title: localized("Home"), keyCode: UInt16(kVK_Home)),
        ManualShortcutKey(title: localized("End"), keyCode: UInt16(kVK_End)),
        ManualShortcutKey(title: localized("Page Up"), keyCode: UInt16(kVK_PageUp)),
        ManualShortcutKey(title: localized("Page Down"), keyCode: UInt16(kVK_PageDown)),
        ManualShortcutKey(title: localized("Help"), keyCode: UInt16(kVK_Help)),
        ManualShortcutKey(title: "F1", keyCode: UInt16(kVK_F1)),
        ManualShortcutKey(title: "F2", keyCode: UInt16(kVK_F2)),
        ManualShortcutKey(title: "F3", keyCode: UInt16(kVK_F3)),
        ManualShortcutKey(title: "F4", keyCode: UInt16(kVK_F4)),
        ManualShortcutKey(title: "F5", keyCode: UInt16(kVK_F5)),
        ManualShortcutKey(title: "F6", keyCode: UInt16(kVK_F6)),
        ManualShortcutKey(title: "F7", keyCode: UInt16(kVK_F7)),
        ManualShortcutKey(title: "F8", keyCode: UInt16(kVK_F8)),
        ManualShortcutKey(title: "F9", keyCode: UInt16(kVK_F9)),
        ManualShortcutKey(title: "F10", keyCode: UInt16(kVK_F10)),
        ManualShortcutKey(title: "F11", keyCode: UInt16(kVK_F11)),
        ManualShortcutKey(title: "F12", keyCode: UInt16(kVK_F12)),
        ManualShortcutKey(title: "F13", keyCode: UInt16(kVK_F13)),
        ManualShortcutKey(title: "F14", keyCode: UInt16(kVK_F14)),
        ManualShortcutKey(title: "F15", keyCode: UInt16(kVK_F15)),
        ManualShortcutKey(title: "F16", keyCode: UInt16(kVK_F16)),
        ManualShortcutKey(title: "F17", keyCode: UInt16(kVK_F17)),
        ManualShortcutKey(title: "F18", keyCode: UInt16(kVK_F18)),
        ManualShortcutKey(title: "F19", keyCode: UInt16(kVK_F19)),
        ManualShortcutKey(title: "F20", keyCode: UInt16(kVK_F20))
    ] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                KeyboardShortcutRecorder(shortcut: $shortcut)
                    .frame(width: 164, height: 30)
                Button(manualEntryVisible ? localized("Hide Manual Chooser") : localized("Choose Manually…")) {
                    manualEntryVisible.toggle()
                    if manualEntryVisible {
                        syncManualSelection()
                        manualError = nil
                    }
                }
                .buttonStyle(.link)
                .controlSize(.small)
                .accessibilityLabel(manualEntryVisible ? localized("Hide manual keyboard shortcut chooser") : localized("Choose keyboard shortcut manually"))
            }

            if manualEntryVisible {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(localized("Modifiers"))
                            .font(.caption.weight(.semibold))
                        ForEach(ManualShortcutModifier.allCases) { modifier in
                            Toggle(
                                modifier.title,
                                isOn: modifierBinding(for: modifier)
                            )
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                        }
                    }
                    .frame(width: 108, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(localized("Key"))
                            .font(.caption.weight(.semibold))
                        Picker(localized("Key"), selection: $manualKeyCode) {
                            ForEach(Self.manualKeys) { key in
                                Text(key.title).tag(key.keyCode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 150, alignment: .leading)
                    }
                }
                HStack(spacing: 8) {
                    Button(localized("Set Shortcut"), action: applyManualSelection)
                        .controlSize(.small)
                        .disabled(manualModifiers.isEmpty)
                    Text(localized("Choose one or more modifiers and a key."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let manualError {
                    Text(manualError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear {
            syncManualSelection()
            if startsWithManualChooser { manualEntryVisible = true }
        }
        .onChange(of: shortcut) { value in
            syncManualSelection(for: value)
        }
    }

    private func modifierBinding(for modifier: ManualShortcutModifier) -> Binding<Bool> {
        Binding(
            get: { manualModifiers.contains(modifier) },
            set: { selected in
                if selected {
                    manualModifiers.insert(modifier)
                } else {
                    manualModifiers.remove(modifier)
                }
                manualError = nil
            }
        )
    }

    private func syncManualSelection(for value: MenuKeyboardShortcut? = nil) {
        let current = value ?? shortcut
        guard let current else {
            manualModifiers = []
            return
        }
        manualModifiers = Set(
            ManualShortcutModifier.allCases.filter { current.modifiers & $0.carbonValue != 0 }
        )
        if let key = Self.manualKeys.first(where: { UInt32($0.keyCode) == current.keyCode }) {
            manualKeyCode = key.keyCode
        }
    }

    private func applyManualSelection() {
        guard !manualModifiers.isEmpty else {
            manualError = localized("Choose at least one modifier.")
            return
        }

        guard let key = Self.manualKeys.first(where: { $0.keyCode == manualKeyCode }) else {
            manualError = localized("Choose a key.")
            return
        }
        let modifiers = ManualShortcutModifier.allCases
            .filter { manualModifiers.contains($0) }
            .map(\.symbol)
            .joined()
        guard let parsed = MenuKeyboardShortcut(manualText: modifiers + key.title) else {
            manualError = localized("This key combination is not supported.")
            return
        }
        shortcut = parsed
        manualError = nil
    }
}
