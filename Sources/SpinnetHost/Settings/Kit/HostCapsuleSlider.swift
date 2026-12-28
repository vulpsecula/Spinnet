import AppKit

final class HostCapsuleSlider: NSControl {
    /// Setting it from code moves the thumb without calling onChange.
    var value: TimeInterval {
        get { currentValue }
        set { setValue(newValue) }
    }
    var range: ClosedRange<TimeInterval> {
        didSet {
            stops = Self.stops(in: range, step: step)
            setValue(value)
            rest(at: fraction(of: value))
        }
    }
    /// The multiples of `step` in the range, and both its ends.
    private(set) var stops: [TimeInterval]
    private let step: TimeInterval
    var onChange: (TimeInterval) -> Void
    var onEngagedChange: ((Bool) -> Void)?
    private(set) var isEngaged = false {
        didSet {
            pointerFeedback?.hovered = isEngaged
            if isEngaged != oldValue { onEngagedChange?(isEngaged) }
        }
    }

    private static let thumbWidth = HostStyle.Settings.Control.xs
    private let track = SettingsCapsuleLayer()
    private let fill = SettingsCapsuleLayer()
    private let thumb = SettingsCapsuleLayer()
    private let thumbFace = HostCapsuleSliderThumbFace()
    private var currentValue: TimeInterval
    private var isDragging = false { didSet { pointerFeedback?.pressed = isDragging } }
    /// Where along its travel the thumb belongs, 0 to 1: under the pointer
    /// during a drag, at the value otherwise.
    private var place: CGFloat = 0
    private var glide = HostSpring(0, motion: .settle)
    private var frames: DisplayFrames?
    private var lastFrame: TimeInterval = 0

    init(value: TimeInterval, range: ClosedRange<TimeInterval>, step: TimeInterval, onChange: @escaping (TimeInterval) -> Void) {
        currentValue = value.isNaN ? range.lowerBound : min(max(value, range.lowerBound), range.upperBound)
        self.range = range
        self.step = step
        stops = Self.stops(in: range, step: step)
        self.onChange = onChange
        super.init(frame: .zero)
        place = fraction(of: currentValue)
        wantsLayer = true
        for part in [track, fill, thumb] { layer?.addSublayer(part) }
        // The thumb is white in Dark too, where the tint would be white on white.
        thumbFace.appearance = NSAppearance(named: .aqua)
        addSubview(thumbFace)
        answerPointer(.init(tint: .quiet, shape: .pill, motion: .still), in: thumbFace, tracksPointer: false)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityChildren([])
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: HostStyle.Settings.Control.xs) }
    override var isEnabled: Bool {
        didSet {
            if !isEnabled { endInput() }
            pointerFeedback?.refresh()
            refreshColors()
        }
    }

    override var acceptsFirstResponder: Bool { isEnabled }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { settingsCapsule(bounds).fill() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }

    override func layout() {
        super.layout()
        placeParts()
    }

    private func placeParts() {
        let center = bounds.minX + Self.thumbWidth / 2 + travel * min(max(shownPlace, 0), 1)
        let trackFrame = CGRect(x: bounds.minX, y: bounds.midY - 2, width: bounds.width, height: 4)
        withoutLayerActions {
            track.resize(to: trackFrame)
            fill.resize(to: CGRect(x: trackFrame.minX, y: trackFrame.minY, width: center - trackFrame.minX, height: 4))
            thumb.resize(to: CGRect(x: center - Self.thumbWidth / 2, y: bounds.midY - Self.thumbWidth / 2,
                                    width: Self.thumbWidth, height: Self.thumbWidth))
        }
        thumbFace.frame = thumb.frame
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isDragging = true
        isEngaged = true
        window?.makeFirstResponder(self)
        followPointer(event, glides: true)
    }

    override func mouseDragged(with event: NSEvent) {
        if isEnabled && isDragging { followPointer(event, glides: false) }
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        isDragging = false
        move(to: fraction(of: value))
        isEngaged = isUnderPointer
    }

    override func mouseEntered(with event: NSEvent) { if isEnabled { isEngaged = true } }
    override func mouseExited(with event: NSEvent) { if !isDragging { isEngaged = false } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        endInput()
        trackPointer()
    }

    override func viewDidHide() {
        super.viewDidHide()
        endInput()
    }

    private func endInput() {
        isDragging = false
        isEngaged = false
        rest(at: fraction(of: value))
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return }
        switch event.specialKey {
        case .leftArrow, .downArrow: moveToStop(before: true)
        case .rightArrow, .upArrow: moveToStop(before: false)
        default: super.keyDown(with: event)
        }
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isEnabled)
        case .minValue: return accessibilityMinValue()
        case .maxValue: return accessibilityMaxValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { NSNumber(value: value) }
    override func accessibilityMinValue() -> Any? { NSNumber(value: range.lowerBound) }
    override func accessibilityMaxValue() -> Any? { NSNumber(value: range.upperBound) }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityPerformIncrement() -> Bool {
        guard isEnabled else { return false }
        moveToStop(before: false)
        return true
    }
    override func accessibilityPerformDecrement() -> Bool {
        guard isEnabled else { return false }
        moveToStop(before: true)
        return true
    }

    private var span: TimeInterval { range.upperBound - range.lowerBound }
    private var travel: CGFloat { max(0, bounds.width - Self.thumbWidth) }
    func center(of value: TimeInterval) -> CGFloat {
        bounds.minX + Self.thumbWidth / 2 + travel * fraction(of: value)
    }

    private func fraction(of value: TimeInterval) -> CGFloat {
        span > 0 ? (value - range.lowerBound) / span : 0
    }

    var shownPlace: CGFloat { place + glide.value }
    var isGliding: Bool { frames != nil }

    private func rest(at place: CGFloat) {
        self.place = place
        glide.reset(to: 0)
        frames = nil
        needsLayout = true
    }

    private func move(to place: CGFloat) {
        guard window != nil else { return rest(at: place) }
        glide.shift(by: self.place - place)
        self.place = place
        guard !glide.isSettled, frames == nil else { return }
        lastFrame = ProcessInfo.processInfo.systemUptime
        frames = DisplayFrames(of: self) { [weak self] in self?.stepGlide() }
    }

    private func stepGlide() {
        let now = ProcessInfo.processInfo.systemUptime
        glide.step(min(now - lastFrame, 0.05))
        lastFrame = now
        placeParts()
        if glide.isSettled { frames = nil }
    }

    private static func stops(in range: ClosedRange<TimeInterval>, step: TimeInterval) -> [TimeInterval] {
        guard step.isFinite, step > 0, range.upperBound > range.lowerBound else { return [] }
        // Counting multiples and rounding keeps 3 × 0.1 at 0.3.
        let multiples = (Int((range.lowerBound / step).rounded(.up))...Int((range.upperBound / step).rounded(.up)))
            .map { (Double($0) * step * 1_000_000).rounded() / 1_000_000 }
            .filter { $0 > range.lowerBound && $0 < range.upperBound }
        return [range.lowerBound] + multiples + [range.upperBound]
    }

    private func followPointer(_ event: NSEvent, glides: Bool) {
        let point = convert(event.locationInWindow, from: nil)
        let fraction = min(max((point.x - bounds.minX - Self.thumbWidth / 2) / max(travel, 1), 0), 1)
        if glides { move(to: fraction) } else {
            place = fraction
            placeParts()
        }
        let raw = range.lowerBound + fraction * span
        changeFromInput(to: stops.min { abs($0 - raw) < abs($1 - raw) } ?? raw)
    }

    private func moveToStop(before: Bool) {
        guard let stop = before ? stops.last(where: { $0 < value }) : stops.first(where: { $0 > value }) else { return }
        changeFromInput(to: stop)
        move(to: fraction(of: value))
    }

    private func changeFromInput(to requested: TimeInterval) {
        let previous = value
        store(requested)
        if previous != value { onChange(value) }
    }

    private func setValue(_ requested: TimeInterval) {
        let previous = value
        store(requested)
        if previous != value { rest(at: fraction(of: value)) }
    }

    private func store(_ requested: TimeInterval) {
        let clamped = requested.isNaN ? range.lowerBound : min(max(requested, range.lowerBound), range.upperBound)
        guard clamped != currentValue else { return }
        currentValue = clamped
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    private func refreshColors() {
        let opacity = isEnabled ? 1.0 : 0.45
        let faded = { HostStyle.faded($0, opacity) }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                track.setFill(faded(HostStyle.Settings.fill))
                fill.setFill(faded(HostStyle.accent))
                thumb.setFill(faded(.white))
                thumb.setBorder(faded(NSColor(white: 0, alpha: 0.06)), width: 0.5)
                thumb.setShadow(faded(.black), radius: 2, down: 1, opacity: 0.25)
            }
        }
    }
}

private final class HostCapsuleSliderThumbFace: HostView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
