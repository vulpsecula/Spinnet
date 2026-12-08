import AppKit
import Carbon
import QuartzCore

final class OpenMenuPanelView: HostView {
    static let orange = HostStyle.dynamic(light: 0xFF8D28, dark: 0xFF9230)
    static let green = HostStyle.dynamic(light: 0x34C759, dark: 0x30D158)

    private let trigger: MenuTriggerModel
    private let privacy: PrivacyPermissionsModel
    private let onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    private let onPointerLeft: (() -> Void)?
    private let onExit: () -> Void
    private let pressedMouseButtons: () -> Int
    private let castsShadows: Bool

    private(set) var open: OpenMenuPanel.Column
    private var pendingKey: (code: UInt16, label: String)?
    private var pendingModifiers: UInt32 = 0
    private var liveModifiers: UInt32?
    private var isRecordingShortcut = false
    private var showsKeyboardHoldSlider = false

    private let ink = HostView()
    private let nearShadow = HostView()
    private let heading = HostLabel(localized("Open Menu"), style: HostTextStyle(size: 13, weight: .semibold),
                                    color: HostStyle.Chrome.label)
    private let subtitle = HostLabel(localized("Point at a trigger to set it up"), style: HostTextStyle(size: 11),
                                     color: HostStyle.Chrome.tertiary)
    private let saved = HostLabel(localized("Auto-saved"), style: HostTextStyle(size: 11),
                                  color: HostStyle.Chrome.tertiary)
    private let foot: OpenMenuAccessibilityFootView
    private let mouseRecorder = MouseButtonCaptureView()
    private lazy var mouseDrag = OpenMenuToggleRowView(title: localized("Click & Drag"),
                                                      note: localized("Hold, move to an item, let go.")) { [weak self] in
        self?.trigger.mouseClickDragEnabled = $0
    }
    private lazy var mouseDelay = OpenMenuDelayRowView(title: localized("Hold for"),
                                                      note: localized("A shorter press stays with the App."),
                                                      range: MenuTriggerConfiguration.openingDelayRange) { [weak self] in
        self?.trigger.mouseOpeningDelay = $0
    }
    private lazy var shortcutRow = OpenMenuShortcutRowView { [weak self] in
        self?.setShortcut(modifiers: 0, key: nil)
    }
    private lazy var keyboardHold = OpenMenuKeyboardHoldRowView(onShowDelay: { [weak self] in
        self?.showsKeyboardHoldSlider = true
        self?.setNeedsModelUpdate()
    }, onChange: { [weak self] in self?.trigger.keyboardOpeningDelay = $0 })
    private lazy var keyboardHint = OpenMenuMessageRowView("", icon: .info, size: 14, color: HostStyle.Chrome.tertiary,
                                                          spacing: 8)
    private lazy var fingers = CapsuleSegmentedControl(
        titles: TrackpadTrigger.allCases.map { $0.fingerCount.map(String.init) ?? localized("Off") }, selectedIndex: 0
    ) { [weak self] in
        self?.trigger.trackpadTrigger = TrackpadTrigger.allCases[$0]
    }
    private lazy var trackpadDrag = OpenMenuToggleRowView(title: localized("Click & Drag"),
                                                        note: localized("Fingers down, move, lift to run."), keepLastWordsTogether: true) { [weak self] in
        self?.trigger.trackpadClickDragEnabled = $0
    }
    private lazy var trackpadDelay = OpenMenuDelayRowView(title: localized("Rest for"),
                                                         note: localized("A quick tap or swipe stays with macOS."),
                                                         range: MenuTriggerConfiguration.trackpadOpeningDelayRange, keepLastWordsTogether: true) { [weak self] in
        self?.trigger.trackpadOpeningDelay = $0
    }
    private(set) var columns: [OpenMenuColumnView] = []
    private var columnSprings: [HostSpring] = []
    private var springTimer: Timer?
    private var lastTick: TimeInterval = 0
    private var panelTracking: NSTrackingArea?
    private var leaveCheck: DispatchWorkItem?
    private var isPointerInside = false
    private var measuredHeight: CGFloat = 0
    private var spokenChildren: [NSView] = []

    init(trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel,
         onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)? = nil,
         openAccessibilitySettings: @escaping () -> Void, onPointerLeft: (() -> Void)? = nil,
         onExit: @escaping () -> Void = {}, initiallyOpen: OpenMenuPanel.Column = .mouse,
         castsShadows: Bool = true, pressedMouseButtons: @escaping () -> Int = { NSEvent.pressedMouseButtons }) {
        self.trigger = trigger
        self.privacy = privacy
        self.onMouseCaptureChanged = onMouseCaptureChanged
        self.onPointerLeft = onPointerLeft
        self.onExit = onExit
        self.castsShadows = castsShadows
        self.pressedMouseButtons = pressedMouseButtons
        open = initiallyOpen
        foot = OpenMenuAccessibilityFootView(onEnable: openAccessibilitySettings)
        super.init()

        layer?.masksToBounds = false
        nearShadow.layer?.masksToBounds = false
        ink.layer?.masksToBounds = false
        addSubview(nearShadow)
        nearShadow.addSubview(ink)
        subtitle.lineLimit = 1
        fingers.setAccessibilityRole(.group)
        fingers.setAccessibilityElement(true)

        columns = [
            makeColumn(.mouse, title: localized("Mouse"), icon: .mouse, rows: [
                OpenMenuTriggerRowView(title: localized("Button"), control: mouseRecorder), mouseDrag, mouseDelay
            ]),
            makeColumn(.keyboard, title: localized("Keyboard"), icon: .keyboard, rows: [
                shortcutRow, keyboardHold, keyboardHint
            ]),
            makeColumn(.trackpad, title: localized("Trackpad"), icon: nil, rows: [
                OpenMenuTriggerRowView(title: localized("Fingers"), control: fingers, controlWidth: 132),
                trackpadDrag, trackpadDelay
            ])
        ]
        for view in [heading, subtitle, saved, foot] { ink.addSubview(view) }
        for column in columns { addSubview(column) }
        columnSprings = columns.map { HostSpring($0.kind == open ? 1 : 0, motion: .layout) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Menu Trigger"))
        observe(trigger)
        observe(privacy)
        applyModelState()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func makeColumn(_ kind: OpenMenuPanel.Column, title: String, icon: PhosphorIcon?,
                            rows: [OpenMenuRowContent]) -> OpenMenuColumnView {
        OpenMenuColumnView(kind: kind, title: title, icon: icon, gesture: gesture, rows: rows,
                           castsPanelShadows: castsShadows) { [weak self] in
            self?.setOpen($0)
        }
    }

    private var gesture: OpenMenuGesture {
        OpenMenuGesture(mouseButton: trigger.mouseButton, mouseClickDrag: trigger.mouseClickDragEnabled,
                        mouseHold: trigger.mouseOpeningDelay,
                        shortcut: trigger.keyboardShortcut.map(OpenMenuGesture.keys(of:)) ?? [],
                        shortcutKeyCode: trigger.keyboardShortcut.map { UInt16($0.keyCode) },
                        keyboardHold: trigger.keyboardOpeningDelay, fingers: trigger.trackpadTrigger.fingerCount ?? 0,
                        trackpadClickDrag: trigger.trackpadClickDragEnabled, trackpadRest: trigger.trackpadOpeningDelay)
    }

    private var shortcutModifiers: UInt32 { trigger.keyboardShortcut?.modifiers ?? pendingModifiers }
    private var shortcutKey: (code: UInt16, label: String)? {
        trigger.keyboardShortcut.map { (UInt16($0.keyCode), $0.keyLabel) } ?? pendingKey
    }

    private func setShortcut(modifiers: UInt32, key: (code: UInt16, label: String)?) {
        if let key, let shortcut = MenuKeyboardShortcut(keyCode: key.code, keyLabel: key.label, modifiers: modifiers) {
            pendingKey = nil
            pendingModifiers = 0
            trigger.keyboardShortcut = shortcut
        } else {
            pendingKey = key
            pendingModifiers = modifiers
            trigger.keyboardShortcut = nil
        }
        setNeedsModelUpdate()
    }

    override func applyModelState() {
        mouseRecorder.configure(buttonNumber: trigger.mouseButton, compact: true, onChange: { [weak self] in
            self?.trigger.mouseButton = $0
        }, onRecordingChanged: { [weak self] recording, session in
            self?.onMouseCaptureChanged?(recording, session)
            self?.needsLayout = true
        })
        mouseDrag.toggle.state = trigger.mouseClickDragEnabled ? .on : .off
        mouseDelay.update(value: trigger.mouseOpeningDelay)
        let configuredTrackpad = trigger.trackpadTrigger != .off
        fingers.selectedIndex = TrackpadTrigger.allCases.firstIndex(of: trigger.trackpadTrigger) ?? 0
        fingers.setAccessibilityLabel(localized("Trackpad: \(trigger.trackpadTrigger.displayName)"))
        trackpadDrag.toggle.state = trigger.trackpadClickDragEnabled ? .on : .off
        trackpadDrag.toggle.isEnabled = configuredTrackpad
        trackpadDelay.update(value: trigger.trackpadOpeningDelay, enabled: configuredTrackpad)

        let shortcut = shortcutRow.shortcut
        shortcut.configure(modifiers: liveModifiers ?? shortcutModifiers, keyLabel: shortcutKey?.label,
                           isActive: open == .keyboard, onToggle: { [weak self] in
            guard let self else { return }
            self.setShortcut(modifiers: self.shortcutModifiers ^ $0, key: self.shortcutKey)
        }, onModifiers: { [weak self] in
            guard let self else { return }
            self.setShortcut(modifiers: $0, key: self.shortcutKey)
        }, onLiveModifiers: { [weak self] in
            self?.liveModifiers = $0
            self?.setNeedsModelUpdate()
        }, onRecordingChanged: { [weak self] recording in
            DispatchQueue.main.async { [weak self] in
                self?.isRecordingShortcut = recording
                self?.setNeedsModelUpdate()
            }
        }, onKey: { [weak self] code, label, held in
            guard let self else { return }
            self.setShortcut(modifiers: held != 0 ? held : self.shortcutModifiers, key: (code, label))
        })
        shortcut.setAccessibilityElement(open == .keyboard)
        shortcutRow.clear.isEnabled = shortcutKey != nil || shortcutModifiers != 0
        keyboardHold.update(trigger.keyboardOpeningDelay,
                            showsSlider: trigger.keyboardOpeningDelay > 0 || showsKeyboardHoldSlider)
        let incomplete = pendingKey != nil || pendingModifiers != 0 && trigger.keyboardShortcut == nil
        keyboardHint.icon.icon = isRecordingShortcut ? .keyboard : .info
        keyboardHint.icon.color = isRecordingShortcut ? HostStyle.accent : incomplete ? Self.orange : HostStyle.Chrome.tertiary
        keyboardHint.note.text = isRecordingShortcut
            ? localized("Hold any of ⌃ ⌥ ⇧ ⌘ and press a key. Esc stops.")
            : pendingKey != nil && pendingModifiers == 0
            ? localized("Choose at least one of ⌃ ⌥ ⇧ ⌘ to finish the shortcut.")
            : localized("Use at least one of ⌃ ⌥ ⇧ ⌘. The keyboard works without Accessibility.")

        let gesture = gesture
        columns[0].update(isOpen: open == .mouse, isSet: true, value: MouseTriggerButton.displayName(for: trigger.mouseButton),
                          gesture: gesture, warnings: trigger.mouseInputConflicts.map(\.guidance))
        columns[1].update(isOpen: open == .keyboard, isSet: trigger.keyboardShortcut != nil,
                          value: trigger.keyboardShortcut?.displayValue ?? localized("None"), gesture: gesture, warnings: [])
        columns[2].update(isOpen: open == .trackpad, isSet: configuredTrackpad, value: trigger.trackpadTrigger.displayName,
                          gesture: gesture, warnings: trigger.trackpadConflicts.map(\.guidance))
        foot.update(granted: privacy.accessibilityPermissionGranted)
        spokenChildren = [heading, subtitle, saved] + columns + foot.accessibilityChildrenForOpenMenu
        needsLayout = true
        updateFittingHeight()
    }

    override var intrinsicContentSize: NSSize { NSSize(width: OpenMenuPanel.width, height: fittingHeight) }

    private var headerHeight: CGFloat {
        let baseline = heading.openMenuBaseline
        return max(heading.size(forWidth: 0).height,
                   baseline - subtitle.openMenuBaseline + subtitle.size(forWidth: 0).height,
                   baseline - saved.openMenuBaseline + saved.size(forWidth: 0).height)
    }

    private var columnsHeight: CGFloat { columns.map(\.contentHeight).max() ?? 0 }
    private var footWidth: CGFloat { OpenMenuPanel.width - 28 }
    private var fittingHeight: CGFloat { 24 + headerHeight + 20 + columnsHeight + foot.height(at: footWidth) }

    private func updateFittingHeight() {
        let height = fittingHeight
        guard height != measuredHeight else { return }
        measuredHeight = height
        invalidateIntrinsicContentSize()
        // The shell positions its glass and panel using the content's intrinsic size.
        if let panelLayer = superview?.superview as? SettingsOpenMenuPanelLayer { panelLayer.needsLayout = true }
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        // Descendant HostLabels refresh their styles as the environment walks
        // the tree. Read the resulting height on the next model pass.
        needsLayout = true
    }

    override func layout() {
        super.layout()
        nearShadow.frame = bounds
        ink.frame = nearShadow.bounds
        let titleSize = heading.size(forWidth: footWidth)
        let savedSize = saved.size(forWidth: footWidth)
        let subtitleX = 14 + titleSize.width + 8
        let savedX = OpenMenuPanel.width - 14 - savedSize.width
        let subtitleSize = subtitle.size(forWidth: savedX - subtitleX - 16)
        heading.frame = NSRect(origin: NSPoint(x: 14, y: 12), size: titleSize)
        for (label, x, size) in [(subtitle, subtitleX, subtitleSize), (saved, savedX, savedSize)] {
            label.frame = NSRect(origin: NSPoint(x: x, y: 12 + heading.openMenuBaseline - label.openMenuBaseline), size: size)
        }

        let top = 12 + headerHeight + 10
        let height = columnsHeight
        var left: CGFloat = 12
        let fractions = columnSprings.map { min(max($0.value, 0), 1) }
        let total = fractions.reduce(0, +)
        for (column, share) in zip(columns, fractions) {
            let fraction = share / total
            let width = OpenMenuPanel.closedWidth + (OpenMenuPanel.openWidth - OpenMenuPanel.closedWidth) * fraction
            let x = pixelRounded(left)
            column.frame = NSRect(x: x, y: top, width: pixelRounded(left + width) - x, height: height)
            column.display(openFraction: fraction)
            left += width + 6
        }
        foot.frame = NSRect(x: 14, y: top + height + 10, width: footWidth, height: foot.height(at: footWidth))
        foot.needsLayout = true
        updateFittingHeight()
    }

    override func updateLayerColors() {
        guard castsShadows else { return }
        withoutLayerActions {
            for (surface, opacity, radius, down) in [(nearShadow, Float(0.24), CGFloat(25), CGFloat(18)),
                                                    (ink, 0.08, 3, 2)] {
                surface.layer?.shadowColor = HostStyle.Chrome.shadow.cgColor
                surface.layer?.shadowOpacity = opacity
                surface.layer?.shadowRadius = radius
                surface.layer?.shadowOffset = CGSize(width: 0, height: -down)
                surface.layer?.shadowPath = nil
            }
        }
    }

    private func setOpen(_ kind: OpenMenuPanel.Column) {
        guard kind != open else { return }
        if open == .mouse { mouseRecorder.stopRecording() }
        open = kind
        for index in columns.indices { columnSprings[index].target = columns[index].kind == kind ? 1 : 0 }
        applyModelState()
        NSAccessibility.post(element: self, notification: .layoutChanged)
        if springTimer == nil { startSpring() }
    }

    private func startSpring() {
        lastTick = ProcessInfo.processInfo.systemUptime
        let refreshRate = window?.screen?.maximumFramesPerSecond ?? 60
        let timer = Timer(timeInterval: 1 / Double(max(refreshRate, 1)), repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let time = ProcessInfo.processInfo.systemUptime
                self.stepSpring(by: min(time - self.lastTick, 0.05))
                self.lastTick = time
            }
        }
        springTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stepSpring(by seconds: TimeInterval) {
        for index in columnSprings.indices { columnSprings[index].step(seconds) }
        needsLayout = true
        if columnSprings.allSatisfy(\.isSettled) {
            springTimer?.invalidate()
            springTimer = nil
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let panelTracking { removeTrackingArea(panelTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .enabledDuringMouseDrag],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        panelTracking = area
    }

    override func mouseEntered(with event: NSEvent) { pointerMoved(inside: true) }
    override func mouseExited(with event: NSEvent) { pointerMoved(inside: false) }

    func pointerMoved(inside: Bool) {
        isPointerInside = inside
        leaveCheck?.cancel()
        leaveCheck = nil
        if !inside, window != nil, onPointerLeft != nil { scheduleLeaveCheck(after: OpenMenuPanel.leaveDelay) }
    }

    private func scheduleLeaveCheck(after delay: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isPointerInside, self.window != nil else { return }
            self.leaveCheck = nil
            if self.pressedMouseButtons() != 0 {
                self.scheduleLeaveCheck(after: 0.3)
            } else {
                self.onPointerLeft?()
            }
        }
        leaveCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            leaveCheck?.cancel()
            leaveCheck = nil
            springTimer?.invalidate()
            springTimer = nil
            for index in columnSprings.indices { columnSprings[index].reset(to: columnSprings[index].target) }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override var acceptsFirstResponder: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == UInt16(kVK_Escape), !shortcutRow.shortcut.isRecording, !mouseRecorder.isRecording {
            onExit()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onExit() }
    override func mouseDown(with event: NSEvent) {}
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .children: return spokenChildren
        case .role: return NSAccessibility.Role.group.rawValue
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityChildren() -> [Any]? { spokenChildren }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
}
