import AppKit

/// The Open Menu card at the foot of Settings Navigation.
final class SettingsTriggerStatusBarView: HostView {
    private let trigger: MenuTriggerModel
    private let privacy: PrivacyPermissionsModel
    private let onToggle: () -> Void
    private let glass = SettingsGlassView(cornerRadius: HostStyle.Settings.Radius.lg)
    private let panelButton = SettingsTriggerPanelButton()
    private let badge = HostView()
    private let mark = HostIconView(.mouse, size: 18, color: HostStyle.accent)
    private let dot = CALayer()
    private let dotRing = CALayer()
    private let title = HostLabel(localized("Open Menu"), style: HostStyle.Settings.Font.bodyStrong)
    private let reason = HostLabel(style: HostStyle.Settings.Font.caption, color: HostStyle.Chrome.secondary)
    private let mouse = HostIconView(.mouse, size: 13, color: HostStyle.accent)
    private let keyboard = HostIconView(.keyboard, size: 13, color: HostStyle.accent)
    private let trackpad = TrackpadFingersGlyphView(tint: HostStyle.accent)
    private var state: SettingsTriggerStatusBar.State = .ready
    var isPanelOpen = false { didSet { if oldValue != isPanelOpen { refreshLayerColors() } } }

    init(trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel, onToggle: @escaping () -> Void) {
        self.trigger = trigger
        self.privacy = privacy
        self.onToggle = onToggle
        super.init()
        pinGeneralContent(glass)
        let content = glass.contentView
        panelButton.installSettingsCell(title: "", target: self, action: #selector(toggle)) { [weak self] in
            self?.refreshLayerColors()
        }
        panelButton.layer?.cornerRadius = HostStyle.Settings.Radius.lg
        panelButton.layer?.cornerCurve = .continuous
        panelButton.setAccessibilityHelp(localized("Open Menu"))
        mark.templateImage = SpinnetMark.templateImage(side: mark.size)
        let badgeSide = HostStyle.Settings.Control.sm
        badge.layer?.cornerRadius = badgeSide / 2
        content.layer?.addSublayer(dotRing)
        content.layer?.addSublayer(dot)
        dotRing.zPosition = 1
        dot.zPosition = 2
        badge.addSubview(mark)
        for label in [title, reason] {
            label.accessibilityKind = .hidden
            label.lineLimit = 1
            label.minimumScaleFactor = 0.5
        }
        content.addSubview(panelButton)
        // The card is one button: its artwork sits inside it, so every
        // point of the card is the button's.
        for view in [badge, title, reason, mouse, keyboard, trackpad] { panelButton.addSubview(view) }
        setAccessibilityChildren([panelButton])
        observe(trigger)
        observe(privacy)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: HostStyle.Settings.sidebarWidth - 2 * HostStyle.Settings.Space.s2_5,
               height: HostStyle.Settings.sidebarFootHeight)
    }

    override func applyModelState() {
        let accessibilityGranted = privacy.accessibilityPermissionGranted
        let hasMouseConflict = !trigger.mouseInputConflicts.isEmpty
        state = SettingsTriggerStatusBar.state(enabled: trigger.isEnabled, accessibilityGranted: accessibilityGranted,
                                               hasMouseConflict: hasMouseConflict, usesAccessibility: true)
        reason.text = SettingsTriggerStatusBar.detail(state: state, accessibilityGranted: accessibilityGranted)
        reason.isHidden = state == .ready
        mouse.isHidden = state != .ready
        keyboard.isHidden = state != .ready || trigger.keyboardShortcut == nil
        trackpad.isHidden = state != .ready || trigger.trackpadTrigger == .off
        panelButton.setAccessibilityLabel(SettingsTriggerStatusBar.accessibilityLabel(state: state,
            mouse: MouseTriggerButton.displayName(for: trigger.mouseButton),
            shortcut: trigger.keyboardShortcut?.displayValue, fingers: trigger.trackpadTrigger.fingerCount))
        panelButton.toolTip = state == .off ? localized("Turn On") : localized("Open Menu")
        refreshLayerColors()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        panelButton.frame = bounds
        let inset = HostStyle.Settings.Space.s2_5
        let side = HostStyle.Settings.Control.sm
        badge.frame = NSRect(x: inset, y: pixelRounded((bounds.height - side) / 2), width: side, height: side)
        let markOffset = (side - mark.size) / 2
        mark.frame = NSRect(x: markOffset, y: markOffset, width: mark.size, height: mark.size)
        let dotSide = HostStyle.Settings.Space.s2
        withoutLayerActions {
            dot.frame = NSRect(x: badge.frame.maxX - dotSide + 1, y: badge.frame.maxY - dotSide + 1,
                               width: dotSide, height: dotSide)
            dot.cornerRadius = dotSide / 2
            dotRing.frame = dot.frame.insetBy(dx: -1.5, dy: -1.5)
            dotRing.cornerRadius = dotRing.bounds.width / 2
        }

        let x = badge.frame.maxX + inset
        let width = max(0, bounds.width - x - inset)
        let glyphSide = mouse.size
        let titleHeight = settingsLabelHeight(title, width: width)
        let detailHeight = reason.isHidden ? glyphSide : settingsLabelHeight(reason, width: width)
        let gap: CGFloat = 2
        let y = pixelRounded((bounds.height - titleHeight - gap - detailHeight) / 2)
        title.frame = NSRect(x: x, y: y, width: width, height: titleHeight)
        let detailY = y + titleHeight + gap
        reason.frame = NSRect(x: x, y: detailY, width: width, height: detailHeight)
        var glyphX = x
        for glyph in [mouse, keyboard, trackpad] where !glyph.isHidden {
            glyph.frame = NSRect(x: glyphX, y: detailY, width: glyphSide, height: glyphSide)
            glyphX += glyphSide + 7
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor, bounds.contains(convert(point, from: superview)) else { return nil }
        return panelButton
    }

    override func updateLayerColors() {
        let tint: NSColor = switch state {
        case .ready: .systemGreen
        case .needsAttention: .systemOrange
        case .off: HostStyle.Chrome.tertiary
        }
        // The glass content is hosted by AppKit. Resolve the text colour
        // with the card's appearance before updating its separate content view.
        if let secondary = HostStyle.Chrome.secondary.usingColorSpace(.sRGB), reason.textColor != secondary {
            reason.textColor = secondary
        }
        withoutLayerActions {
            badge.layer?.backgroundColor = HostStyle.faded(HostStyle.accent, HostStyle.Settings.badgeTint).cgColor
            dot.backgroundColor = tint.cgColor
            dotRing.backgroundColor = HostStyle.Settings.sidebarBadgeRing.cgColor
            panelButton.layer?.backgroundColor = (isPanelOpen || panelButton.isHighlighted
                ? HostStyle.Settings.fill : .clear).cgColor
            trackpad.tint = HostStyle.accent
        }
    }

    @objc private func toggle() {
        if trigger.isEnabled { onToggle() } else { trigger.isEnabled = true }
    }
}

private final class SettingsTriggerPanelButton: NSButton {
    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .children: return []
        case .value: return nil
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
}

/// The trackpad outline and three fingertips, on the original 24-point grid.
final class TrackpadFingersGlyphView: NSView {
    var tint: NSColor { didSet { needsDisplay = true } }

    init(tint: NSColor = .labelColor) {
        self.tint = tint
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let unit = bounds.width / 24
        let pad = CGRect(x: 3.5 * unit, y: 5.5 * unit, width: 17 * unit, height: 13 * unit)
        context.setStrokeColor(tint.cgColor)
        context.setLineWidth(1.6 * unit)
        context.addPath(StageGlassView.outline(in: pad, radius: 2.6 * unit))
        context.strokePath()
        context.setFillColor(tint.cgColor)
        let radius = 1.15 * unit
        for (x, y) in [(9.0, 11.2), (12.0, 10.4), (15.0, 11.2)] {
            context.fillEllipse(in: CGRect(x: x * unit - radius, y: y * unit - radius,
                                          width: 2 * radius, height: 2 * radius))
        }
    }
}
