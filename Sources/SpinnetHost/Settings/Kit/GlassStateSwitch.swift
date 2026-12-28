import AppKit
import QuartzCore

final class GlassStateSwitch: NSControl, HostEnvironmentReading {
    /// Setting it from code moves the thumb without calling onChange.
    var isOn: Bool {
        didSet {
            guard oldValue != isOn else { return }
            refreshColors()
            moveThumb(animated: window != nil)
            sweep.removeAnimation(forKey: Self.sweepKey)
            if isOn, window != nil, !HostStyle.reduceMotion { startSweep() }
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
    var onChange: (Bool) -> Void

    private static let inset: CGFloat = 4
    private static let trackRadius = HostStyle.Settings.Radius.lg
    private static let thumbRadius = HostStyle.Settings.Radius.sm
    private static let sweepKey = "lightSweep"
    private let groove = SettingsCapsuleLayer()
    private let track = CALayer()
    private let thumbGlow = CALayer()
    private let thumb = SettingsCapsuleLayer()
    private let sweepClip = CALayer()
    private let sweep = CAGradientLayer()
    private let offLabel: HostLabel
    private let onLabel: HostLabel
    private var pressedHalf: Bool?
    private let halves = [false, true].map { _ in GlassStateSwitchHalf() }

    init(label: String, offTitle: String, onTitle: String, isOn: Bool, onChange: @escaping (Bool) -> Void) {
        self.isOn = isOn
        self.onChange = onChange
        let style = HostStyle.Settings.Font.cta
        offLabel = HostLabel(offTitle, style: style)
        onLabel = HostLabel(onTitle, style: style)
        super.init(frame: .zero)
        wantsLayer = true
        groove.shapeRadius = Self.trackRadius
        thumb.shapeRadius = Self.thumbRadius
        for part in [groove, track] { layer?.addSublayer(part) }
        track.addSublayer(thumbGlow)
        thumbGlow.addSublayer(thumb)
        thumb.insertUnderBorder(sweepClip)
        sweepClip.masksToBounds = true
        sweepClip.addSublayer(sweep)
        sweep.startPoint = CGPoint(x: 0, y: 0.5)
        sweep.endPoint = CGPoint(x: 1, y: 0.5)
        sweep.colors = [0.0, 0.75, 0.0].map { NSColor(white: 1, alpha: $0).cgColor }
        sweep.opacity = 0
        for half in halves {
            half.answerPointer(.row(radius: Self.thumbRadius, inset: NSSize(width: Self.inset, height: Self.inset)))
                .stateChanged = { [weak self] _ in self?.sinkThumb() }
            addSubview(half)
        }
        showKeyboardFocusOnly()
        for title in [offLabel, onLabel] {
            title.accessibilityKind = .hidden
            title.lineLimit = 1
            title.minimumScaleFactor = 0.7
            addSubview(title)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilitySubrole(.switch)
        setAccessibilityLabel(label)
        setAccessibilityChildren([])
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityValueDescription() -> String? { (isOn ? onLabel : offLabel).text }

    override var intrinsicContentSize: NSSize {
        let scale = hostEnvironment.textScale
        return NSSize(width: 264 * scale, height: HostStyle.Settings.Control.lg * scale)
    }

    override var isEnabled: Bool {
        didSet {
            halves.forEach { $0.isHidden = !isEnabled }
            if !isEnabled {
                pressedHalf = nil
                sweep.removeAnimation(forKey: Self.sweepKey)
            }
        }
    }

    override var acceptsFirstResponder: Bool { isEnabled }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { settingsCapsule(bounds, radius: Self.trackRadius).fill() }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); notifyHostEnvironmentReaders() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hostEnvironmentDidChange() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }

    func hostEnvironmentDidChange() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        withoutLayerActions {
            groove.resize(to: bounds)
            track.frame = bounds

            let size = thumbFrame.size
            let artwork = CGRect(origin: .zero, size: size)
            thumbGlow.bounds = artwork
            thumb.resize(to: artwork)
            sweepClip.frame = artwork
            sweepClip.cornerRadius = min(Self.thumbRadius, size.width / 2, size.height / 2)
            sweep.frame = CGRect(x: 0, y: 0, width: size.width * 0.4, height: size.height)
            updateGloss()
        }
        moveThumb(animated: false)
        let half = NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width / 2, height: bounds.height)
        halves[0].frame = half
        halves[1].frame = half.offsetBy(dx: half.width, dy: 0)
        placeSettingsLabel(offLabel, inside: half)
        placeSettingsLabel(onLabel, inside: half.offsetBy(dx: half.width, dy: 0))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressedHalf = half(at: event)
        if pressedHalf != nil { window?.makeFirstResponder(self) }
        showPress(event)
    }

    override func mouseDragged(with event: NSEvent) { showPress(event) }

    override func mouseUp(with event: NSEvent) {
        defer {
            pressedHalf = nil
            showPress(event)
        }
        guard isEnabled, let pressedHalf, half(at: event) == pressedHalf else { return }
        choose(pressedHalf)
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.charactersIgnoringModifiers == " " {
            if !event.isARepeat { choose(!isOn) }
        } else {
            super.keyDown(with: event)
        }
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isEnabled)
        case .subrole: return accessibilitySubrole()?.rawValue
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { NSNumber(value: isOn ? 1 : 0) }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityFrame() -> NSRect {
        let right = isOn ? max(bounds.maxX + 1, ceil(thumbFrame.minX + thumbFrame.width * 1.6)) : bounds.maxX + 1
        let rect = NSRect(x: bounds.minX - 1, y: bounds.minY - 2,
                          width: right - bounds.minX + 1, height: bounds.height + 2)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        choose(!isOn)
        return true
    }

    private func showPress(_ event: NSEvent) {
        for (index, half) in halves.enumerated() {
            if pressedHalf == (index == 1) { half.pointerFeedback?.follow(event) } else { half.pointerFeedback?.pressed = false }
        }
    }

    private func sinkThumb() {
        HostPointerMotion.apply(to: thumbGlow, hovered: false, pressed: halves.contains { $0.pointerFeedback?.state == .pressed },
                                round: false, animated: window != nil)
    }

    private func half(at event: NSEvent) -> Bool? {
        let point = convert(event.locationInWindow, from: nil)
        return bounds.contains(point) ? point.x >= bounds.midX : nil
    }

    private func choose(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        onChange(on)
    }

    private var thumbFrame: CGRect {
        let inset = Self.inset
        return CGRect(x: isOn ? bounds.midX + inset / 2 : bounds.minX + inset, y: bounds.minY + inset,
                      width: max(0, bounds.width / 2 - 1.5 * inset), height: max(0, bounds.height - 2 * inset))
    }

    private func moveThumb(animated: Bool) {
        let frame = thumbFrame
        let destination = CGPoint(x: frame.midX, y: frame.midY)
        guard destination != thumbGlow.position else { return }
        let previous = thumbGlow.presentation()?.position ?? thumbGlow.position
        withoutLayerActions {
            thumbGlow.position = destination
            if animated, HostStyle.reduceMotion { track.crossFade() }
            if animated, !HostStyle.reduceMotion, let motion = HostMotion.settle.animation(keyPath: "position") as? CABasicAnimation {
                motion.fromValue = NSValue(point: previous)
                thumbGlow.add(motion, forKey: "position")
            } else {
                thumbGlow.removeAnimation(forKey: "position")
            }
        }
    }

    private func refreshColors() {
        let dark = effectiveAppearance.isDark
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let accent = HostStyle.accent
                groove.setFill(HostStyle.Settings.fill)
                groove.setBorder(HostStyle.Chrome.line(0.06), width: HostStyle.Settings.hairline)
                if isOn {
                    thumb.setFill(HostStyle.faded(accent, 0.14))
                    thumb.setBorder(HostStyle.faded(accent, 0.22), width: 0.5)
                    thumb.setShadow(accent, radius: 7, down: 4, opacity: 0.24, followsFill: true)
                } else {
                    thumb.setFill(dark ? HostStyle.rgb(0x3A3D47) : .white)
                    thumb.setBorder(HostStyle.Chrome.line(0.10), width: 0.5)
                    thumb.setShadow(HostStyle.rgb(0x142850, alpha: 0.16), radius: 1.5, down: 1)
                }
                thumbGlow.shadowColor = accent.cgColor
                thumbGlow.shadowOpacity = isOn ? 0.18 : 0
                thumbGlow.shadowRadius = 11
                thumbGlow.shadowOffset = .zero
                updateGloss()
            }
        }
        offLabel.textColor = isOn ? HostStyle.Chrome.secondary : HostStyle.Chrome.label
        onLabel.textColor = isOn ? HostStyle.accent : HostStyle.Chrome.secondary
    }

    private func updateGloss() {
        let strength = (effectiveAppearance.isDark ? 0.12 : 0.90) * 0.55
        thumb.setGloss(NSColor(white: 1, alpha: strength), inset: thumb.bounds.width * 0.1,
                       height: thumb.bounds.height * 0.34)
    }

    private func startSweep() {
        let width = thumb.bounds.width
        guard width > 0 else { return }
        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = -width * 0.4
        slide.toValue = width * 1.4
        slide.duration = 0.7
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = (0...12).map { sin(.pi * Double($0) / 12) }
        pulse.duration = slide.duration

        let group = CAAnimationGroup()
        group.animations = [slide, pulse]
        group.duration = slide.duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.beginTime = sweep.convertTime(CACurrentMediaTime(), from: nil) + 0.12
        sweep.add(group, forKey: Self.sweepKey)
    }
}

private final class GlassStateSwitchHalf: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
