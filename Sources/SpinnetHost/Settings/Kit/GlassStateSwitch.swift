import AppKit
import QuartzCore

/// GlassStateSwitch: Off | On as a glass groove, 264 × 44 points (size.control.lg)
/// at the Text Size, radius 14 (radius.lg), with a glossy thumb of radius 10
/// (radius.sm), 4 in, that slides to the chosen side (DESIGN.md, General).
/// - On: the thumb takes the accent and glows, and a band of light
///   (LightSweep) crosses it once as it arrives: 0.7 s ease-out after a
///   0.12 s delay, brightest midway. There is no sweep under Reduce Motion.
/// - The slide uses HostMotion.settle.
/// - Each half is a click target; the titles are 14 pt semibold (font.cta),
///   Secondary when not chosen, and shrink to 0.7 before they are cut.
/// VoiceOver reads one switch named `label` with the value 0 or 1, as the
/// SwiftUI original's Toggle representation does.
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
    private let grooveLip = SettingsCapsuleLayer()
    private let groove = SettingsCapsuleLayer()
    private let recessedShadow = GlassSwitchRecess()
    private let thumbGlow = CALayer()
    private let thumb = SettingsCapsuleLayer()
    private let sweepClip = CALayer()
    private let sweep = CAGradientLayer()
    private let offLabel: HostLabel
    private let onLabel: HostLabel
    private var pressedHalf: Bool?

    init(label: String, offTitle: String, onTitle: String, isOn: Bool, onChange: @escaping (Bool) -> Void) {
        self.isOn = isOn
        self.onChange = onChange
        let style = HostTextStyle(size: 14, weight: .semibold)
        offLabel = HostLabel(offTitle, style: style)
        onLabel = HostLabel(onTitle, style: style)
        super.init(frame: .zero)
        wantsLayer = true
        focusRingType = .exterior
        for part in [grooveLip, groove] { part.shapeRadius = Self.trackRadius }
        thumb.shapeRadius = Self.thumbRadius
        recessedShadow.radius = Self.trackRadius
        for part in [grooveLip, groove, thumbGlow] { layer?.addSublayer(part) }
        groove.insertUnderBorder(recessedShadow)
        thumbGlow.addSublayer(thumb)
        thumb.insertUnderBorder(sweepClip)
        sweepClip.masksToBounds = true
        sweepClip.addSublayer(sweep)
        sweep.startPoint = CGPoint(x: 0, y: 0.5)
        sweep.endPoint = CGPoint(x: 1, y: 0.5)
        sweep.colors = [0.0, 0.75, 0.0].map { NSColor(white: 1, alpha: $0).cgColor }
        sweep.opacity = 0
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

    override var intrinsicContentSize: NSSize {
        let scale = hostEnvironment.textScale
        return NSSize(width: 264 * scale, height: HostStyle.Settings.Control.lg * scale)
    }

    override var isEnabled: Bool {
        didSet {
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
            grooveLip.resize(to: bounds.offsetBy(dx: 0, dy: -1))
            groove.resize(to: bounds)
            recessedShadow.frame = groove.bounds
            recessedShadow.contentsScale = window?.backingScaleFactor ?? 1
            recessedShadow.setNeedsDisplay()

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
        placeSettingsLabel(offLabel, inside: half)
        placeSettingsLabel(onLabel, inside: half.offsetBy(dx: half.width, dy: 0))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressedHalf = half(at: event)
        if pressedHalf != nil { window?.makeFirstResponder(self) }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressedHalf = nil }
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
        // The SwiftUI Toggle's frame includes the groove's edge and, when
        // on, the end of the accent thumb's sweep.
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
        return CGRect(x: isOn ? bounds.midX : bounds.minX + inset, y: bounds.minY + inset,
                      width: max(0, bounds.width / 2 - inset), height: max(0, bounds.height - 2 * inset))
    }

    private func moveThumb(animated: Bool) {
        let frame = thumbFrame
        let destination = CGPoint(x: frame.midX, y: frame.midY)
        guard destination != thumbGlow.position else { return }
        let previous = thumbGlow.presentation()?.position ?? thumbGlow.position
        withoutLayerActions {
            thumbGlow.position = destination
            if animated, let motion = HostMotion.settle.animation(keyPath: "position") as? CABasicAnimation {
                motion.fromValue = NSValue(point: previous)
                thumbGlow.add(motion, forKey: "position")
            } else {
                thumbGlow.removeAnimation(forKey: "position")
            }
        }
    }

    private func refreshColors() {
        let dark = effectiveAppearance.isDark
        let white: (CGFloat) -> NSColor = { NSColor(white: 1, alpha: $0) }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let accent = HostStyle.accent
                grooveLip.setFill(white(dark ? 0.06 : 0.9))
                let grooveTop = dark ? NSColor(white: 0, alpha: 0.25) : HostStyle.rgb(0x162450, alpha: 0.06)
                groove.setFill(gradient(from: grooveTop, to: white(dark ? 0.04 : 0.35)))
                groove.setBorder(HostStyle.Chrome.line(0.10), width: 0.5)
                recessedShadow.tint = HostStyle.rgb(0x142850, alpha: dark ? 0.40 : 0.14).cgColor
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
        // Position is at the centre of the 0.4-width gradient.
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


/// The 2-point stroke is blurred before clipping, so only the part that
/// falls into the groove remains. Move the stroke's source offscreen to draw
/// just its shadow.
private final class GlassSwitchRecess: CALayer {
    var tint: CGColor? { didSet { setNeedsDisplay() } }
    var radius: CGFloat? { didSet { setNeedsDisplay() } }

    override func draw(in context: CGContext) {
        let outline = settingsCapsulePath(bounds, radius: radius)
        let offset = bounds.width + 4
        context.addPath(outline)
        context.clip()
        context.setShadow(offset: CGSize(width: -offset, height: -1), blur: 1, color: tint)
        context.translateBy(x: offset, y: 0)
        context.addPath(outline)
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(2)
        context.strokePath()
    }
}

/// Interpolate the groove's colour weighted by opacity, as SwiftUI does.
/// Quartz's gradient otherwise mixes the more transparent colour at full
/// strength into the stops between the endpoints.
private func gradient(from top: NSColor, to bottom: NSColor) -> [NSColor] {
    guard let top = top.usingColorSpace(.sRGB), let bottom = bottom.usingColorSpace(.sRGB) else { return [top, bottom] }
    return (0...8).map { stop in
        let t = CGFloat(stop) / 8
        let start = (1 - t) * top.alphaComponent
        let end = t * bottom.alphaComponent
        let alpha = start + end
        return NSColor(srgbRed: (start * top.redComponent + end * bottom.redComponent) / alpha,
                       green: (start * top.greenComponent + end * bottom.greenComponent) / alpha,
                       blue: (start * top.blueComponent + end * bottom.blueComponent) / alpha, alpha: alpha)
    }
}
