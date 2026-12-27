import AppKit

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
    private let onParts = HostView()
    private let offParts = HostView()
    private let offTitle = HostLabel("Spinnet", style: HostStyle.Settings.Font.bodyStrong)
    private let turnOn = PanelPillButton(title: localized("Turn On"), prominent: true) {}
    private let effects = SettingsTurnOnEffects()
    private var hovered = false
    private var turnsOnWithMotion = false
    private var turnOnStart: TimeInterval = 0
    private var turnOnScale = 1.0
    private var turnOnFrames: DisplayFrames?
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
            self?.updatePointerLook()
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
        // The whole card is the button; this one only shows what a click does.
        turnOn.setAccessibilityElement(false)
        turnOn.refusesFirstResponder = true
        for label in [title, reason, offTitle] {
            label.accessibilityKind = .hidden
            label.lineLimit = 1
            label.minimumScaleFactor = 0.5
        }
        content.addSubview(panelButton)
        for view in [title, reason, mouse, keyboard, trackpad] { onParts.addSubview(view) }
        for view in [offTitle, turnOn] { offParts.addSubview(view) }
        for view in [offParts, onParts, effects.flood, badge] { panelButton.addSubview(view) }
        effects.install(in: self, dotLayer: content.layer)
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
        reason.isHidden = state != .needsAttention
        mouse.isHidden = state != .ready
        keyboard.isHidden = state != .ready || trigger.keyboardShortcut == nil
        trackpad.isHidden = state != .ready || trigger.trackpadTrigger == .off
        panelButton.setAccessibilityLabel(SettingsTriggerStatusBar.accessibilityLabel(state: state,
            mouse: MouseTriggerButton.displayName(for: trigger.mouseButton),
            shortcut: trigger.keyboardShortcut?.displayValue, fingers: trigger.trackpadTrigger.fingerCount))
        panelButton.toolTip = state == .off ? localized("Turn On") : localized("Open Menu")
        if state == .off {
            turnOnFrames = nil
        } else if turnsOnWithMotion {
            startTurnOnMotion()
        }
        turnsOnWithMotion = false
        refreshLayerColors()
        updatePointerLook()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        panelButton.frame = bounds
        for view in [onParts, offParts, effects.flood] { view.frame = bounds }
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

        let edge = HostStyle.Settings.Space.s3
        let gapToButton = HostStyle.Settings.Space.s2
        let button = turnOn.intrinsicContentSize
        let buttonWidth = min(button.width, max(0, bounds.width - x - gapToButton - edge - 24))
        turnOn.frame = NSRect(x: bounds.width - edge - buttonWidth, y: pixelRounded((bounds.height - button.height) / 2),
                              width: buttonWidth, height: button.height)
        let offWidth = max(0, turnOn.frame.minX - gapToButton - x)
        let offHeight = settingsLabelHeight(offTitle, width: offWidth)
        offTitle.frame = NSRect(x: x, y: pixelRounded((bounds.height - offHeight) / 2), width: offWidth, height: offHeight)
        effects.place(card: bounds, from: turnOn.frame, to: badge.frame, dot: dot.frame, title: offTitle.frame)
        show(moment)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor, bounds.contains(convert(point, from: superview)) else { return nil }
        return panelButton
    }

    override func updateLayerColors() {
        let tint = statusTint
        // The glass content is hosted by AppKit. Resolve the text colour
        // with the card's appearance before updating its separate content view.
        if let secondary = HostStyle.Chrome.secondary.usingColorSpace(.sRGB), reason.textColor != secondary {
            reason.textColor = secondary
        }
        effects.updateColors(dot: tint)
        show(moment)
        withoutLayerActions {
            dotRing.backgroundColor = HostStyle.Settings.sidebarBadgeRing.cgColor
            panelButton.layer?.backgroundColor = (isPanelOpen || panelButton.isHighlighted
                ? HostStyle.Settings.fill : .clear).cgColor
            trackpad.tint = HostStyle.accent
        }
    }

    private var statusTint: NSColor {
        switch state {
        case .ready: .systemGreen
        case .needsAttention: .systemOrange
        case .off: .systemGray
        }
    }

    @objc private func toggle() {
        // A click from the keyboard or VoiceOver lets go of the button without
        // telling its cell, which would leave the pressed tint on the card.
        DispatchQueue.main.async { [weak self] in
            self?.refreshLayerColors()
            self?.updatePointerLook()
        }
        guard !trigger.isEnabled else { return onToggle() }
        turnsOnWithMotion = window != nil && !HostStyle.reduceMotion
        trigger.isEnabled = true
    }

    // MARK: Turning on

    var isTurningOn: Bool { turnOnFrames != nil }

    private var moment: SettingsTurnOnMoment {
        guard isTurningOn else { return state == .off ? .start : .end }
        return SettingsTurnOnMoment(time: ProcessInfo.processInfo.systemUptime - turnOnStart)
    }

    private func startTurnOnMotion() {
        turnOnStart = ProcessInfo.processInfo.systemUptime
        turnOnScale = Double((layer?.presentation() ?? layer)?.transform.m11 ?? 1)
        turnOnFrames = DisplayFrames(of: self) { [weak self] in self?.stepTurnOnMotion() }
    }

    private func stepTurnOnMotion() {
        guard moment.time >= SettingsTurnOnMoment.duration else { return show(moment) }
        endTurnOnMotion()
    }

    private func endTurnOnMotion() {
        guard isTurningOn else { return }
        turnOnFrames = nil
        show(moment)
        updatePointerLook()
    }

    private func show(_ moment: SettingsTurnOnMoment) {
        onParts.isHidden = !moment.showsOpenMenu
        offParts.isHidden = moment.showsOpenMenu
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let off = HostStyle.Settings.sidebarOffMark
                let color = off.mixed(with: .white, moment.markWhite).mixed(with: HostStyle.accent, moment.markOn)
                if mark.color != color { mark.color = color }
                badge.layer?.backgroundColor = HostStyle.Settings.sidebarOffBadge
                    .mixed(with: NSColor(white: 1, alpha: 0.22), moment.markWhite)
                    .mixed(with: HostStyle.faded(HostStyle.accent, HostStyle.Settings.badgeTint), moment.markOn).cgColor
                dot.backgroundColor = NSColor.systemGray.mixed(with: statusTint, moment.dotOn).cgColor
                dot.transform = CATransform3DMakeScale(moment.dotScale, moment.dotScale, 1)
                dotRing.transform = dot.transform
                badge.layer?.transform = .scale(moment.markScale, about: badge.layer?.turningCentre ?? .zero)
                title.layer?.transform = CATransform3DMakeTranslation(0, 8 * (1 - moment.titleRise), 0)
                let glyphs: [NSView] = [mouse, keyboard, trackpad].filter { !$0.isHidden }
                for (index, glyph) in glyphs.enumerated() {
                    glyph.layer?.transform = .scale(moment.glyphScale(index), about: glyph.layer?.turningCentre ?? .zero)
                }
                effects.show(moment)
                if isTurningOn {
                    layer?.removeAnimation(forKey: "transform")
                    layer?.transform = .scale(moment.cardScale(from: turnOnScale), about: layer?.turningCentre ?? .zero)
                }
            }
        }
    }

    // MARK: Pointer

    /// Only the card that turns Spinnet on answers the pointer with its size.
    private func updatePointerLook() {
        guard let layer, !isTurningOn else { return }
        let isOff = state == .off
        HostPointerMotion.apply(to: layer, hovered: isOff && hovered, pressed: isOff && panelButton.isHighlighted,
                                round: false, animated: window != nil)
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; updatePointerLook() }
    override func mouseExited(with event: NSEvent) { hovered = false; updatePointerLook() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hovered = false
        endTurnOnMotion()
        updatePointerLook()
        trackPointer()
    }

    override func viewDidHide() {
        super.viewDidHide()
        hovered = false
        endTurnOnMotion()
        updatePointerLook()
    }
}

/// What the card shows only while it turns on: the accent that floods it, the
/// rings around it and the dots leaving the mark.
@MainActor
private final class SettingsTurnOnEffects {
    let flood = HostView()
    private let fill = CAGradientLayer()
    private let floodMask = CAShapeLayer()
    private let name = HostLabel("Spinnet", style: HostStyle.Settings.Font.bodyStrong, color: .white)
    private let rings = [CAShapeLayer(), CAShapeLayer()]
    private let sparks = (0..<8).map { _ in CALayer() }
    private let pulse = CALayer()
    private var card = CGRect.zero
    private var origin = CGPoint.zero
    private var mark = CGPoint.zero
    private var dot = CGRect.zero

    func install(in view: NSView, dotLayer: CALayer?) {
        flood.layer?.cornerRadius = HostStyle.Settings.Radius.lg
        flood.layer?.cornerCurve = .continuous
        flood.layer?.masksToBounds = true
        flood.layer?.insertSublayer(fill, at: 0)
        flood.layer?.mask = floodMask
        floodMask.fillRule = .evenOdd
        name.accessibilityKind = .hidden
        name.lineLimit = 1
        name.minimumScaleFactor = 0.5
        flood.addSubview(name)
        for ring in rings {
            ring.fillRule = .evenOdd
            ring.zPosition = 3
            view.layer?.addSublayer(ring)
        }
        for spark in sparks {
            spark.zPosition = 4
            view.layer?.addSublayer(spark)
        }
        dotLayer?.addSublayer(pulse)
    }

    func place(card: CGRect, from button: CGRect, to badge: CGRect, dot: CGRect, title: CGRect) {
        self.card = card
        origin = CGPoint(x: button.midX, y: button.midY)
        mark = CGPoint(x: badge.midX, y: badge.midY)
        self.dot = dot
        name.frame = title
        withoutLayerActions {
            fill.frame = card
            floodMask.frame = card
            for ring in rings { ring.frame = card }
        }
    }

    func updateColors(dot tint: NSColor) {
        withoutLayerActions {
            let accent = HostStyle.accent
            fill.colors = [accent.mixed(with: .white, 0.18).cgColor, accent.cgColor]
            for ring in rings { ring.fillColor = accent.cgColor }
            for spark in sparks { spark.backgroundColor = accent.mixed(with: .white, 0.33).cgColor }
            pulse.backgroundColor = tint.cgColor
        }
    }

    func show(_ moment: SettingsTurnOnMoment) {
        flood.isHidden = moment.flood <= 0 || moment.reveal >= 1
        if !flood.isHidden {
            let path = CGMutablePath()
            path.addEllipse(in: circle(at: origin, moment.flood))
            path.addEllipse(in: circle(at: mark, moment.reveal))
            floodMask.path = path
        }
        for (ring, progress) in zip(rings, moment.rings) {
            ring.isHidden = progress <= 0 || progress >= 1
            guard !ring.isHidden else { continue }
            let spread = 14 * easeOut(progress)
            let path = CGMutablePath()
            path.addPath(StageGlassView.outline(in: card.insetBy(dx: -spread, dy: -spread), radius: HostStyle.Settings.Radius.lg + spread))
            path.addPath(StageGlassView.outline(in: card, radius: HostStyle.Settings.Radius.lg))
            ring.path = path
            ring.opacity = Float(0.38 * (1 - progress))
        }
        let burst = moment.burst
        for (index, spark) in sparks.enumerated() {
            spark.isHidden = burst <= 0 || burst >= 1
            let angle = (Double(index) + 0.5) * .pi / 4
            let away = 14 + 18 * easeOut(burst)
            let side = 6 * (1 - burst * burst)
            spark.frame = CGRect(x: mark.x + cos(angle) * away - side / 2, y: mark.y + sin(angle) * away - side / 2,
                                 width: side, height: side)
            spark.cornerRadius = side / 2
        }
        pulse.isHidden = moment.dotPulse <= 0 || moment.dotPulse >= 1
        let spread = 1.5 + 7 * easeOut(moment.dotPulse)
        pulse.frame = dot.insetBy(dx: -spread, dy: -spread)
        pulse.cornerRadius = pulse.bounds.width / 2
        pulse.opacity = Float(0.5 * (1 - moment.dotPulse))
    }

    /// A circle that covers the whole card once it is fully open.
    private func circle(at centre: CGPoint, _ progress: Double) -> CGRect {
        let reach = hypot(max(centre.x - card.minX, card.maxX - centre.x), card.height / 2) * 1.05 * progress
        return CGRect(x: centre.x - reach, y: centre.y - reach, width: 2 * reach, height: 2 * reach)
    }
}

private extension NSColor {
    /// Both ends stay the colours they are, so a card at rest keeps following the system's.
    func mixed(with other: NSColor, _ progress: Double) -> NSColor {
        guard progress > 0 else { return self }
        guard progress < 1, let from = usingColorSpace(.sRGB), let to = other.usingColorSpace(.sRGB) else { return other }
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return NSColor(srgbRed: mix(from.redComponent, to.redComponent), green: mix(from.greenComponent, to.greenComponent),
                       blue: mix(from.blueComponent, to.blueComponent), alpha: mix(from.alphaComponent, to.alphaComponent))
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
