import AppKit

/// The trigger summary at the foot of Settings Navigation: a single-layer
/// card 10 in from the sidebar's edges, its corners concentric with the
/// window's (radius.lg). The sidebar is already glass, so the card is not.
final class SettingsTriggerStatusBarView: HostView {
    private let trigger: MenuTriggerModel
    private let privacy: PrivacyPermissionsModel
    private let onToggle: () -> Void
    private let panelButton = SettingsTriggerPanelButton()
    private let indicators = HostView()
    private let offLabel = HostLabel(localized("Spinnet is off"), style: HostTextStyle(size: 12, weight: .semibold),
                                     color: HostStyle.Chrome.secondary)
    private let turnOn: GlassAccentPillButton
    private let dot = CALayer()
    private let halo = CALayer()
    private let mouse = HostIconView(.mouse, size: 15)
    private let keyboard = HostIconView(.keyboard, size: 15)
    private let trackpad = TrackpadFingersGlyphView()
    private let warning = HostIconView(.warning, size: 13, color: .systemOrange)
    private let caret = HostIconView(.caretRight, size: 11, color: HostStyle.Chrome.tertiary)
    private var chips: [HostView] = []
    private var state: SettingsTriggerStatusBar.State = .ready
    var isPanelOpen = false { didSet { if oldValue != isPanelOpen { refreshLayerColors() } } }

    init(trigger: MenuTriggerModel, privacy: PrivacyPermissionsModel, onToggle: @escaping () -> Void) {
        self.trigger = trigger
        self.privacy = privacy
        self.onToggle = onToggle
        turnOn = GlassAccentPillButton(title: localized("Turn On")) { trigger.isEnabled = true }
        super.init()
        panelButton.installSettingsCell(title: "", target: self, action: #selector(toggle))
        panelButton.focusRingType = .none
        panelButton.toolTip = localized("Open Menu")
        panelButton.setAccessibilityHelp(localized("Open Menu"))
        addSubview(panelButton)
        addSubview(indicators)
        indicators.layer?.addSublayer(halo)
        indicators.layer?.addSublayer(dot)
        for glyph in [mouse, keyboard, trackpad] {
            let chip = HostView()
            chip.layer?.cornerRadius = 7
            chip.layer?.cornerCurve = .continuous
            chip.addSubview(glyph)
            chips.append(chip)
            indicators.addSubview(chip)
        }
        indicators.addSubview(warning)
        indicators.addSubview(caret)
        addSubview(offLabel)
        addSubview(turnOn)
        for view in [self, panelButton] {
            view.wantsLayer = true
            view.layer?.cornerRadius = HostStyle.Settings.Radius.lg
            view.layer?.cornerCurve = .continuous
        }
        layer?.borderWidth = HostStyle.Settings.hairline
        observeDisplayOptionsForColors()
        offLabel.lineLimit = 1
        observe(trigger)
        observe(privacy)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: 180, height: HostStyle.Settings.Control.lg) }

    override func applyModelState() {
        state = SettingsTriggerStatusBar.state(enabled: trigger.isEnabled,
            accessibilityGranted: privacy.accessibilityPermissionGranted,
            hasMouseConflict: !trigger.mouseInputConflicts.isEmpty, usesAccessibility: true)
        let off = state == .off
        panelButton.isHidden = off
        offLabel.isHidden = !off
        turnOn.isHidden = !off
        chips.forEach { $0.isHidden = off }
        caret.isHidden = off
        warning.isHidden = state != .needsAttention
        let spokenLabel = SettingsTriggerStatusBar.accessibilityLabel(state: state,
            mouse: MouseTriggerButton.displayName(for: trigger.mouseButton),
            shortcut: trigger.keyboardShortcut?.displayValue, fingers: trigger.trackpadTrigger.fingerCount)
        if off {
            turnOn.spokenLabel = spokenLabel
        } else {
            panelButton.setAccessibilityLabel(spokenLabel)
        }
        setAccessibilityChildren(off ? [offLabel, turnOn] : [panelButton])
        refreshLayerColors()
        needsLayout = true
    }

    private func centred(_ height: CGFloat) -> CGFloat { pixelRounded((bounds.height - height) / 2) }

    override func layout() {
        super.layout()
        panelButton.frame = bounds
        indicators.frame = bounds
        withoutLayerActions {
            // Centred in the bar, rounded to the pixel grid as SwiftUI does.
            dot.frame = NSRect(x: 14, y: centred(7), width: 7, height: 7)
            dot.cornerRadius = 3.5
            halo.frame = NSRect(x: 11, y: centred(13), width: 13, height: 13)
            halo.cornerRadius = 6.5
        }
        for (index, chip) in chips.enumerated() {
            chip.frame = NSRect(x: CGFloat(30 + index * 29), y: centred(24), width: 27, height: 24)
            chip.subviews.first?.frame = NSRect(x: 6, y: pixelRounded(4.5), width: 15, height: 15)
        }
        warning.frame = NSRect(x: 123, y: centred(13), width: 13, height: 13)
        caret.frame = NSRect(x: bounds.width - 21, y: centred(11), width: 11, height: 11)

        let titleSpace = max(0, bounds.width - 30 - 10 - 6)
        var buttonSize = turnOn.intrinsicContentSize
        buttonSize.width = min(buttonSize.width, max(0, (titleSpace / 2).rounded(.down) - 1))
        turnOn.frame = NSRect(x: bounds.width - 10 - buttonSize.width, y: centred(buttonSize.height),
                              width: buttonSize.width, height: buttonSize.height)
        let labelSize = offLabel.intrinsicContentSize
        offLabel.frame = NSRect(x: 30, y: centred(labelSize.height),
                                width: max(0, min(labelSize.width, turnOn.frame.minX - 36)), height: labelSize.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, bounds.contains(convert(point, from: superview)) else { return nil }
        if state != .off { return panelButton }
        return turnOn.hitTest(convert(point, from: superview))
    }

    override func updateLayerColors() {
        let tint: NSColor = switch state {
        case .ready: .systemGreen
        case .needsAttention: .systemOrange
        case .off: HostStyle.Chrome.tertiary
        }
        withoutLayerActions {
            layer?.backgroundColor = HostStyle.Settings.cardFill.cgColor
            layer?.borderColor = HostStyle.Settings.cardLine.cgColor
            dot.backgroundColor = tint.cgColor
            halo.backgroundColor = HostStyle.faded(tint, 0.18).cgColor
            panelButton.layer?.backgroundColor = HostStyle.Chrome.well(isPanelOpen ? 0.06 : 0).cgColor
            for (chip, lit) in zip(chips, [true, trigger.keyboardShortcut != nil, trigger.trackpadTrigger != .off]) {
                chip.layer?.backgroundColor = (lit ? HostStyle.faded(HostStyle.accent, 0.12) : HostStyle.Chrome.well(0.05)).cgColor
                let color = lit ? HostStyle.accent : HostStyle.faded(HostStyle.Chrome.tertiary, 0.6)
                (chip.subviews.first as? HostIconView)?.color = color
                (chip.subviews.first as? TrackpadFingersGlyphView)?.tint = color
            }
        }
    }

    @objc private func toggle() { onToggle() }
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
