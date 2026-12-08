import Carbon
import SwiftUI

/// The Open Menu panel (#144), opened from the sidebar's foot: Mouse,
/// Keyboard and Trackpad. The pointed column opens onto a white card with
/// its controls and plays its gesture with the settings as they are; the
/// other two fold to a narrow strip that shows only the trigger's icon.
/// Widths and contents move on the Host's layout spring, which starts from
/// what is on screen, so a pointer sweeping across redirects it mid-way.
/// Click & Drag belongs to the mouse and the trackpad separately; the
/// keyboard has none.
struct OpenMenuPanel: View {
    @ObservedObject var trigger: MenuTriggerModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    var onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    let openAccessibilitySettings: () -> Void
    /// Closes the panel once the pointer has been in it and left.
    var onPointerLeft: (() -> Void)?

    enum Column: CaseIterable, Hashable { case mouse, keyboard, trackpad }
    @State private var open: Column
    /// A key or modifiers chosen before the shortcut is complete.
    @State private var pendingKey: (code: UInt16, label: String)?
    @State private var pendingModifiers: UInt32 = 0
    @State private var showsKeyboardHoldSlider = false
    @State private var isPointerInside = false
    /// The modifiers held while the shortcut records.
    @State private var liveModifiers: UInt32?
    @State private var isRecordingShortcut = false
    @State private var leaveCheck: DispatchWorkItem?

    init(trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel,
         onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)? = nil,
         openAccessibilitySettings: @escaping () -> Void, onPointerLeft: (() -> Void)? = nil,
         initiallyOpen: Column = .mouse) {
        self.trigger = trigger
        self.privacy = privacy
        self.onMouseCaptureChanged = onMouseCaptureChanged
        self.openAccessibilitySettings = openAccessibilitySettings
        self.onPointerLeft = onPointerLeft
        _open = State(initialValue: initiallyOpen)
    }

    static let openWidth: CGFloat = 312
    static let closedWidth: CGFloat = 56
    static let width: CGFloat = 12 * 2 + openWidth + closedWidth * 2 + 6 * 2
    private static var inner: CGFloat { openWidth - 24 }
    /// The three rows of an open column.
    private static let rowHeights: [CGFloat] = [40, 52, 68]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(localized("Open Menu"))
                    .hostFont(size: 13, weight: .semibold)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                Text(localized("Point at a trigger to set it up"))
                    .hostFont(size: 11)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(localized("Auto-saved"))
                    .hostFont(size: 11)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 10)

            HStack(alignment: .top, spacing: 6) {
                column(.mouse, title: localized("Mouse"), icon: .mouse, isSet: true,
                       value: MouseTriggerButton.displayName(for: trigger.mouseButton)) { mouseRows }
                column(.keyboard, title: localized("Keyboard"), icon: .keyboard, isSet: trigger.keyboardShortcut != nil,
                       value: trigger.keyboardShortcut?.displayValue ?? localized("None")) { keyboardRows }
                column(.trackpad, title: localized("Trackpad"), icon: nil, isSet: trigger.trackpadTrigger != .off,
                       value: trigger.trackpadTrigger.displayName) { trackpadRows }
            }
            .fixedSize(horizontal: false, vertical: true)

            accessibilityFoot
                .padding(.horizontal, 2)
                .padding(.top, 10)
        }
        .padding(12)
        .frame(width: Self.width)
        .contentShape(Rectangle())
        .onHover(perform: pointerMoved)
        .onDisappear { leaveCheck?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Menu Trigger"))
    }

    /// A pointer that leaves the panel closes it after a moment, unless it
    /// comes back first or a button is still down, as while dragging a
    /// slider past the edge.
    private func pointerMoved(_ inside: Bool) {
        isPointerInside = inside
        leaveCheck?.cancel()
        leaveCheck = nil
        guard !inside, let onPointerLeft else { return }
        func check() {
            guard !isPointerInside else { return }
            if NSEvent.pressedMouseButtons != 0 {
                let again = DispatchWorkItem { check() }
                leaveCheck = again
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: again)
                return
            }
            onPointerLeft()
        }
        let work = DispatchWorkItem { check() }
        leaveCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.leaveDelay, execute: work)
    }

    static let leaveDelay: TimeInterval = 0.12

    private var gesture: OpenMenuGesture {
        OpenMenuGesture(mouseButton: trigger.mouseButton, mouseClickDrag: trigger.mouseClickDragEnabled,
                        mouseHold: trigger.mouseOpeningDelay,
                        shortcut: trigger.keyboardShortcut.map(OpenMenuGesture.keys(of:)) ?? [],
                        shortcutKeyCode: trigger.keyboardShortcut.map { UInt16($0.keyCode) },
                        keyboardHold: trigger.keyboardOpeningDelay,
                        fingers: trigger.trackpadTrigger.fingerCount ?? 0,
                        trackpadClickDrag: trigger.trackpadClickDragEnabled, trackpadRest: trigger.trackpadOpeningDelay)
    }

    private func setOpen(_ column: Column) {
        guard open != column else { return }
        withAnimation(HostMotion.layout.animation) { open = column }
    }

    /// A column. Open: its drawing, name and three rows on a white card.
    /// Folded: only the trigger's icon, accented while the trigger is set.
    /// Both layers stay laid out and cross-fade while the width springs.
    private func column<Rows: View>(
        _ column: Column, title: String, icon: PhosphorIcon?, isSet: Bool, value: String,
        @ViewBuilder rows: () -> Rows
    ) -> some View {
        let isOpen = open == column
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                OpenMenuGestureDrawing(kind: column, gesture: gesture, isOpen: isOpen)
                    .frame(width: Self.inner, height: 108)
                Text(title)
                    .hostFont(size: 14, weight: .bold)
                    .tracking(-0.14)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .frame(height: 18)
                    .padding(.top, 10)
                rows()
                    .frame(width: Self.inner, alignment: .topLeading)
                    .padding(.top, 4)
            }
            .padding(12)
            .frame(width: Self.openWidth, alignment: .topLeading)
            .opacity(isOpen ? 1 : 0)
            .allowsHitTesting(isOpen)
            .accessibilityHidden(!isOpen)

        }
        .frame(width: isOpen ? Self.openWidth : Self.closedWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        // Folded, the icon sits in the middle of the strip's height.
        .overlay {
            VStack(spacing: 6) {
                Group {
                    if let icon {
                        Phosphor(icon, size: 22)
                    } else {
                        TrackpadFingersGlyph().frame(width: 22, height: 22)
                    }
                }
                .foregroundStyle(isSet ? Color.accentColor : SwiftUIHostStyle.Chrome.tertiary)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSet ? Color.accentColor.opacity(0.12) : SwiftUIHostStyle.Chrome.well(0.06)))
                Circle().fill(isSet ? Color.green : SwiftUIHostStyle.Chrome.tertiary.opacity(0.5)).frame(width: 5, height: 5)
            }
            .offset(y: 11 / 2)
            .opacity(isOpen ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .clipped()
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isOpen ? SwiftUIHostStyle.Chrome.glass(1) : SwiftUIHostStyle.Chrome.well(0.035))
                .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(isOpen ? 0.14 : 0), radius: 12, y: 8)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(SwiftUIHostStyle.Chrome.line(isOpen ? 0.08 : 0), lineWidth: 0.5))
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onHover { if $0 { setOpen(column) } }
        .onTapGesture { setOpen(column) }
        .help(isOpen ? "" : "\(title): \(value)")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityAction(named: Text(localized("Set Up"))) { setOpen(column) }
    }

    // MARK: Rows

    /// One of the three rows, with a hairline above all but the first.
    private func panelRow<Content: View>(_ index: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, minHeight: Self.rowHeights[index], alignment: .leading)
        .overlay(alignment: .top) {
            if index > 0 { Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.10)).frame(height: 0.5) }
        }
    }

    private func rowTitle(_ title: String) -> some View {
        Text(title).hostFont(size: 12.5, weight: .semibold).foregroundStyle(SwiftUIHostStyle.Chrome.label)
    }

    private func rowNote(_ text: String) -> some View {
        Text(text).hostFont(size: 11).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Mouse

    @ViewBuilder private var mouseRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelRow(0) {
                HStack(spacing: 10) {
                    rowTitle(localized("Button"))
                    Spacer(minLength: 0)
                    MouseButtonRecorder(buttonNumber: $trigger.mouseButton, compact: true,
                                        onRecordingChanged: { onMouseCaptureChanged?($0, $1) })
                        .fixedSize()
                }
            }
            panelRow(1) {
                toggle(localized("Click & Drag"), isOn: $trigger.mouseClickDragEnabled,
                       detail: localized("Hold, move to an item, let go."))
            }
            panelRow(2) {
                delaySlider(localized("Hold for"), value: $trigger.mouseOpeningDelay,
                            range: MenuTriggerConfiguration.openingDelayRange,
                            detail: localized("A shorter press stays with the App."))
            }
            ForEach(trigger.mouseInputConflicts) { conflict in
                warning(conflict.guidance)
            }
        }
    }

    // MARK: Keyboard

    private var shortcutModifiers: UInt32 { trigger.keyboardShortcut?.modifiers ?? pendingModifiers }
    private var shortcutKey: (code: UInt16, label: String)? {
        trigger.keyboardShortcut.map { (UInt16($0.keyCode), $0.keyLabel) } ?? pendingKey
    }

    /// Applies the modifiers and key chosen so far; the shortcut is set
    /// once it has a key and at least one modifier.
    private func setShortcut(modifiers: UInt32, key: (code: UInt16, label: String)?) {
        if let key, let shortcut = MenuKeyboardShortcut(keyCode: key.code, keyLabel: key.label, modifiers: modifiers) {
            trigger.keyboardShortcut = shortcut
            pendingKey = nil
            pendingModifiers = 0
        } else {
            trigger.keyboardShortcut = nil
            pendingKey = key
            pendingModifiers = modifiers
        }
    }

    @ViewBuilder private var keyboardRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelRow(0) {
                // One field for the whole shortcut: the four modifier keys
                // and the key. It takes the keyboard as soon as the column
                // opens; a click on a modifier turns that one on or off.
                HStack(spacing: 6) {
                    ShortcutField(
                        modifiers: liveModifiers ?? shortcutModifiers,
                        keyLabel: shortcutKey?.label,
                        isActive: open == .keyboard,
                        onToggle: { setShortcut(modifiers: shortcutModifiers ^ $0, key: shortcutKey) },
                        onModifiers: { setShortcut(modifiers: $0, key: shortcutKey) },
                        onLiveModifiers: { liveModifiers = $0 },
                        onRecordingChanged: { recording in DispatchQueue.main.async { isRecordingShortcut = recording } },
                        onKey: { code, label, held in
                            setShortcut(modifiers: held != 0 ? held : shortcutModifiers, key: (code, label))
                        }
                    )
                    .frame(height: 32)
                    Button { setShortcut(modifiers: 0, key: nil) } label: {
                        Phosphor(.xCircle, size: 15)
                            .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                            .frame(width: 20, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(shortcutKey == nil && shortcutModifiers == 0)
                    .help(localized("Clear optional keyboard shortcut"))
                    .accessibilityLabel(localized("Clear keyboard shortcut"))
                }
            }
            panelRow(1) {
                if trigger.keyboardOpeningDelay > 0 || showsKeyboardHoldSlider {
                    delaySlider(localized("Hold for"), value: $trigger.keyboardOpeningDelay,
                                range: MenuTriggerConfiguration.openingDelayRange,
                                detail: localized("A shorter press stays with the App. Holding needs Accessibility."))
                        .padding(.vertical, 6)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        rowTitle(localized("Hold for"))
                        Spacer(minLength: 0)
                        Button(localized("None")) { showsKeyboardHoldSlider = true }
                            .buttonStyle(.plain)
                            .hostFont(size: 12, weight: .semibold)
                            .foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                            .help(localized("Hold the shortcut before the Menu opens"))
                    }
                    rowNote(localized("The shortcut opens the Menu at once.")).padding(.top, 2)
                }
            }
            panelRow(2) {
                HStack(alignment: .top, spacing: 8) {
                    Phosphor(isRecordingShortcut ? .keyboard : .info, size: 14)
                        .foregroundStyle(isRecordingShortcut ? Color.accentColor
                                         : pendingKey != nil || (pendingModifiers != 0 && trigger.keyboardShortcut == nil)
                                         ? Color.orange : SwiftUIHostStyle.Chrome.tertiary)
                        .padding(.top, 1)
                    rowNote(isRecordingShortcut
                            ? localized("Hold any of ⌃ ⌥ ⇧ ⌘ and press a key. Esc stops.")
                            : pendingKey != nil && pendingModifiers == 0
                            ? localized("Choose at least one of ⌃ ⌥ ⇧ ⌘ to finish the shortcut.")
                            : localized("Use at least one of ⌃ ⌥ ⇧ ⌘. The keyboard works without Accessibility."))
                }
            }
        }
    }

    // MARK: Trackpad

    @ViewBuilder private var trackpadRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelRow(0) {
                HStack(spacing: 10) {
                    rowTitle(localized("Fingers"))
                    Spacer(minLength: 0)
                    CapsuleSegments(selection: $trigger.trackpadTrigger, options: TrackpadTrigger.allCases,
                                    title: { $0.fingerCount.map(String.init) ?? localized("Off") })
                        .frame(width: 132)
                        .accessibilityLabel(localized("Trackpad: \(trigger.trackpadTrigger.displayName)"))
                }
            }
            panelRow(1) {
                toggle(localized("Click & Drag"), isOn: $trigger.trackpadClickDragEnabled,
                       detail: localized("Fingers down, move, lift to run."))
                    .disabled(trigger.trackpadTrigger == .off)
            }
            panelRow(2) {
                delaySlider(localized("Rest for"), value: $trigger.trackpadOpeningDelay,
                            range: MenuTriggerConfiguration.trackpadOpeningDelayRange,
                            detail: localized("A quick tap or swipe stays with macOS."))
                    .disabled(trigger.trackpadTrigger == .off)
            }
            ForEach(trigger.trackpadConflicts) { conflict in
                warning(conflict.guidance)
            }
        }
    }

    // MARK: Controls

    private func warning(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Phosphor(.warning, size: 13).padding(.top, 1)
            Text(text).hostFont(size: 11).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.orange)
        .padding(.top, 6)
    }

    private func toggle(_ title: String, isOn: Binding<Bool>, detail: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                rowTitle(title)
                rowNote(detail)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
                .accessibilityLabel(title).accessibilityHint(detail)
        }
    }

    private func delaySlider(_ title: String, value: Binding<TimeInterval>, range: ClosedRange<TimeInterval>,
                             detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                rowTitle(title)
                Spacer()
                Text(value.wrappedValue <= 0 ? localized("None") : localized("\(Int((value.wrappedValue * 1000).rounded())) ms"))
                    .hostFont(size: 11.5, weight: .semibold, monospacedDigit: true)
                    .foregroundStyle(Color.accentColor)
            }
            SwiftUIHostCapsuleSlider(value: value, range: range, step: MenuOpeningDelayRow.step)
                .padding(.top, 4)
                .accessibilityLabel(title)
                .accessibilityValue(MenuOpeningDelayRow.valueText(for: value.wrappedValue))
            rowNote(detail).padding(.top, 2)
        }
    }

    // MARK: Accessibility

    @ViewBuilder private var accessibilityFoot: some View {
        if privacy.accessibilityPermissionGranted {
            HStack(spacing: 6) {
                Phosphor(.checkCircle, size: 14).foregroundStyle(Color(hex: 0x1E9E4A))
                (Text(localized("Accessibility granted")).foregroundColor(SwiftUIHostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A))
                 + Text(" · " + localized("needed by the mouse and the trackpad")).foregroundColor(SwiftUIHostStyle.Chrome.tertiary))
                    .hostFont(size: 11.5)
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 8) {
                Phosphor(.warning, size: 13).foregroundStyle(.orange)
                Text(localized("Accessibility enables mouse and trackpad triggers and protected keyboard recording"))
                    .hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(localized("Enable…"), action: openAccessibilitySettings)
                    .buttonStyle(PanelPillButtonStyle(prominent: true, height: 22))
                    .accessibilityLabel(localized("Open Accessibility Settings"))
            }
        }
    }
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

/// The Open Menu shortcut in one field: ⌃ ⌥ ⇧ ⌘ as keys pressed in or out,
/// then the key. Chosen, it records the whole shortcut: modifiers light as
/// they are held, letting go keeps the most held at once, and a key
/// pressed with them sets everything. A click on a modifier turns it on or
/// off. It takes the keyboard by itself while its column is open.
struct ShortcutField: NSViewRepresentable {
    let modifiers: UInt32
    let keyLabel: String?
    /// Whether the field should hold the keyboard: its column is open.
    var isActive = false
    let onToggle: (UInt32) -> Void
    let onModifiers: (UInt32) -> Void
    let onLiveModifiers: (UInt32?) -> Void
    var onRecordingChanged: (Bool) -> Void = { _ in }
    let onKey: (UInt16, String, UInt32) -> Void

    func makeNSView(context: Context) -> ShortcutCaptureView {
        let view = ShortcutCaptureView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: ShortcutCaptureView, context: Context) {
        view.configure(modifiers: modifiers, keyLabel: keyLabel, isActive: isActive,
                       onToggle: onToggle, onModifiers: onModifiers, onLiveModifiers: onLiveModifiers,
                       onRecordingChanged: onRecordingChanged, onKey: onKey)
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
        drawWell(cornerRadius: 9)
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        let gradient = NSGradient(starting: accent.blended(withFraction: 0.16, of: .white) ?? accent, ending: accent)
        let keyFill = HostStyle.dynamicNSColor(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.08)
        for (index, key) in Self.keys.enumerated() {
            let rect = keyRect(index)
            let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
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
            NSBezierPath(roundedRect: slot, xRadius: 7, yRadius: 7).fill()
        } else if keyLabel != nil {
            keyFill.setFill()
            NSBezierPath(roundedRect: slot, xRadius: 7, yRadius: 7).fill()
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

/// The boards' slider: a 4-point track filled with the accent up to a
/// 26 × 18 white capsule thumb.
struct SwiftUIHostCapsuleSlider: View {
    @Binding var value: TimeInterval
    let range: ClosedRange<TimeInterval>
    let step: TimeInterval
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let span = range.upperBound - range.lowerBound
            let fraction = span > 0 ? CGFloat((value - range.lowerBound) / span) : 0
            let x = (width - 26) * min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(SwiftUIHostStyle.Chrome.well(0.14)).frame(height: 4)
                Capsule().fill(Color.accentColor).frame(width: x + 13, height: 4)
                Capsule().fill(Color.white)
                    .frame(width: 26, height: 18)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5))
                    .offset(x: x)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let raw = range.lowerBound + Double(min(max((drag.location.x - 13) / max(width - 26, 1), 0), 1)) * span
                let stepped = (raw / step).rounded() * step
                value = min(max(stepped, range.lowerBound), range.upperBound)
            })
        }
        .frame(height: 24)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityElement()
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + step, range.upperBound)
            case .decrement: value = max(value - step, range.lowerBound)
            @unknown default: break
            }
        }
    }
}

/// The boards' segmented control: options on a quiet capsule, the chosen
/// one on a raised white capsule.
struct CapsuleSegments<Option: Hashable>: View {
    @Binding var selection: Option
    let options: [Option]
    var height: CGFloat = 26
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { withAnimation(HostMotion.settle.animation) { selection = option } } label: {
                    Text(title(option))
                        .hostFont(size: 12.5, weight: .semibold)
                        // A larger Text Size shrinks a title before it wraps.
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(isSelected ? SwiftUIHostStyle.Chrome.label : SwiftUIHostStyle.Chrome.secondary)
                        .frame(maxWidth: .infinity, minHeight: height - 4)
                        .background {
                            if isSelected {
                                Capsule().fill(SwiftUIHostStyle.Chrome.glass(1))
                                    .shadow(color: SwiftUIHostStyle.Chrome.shadow.opacity(0.16), radius: 1, y: 1)
                                    .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(0.05), lineWidth: 0.5))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
        .accessibilityElement(children: .contain)
    }
}
