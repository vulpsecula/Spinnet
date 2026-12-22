import AppKit
import Carbon

enum OpenMenuPanel {
    enum Column: CaseIterable, Hashable { case mouse, keyboard, trackpad }
    static let openWidth: CGFloat = 320
    static let closedWidth: CGFloat = 56
    /// The trigger cards sit 8 apart (the Triggers board, option C).
    static let cardGap = HostStyle.Settings.Space.s2
    static let width: CGFloat = HostStyle.Settings.Space.s2 * 2 + openWidth + closedWidth * 2 + cardGap * 2
    static let leaveDelay: TimeInterval = 0.12
    /// The panel's frosted tint over its glass (the Triggers board:
    /// rgba(250,251,255,.86) on blur 30, saturation 1.8). Dark has no board;
    /// it takes the open card's dark glass at the same strength.
    static let tint = HostStyle.dynamic(light: 0xFAFBFF, dark: 0x2A2C34, lightAlpha: 0.86, darkAlpha: 0.86)
    /// A folded trigger column on that tint: Label at 4%.
    static let foldedFill = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.04, darkAlpha: 0.05)
}

/// A part of the Open Menu shortcut that also records from the keyboard.
/// While it records, a session event tap takes each key press before any
/// other App's global shortcut can act on it, as the Settings recorder
/// does; without Accessibility the window's own key events remain.
class ShortcutPartCaptureView: NSView {
    /// The modifiers let go together while recording, as Carbon flags: the
    /// most that were held at once.
    var onModifiers: ((UInt32) -> Void)?
    /// The modifiers held down right now while recording, nil once none are
    /// or recording stops: the field lights them as they are pressed.
    var onLiveModifiers: ((UInt32?) -> Void)?
    private var peakModifiers: UInt32 = 0
    /// A key pressed while recording, with the modifiers held with it.
    var onKey: ((UInt16, String, UInt32) -> Void)?
    var onRecordingChanged: ((Bool) -> Void)?
    private(set) var isRecording = false {
        didSet {
            guard oldValue != isRecording else { return }
            needsDisplay = true
            if isRecording { installTap() } else {
                removeTap()
                peakModifiers = 0
                awaitsModifierRelease = false
                onLiveModifiers?(nil)
            }
            onRecordingChanged?(isRecording)
        }
    }

    /// Whether the field takes the keyboard by itself: set while it is the
    /// control on show, cleared to give the keyboard back.
    var wantsKeyboard = false {
        didSet {
            guard wantsKeyboard != oldValue else { return }
            if wantsKeyboard {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.wantsKeyboard, self.window != nil else { return }
                    self.startRecording()
                }
            } else if window?.firstResponder === self {
                window?.makeFirstResponder(nil)
            }
        }
    }

    private var keyObserver: NSObjectProtocol?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        keyObserver = nil
        if let window {
            // Back in Settings with the column still open, it listens again.
            keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window,
                                                                 queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.wantsKeyboard, !self.isRecording else { return }
                    self.startRecording()
                }
            }
        }
        guard wantsKeyboard, window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.wantsKeyboard, self.window != nil else { return }
            self.startRecording()
        }
    }
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// No focus ring: the field holds the keyboard whenever its column is
    /// open, and its key slot shows that it is listening.
    override var focusRingType: NSFocusRingType { get { .none } set {} }

    func startRecording() {
        window?.makeFirstResponder(self)
        isRecording = window?.firstResponder === self
    }

    override func accessibilityPerformPress() -> Bool {
        startRecording()
        return true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { isRecording = false }
        super.viewWillMove(toWindow: newWindow)
    }

    deinit {
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }

    private func record(_ event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) {
            isRecording = false
            return
        }
        let label = MenuKeyboardShortcut.keyLabel(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers)
        guard !label.isEmpty else { NSSound.beep(); return }
        let held = Self.carbonModifiers(event.modifierFlags)
        // While its column is open the field keeps listening: another press
        // replaces this one. Esc, or leaving the column, stops it.
        if !wantsKeyboard { isRecording = false }
        // Letting go of the modifiers after the key must not change them.
        peakModifiers = 0
        awaitsModifierRelease = held != 0
        onLiveModifiers?(nil)
        onKey?(event.keyCode, label, held)
    }

    /// Set once a key is recorded with modifiers held, until they are all
    /// let go.
    private var awaitsModifierRelease = false

    private func recordFlags(_ flags: NSEvent.ModifierFlags) {
        let modifiers = Self.carbonModifiers(flags)
        if awaitsModifierRelease {
            if modifiers == 0 { awaitsModifierRelease = false }
            return
        }
        if modifiers != 0 {
            peakModifiers |= modifiers
            onLiveModifiers?(modifiers)
            return
        }
        // All let go without a key: the most held at once become the set.
        onLiveModifiers?(nil)
        if peakModifiers != 0 { onModifiers?(peakModifiers) }
        peakModifiers = 0
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { return super.keyDown(with: event) }
        record(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func flagsChanged(with event: NSEvent) {
        if isRecording { recordFlags(event.modifierFlags) }
        super.flagsChanged(with: event)
    }

    private func installTap() {
        removeTap()
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                return Unmanaged<ShortcutPartCaptureView>.fromOpaque(context).takeUnretainedValue()
                    .intercept(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        tapSource = source
    }

    private func removeTap() {
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        tapSource = nil
    }

    private func intercept(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard isRecording else { return Unmanaged.passUnretained(event) }
        guard window?.isKeyWindow == true else {
            DispatchQueue.main.async { [weak self] in self?.isRecording = false }
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown, let appKitEvent = NSEvent(cgEvent: event) { record(appKitEvent) }
        // Both halves of the press stay here, so no global shortcut runs.
        return nil
    }

    /// The boards' quiet well, recording or not: what waits for a key
    /// says so itself.
    func drawWell(cornerRadius: CGFloat) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: cornerRadius, yRadius: cornerRadius)
        HostStyle.dynamicNSColor(light: 0x162450, dark: 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.09).setFill()
        path.fill()
    }
}

final class ShortcutCaptureView: ShortcutPartCaptureView {
    func configure(modifiers: UInt32, keyLabel: String?, isActive: Bool, onToggle: @escaping (UInt32) -> Void,
                   onModifiers: @escaping (UInt32) -> Void, onLiveModifiers: @escaping (UInt32?) -> Void,
                   onRecordingChanged: @escaping (Bool) -> Void, onKey: @escaping (UInt16, String, UInt32) -> Void) {
        self.modifiers = modifiers
        self.keyLabel = keyLabel
        self.onToggle = onToggle
        self.onModifiers = onModifiers
        self.onLiveModifiers = onLiveModifiers
        self.onRecordingChanged = onRecordingChanged
        self.onKey = onKey
        wantsKeyboard = isActive
    }

    static let keys: [(symbol: String, name: String, carbon: UInt32)] = [
        ("⌃", localized("Control"), UInt32(controlKey)), ("⌥", localized("Option"), UInt32(optionKey)),
        ("⇧", localized("Shift"), UInt32(shiftKey)), ("⌘", localized("Command"), UInt32(cmdKey))
    ]
    static let keySize: CGFloat = 26
    static let gap: CGFloat = 3
    static let inset: CGFloat = 3
    /// The well is 8; its keys, 3 in, are concentric with it.
    static let wellRadius = HostStyle.Settings.Radius.xs
    static let keyRadius = wellRadius - inset
    /// The room for the + between the modifiers and the key.
    static let joiner: CGFloat = 16

    var modifiers: UInt32 = 0 { didSet { if oldValue != modifiers { needsDisplay = true; updateAccessibility() } } }
    var keyLabel: String? { didSet { if oldValue != keyLabel { needsDisplay = true; updateAccessibility() } } }
    var onToggle: ((UInt32) -> Void)?

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.keySize + Self.inset * 2) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(localized("Keyboard shortcut"))
        setAccessibilityHelp(localized("Press the shortcut: hold any of ⌃ ⌥ ⇧ ⌘, then press a key."))
        setAccessibilityCustomActions(Self.keys.map { key in
            NSAccessibilityCustomAction(name: localized("Turn \(key.name) on or off")) { [weak self] in
                self?.onToggle?(key.carbon)
                return true
            }
        })
        updateAccessibility()
    }

    required init?(coder: NSCoder) { fatalError("ShortcutCaptureView is not decoded from a nib") }

    private func updateAccessibility() {
        let on = Self.keys.filter { modifiers & $0.carbon != 0 }.map(\.symbol).joined()
        let value = on + (keyLabel ?? "")
        setAccessibilityValue(value.isEmpty ? localized("None") : value)
    }

    private func keyRect(_ index: Int) -> NSRect {
        NSRect(x: Self.inset + CGFloat(index) * (Self.keySize + Self.gap), y: (bounds.height - Self.keySize) / 2,
               width: Self.keySize, height: Self.keySize)
    }

    private var keySlotRect: NSRect {
        let left = keyRect(Self.keys.count - 1).maxX + Self.joiner
        return NSRect(x: left, y: (bounds.height - Self.keySize) / 2,
                      width: max(bounds.width - Self.inset - left, Self.keySize), height: Self.keySize)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        startRecording()
        if let index = Self.keys.indices.first(where: { keyRect($0).insetBy(dx: -Self.gap / 2, dy: -Self.inset).contains(point) }) {
            onToggle?(Self.keys[index].carbon)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        drawWell(cornerRadius: Self.wellRadius)
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        let gradient = NSGradient(starting: accent.blended(withFraction: 0.16, of: .white) ?? accent, ending: accent)
        let keyFill = HostStyle.dynamicNSColor(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.08)
        for (index, key) in Self.keys.enumerated() {
            let rect = keyRect(index)
            let path = NSBezierPath(roundedRect: rect, xRadius: Self.keyRadius, yRadius: Self.keyRadius)
            let isOn = modifiers & key.carbon != 0
            if isOn {
                gradient?.draw(in: path, angle: -90)
            } else {
                keyFill.setFill()
                path.fill()
            }
            let string = NSAttributedString(string: key.symbol, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: isOn ? NSColor.white : NSColor.secondaryLabelColor
            ])
            let size = string.size()
            string.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        }
        let plus = NSAttributedString(string: "+", attributes: [ // Not localized: joins the modifiers to the key
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.tertiaryLabelColor
        ])
        let plusSize = plus.size()
        plus.draw(at: NSPoint(x: keyRect(Self.keys.count - 1).maxX + (Self.joiner - plusSize.width) / 2,
                              y: (bounds.height - plusSize.height) / 2))
        let slot = keySlotRect
        if isRecording {
            // Listening: the key's place takes a pale accent, nothing more.
            NSColor.controlAccentColor.withAlphaComponent(effectiveAppearance.isDark ? 0.22 : 0.12).setFill()
            NSBezierPath(roundedRect: slot, xRadius: Self.keyRadius, yRadius: Self.keyRadius).fill()
        } else if keyLabel != nil {
            keyFill.setFill()
            NSBezierPath(roundedRect: slot, xRadius: Self.keyRadius, yRadius: Self.keyRadius).fill()
        }
        if let keyLabel {
            let string = NSAttributedString(string: keyLabel, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor
            ])
            let size = string.size()
            string.draw(at: NSPoint(x: slot.midX - size.width / 2, y: slot.midY - size.height / 2))
        } else {
            let string = NSAttributedString(string: isRecording ? localized("Press a key…") : localized("Key"), attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: isRecording ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor
            ])
            let size = string.size()
            string.draw(at: NSPoint(x: slot.midX - size.width / 2, y: slot.midY - size.height / 2))
        }
    }
}
