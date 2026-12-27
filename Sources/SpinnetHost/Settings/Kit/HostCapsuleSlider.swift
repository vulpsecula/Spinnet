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
            needsLayout = true
        }
    }
    /// The multiples of `step` in the range, and both its ends.
    private(set) var stops: [TimeInterval]
    private let step: TimeInterval
    var onChange: (TimeInterval) -> Void

    private static let thumbWidth = HostStyle.Settings.Control.xs
    private let track = SettingsCapsuleLayer()
    private let fill = SettingsCapsuleLayer()
    private let thumb = SettingsCapsuleLayer()
    private let ticks = CAShapeLayer()
    private var currentValue: TimeInterval
    private var isDragging = false

    init(value: TimeInterval, range: ClosedRange<TimeInterval>, step: TimeInterval, onChange: @escaping (TimeInterval) -> Void) {
        currentValue = value.isNaN ? range.lowerBound : min(max(value, range.lowerBound), range.upperBound)
        self.range = range
        self.step = step
        stops = Self.stops(in: range, step: step)
        self.onChange = onChange
        super.init(frame: .zero)
        wantsLayer = true
        focusRingType = .none
        for part in [track, fill, ticks, thumb] { layer?.addSublayer(part) }
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityChildren([])
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: HostStyle.Settings.Control.xs) }
    override var isEnabled: Bool {
        didSet {
            if !isEnabled { isDragging = false }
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
        let center = center(of: value)
        let trackFrame = CGRect(x: bounds.minX, y: bounds.midY - 2, width: bounds.width, height: 4)
        withoutLayerActions {
            track.resize(to: trackFrame)
            fill.resize(to: CGRect(x: trackFrame.minX, y: trackFrame.minY, width: center - trackFrame.minX, height: 4))
            thumb.resize(to: CGRect(x: center - Self.thumbWidth / 2, y: bounds.midY - Self.thumbWidth / 2,
                                    width: Self.thumbWidth, height: Self.thumbWidth))
            ticks.frame = bounds
            let marks = CGMutablePath()
            for stop in stops.dropFirst().dropLast() {
                marks.addRect(CGRect(x: pixelRounded(self.center(of: stop) - 0.5), y: bounds.midY - 4, width: 1, height: 8))
            }
            ticks.path = marks
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isDragging = true
        window?.makeFirstResponder(self)
        followPointer(event)
    }

    override func mouseDragged(with event: NSEvent) {
        if isEnabled && isDragging { followPointer(event) }
    }

    override func mouseUp(with event: NSEvent) { isDragging = false }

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
    private func center(of value: TimeInterval) -> CGFloat {
        bounds.minX + Self.thumbWidth / 2 + (span > 0 ? travel * (value - range.lowerBound) / span : 0)
    }

    private static func stops(in range: ClosedRange<TimeInterval>, step: TimeInterval) -> [TimeInterval] {
        guard step.isFinite, step > 0, range.upperBound > range.lowerBound else { return [] }
        // Counting multiples and rounding keeps 3 × 0.1 at 0.3.
        let multiples = (Int((range.lowerBound / step).rounded(.up))...Int((range.upperBound / step).rounded(.up)))
            .map { (Double($0) * step * 1_000_000).rounded() / 1_000_000 }
            .filter { $0 > range.lowerBound && $0 < range.upperBound }
        return [range.lowerBound] + multiples + [range.upperBound]
    }

    private func followPointer(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let fraction = min(max((point.x - bounds.minX - Self.thumbWidth / 2) / max(travel, 1), 0), 1)
        let raw = range.lowerBound + fraction * span
        changeFromInput(to: stops.min { abs($0 - raw) < abs($1 - raw) } ?? raw)
    }

    private func moveToStop(before: Bool) {
        guard let stop = before ? stops.last(where: { $0 < value }) : stops.first(where: { $0 > value }) else { return }
        changeFromInput(to: stop)
    }

    private func changeFromInput(to requested: TimeInterval) {
        let previous = value
        setValue(requested)
        if previous != value { onChange(value) }
    }

    private func setValue(_ requested: TimeInterval) {
        let clamped = requested.isNaN ? range.lowerBound : min(max(requested, range.lowerBound), range.upperBound)
        guard clamped != currentValue else { return }
        currentValue = clamped
        needsLayout = true
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    private func refreshColors() {
        let opacity = isEnabled ? 1.0 : 0.45
        let faded = { HostStyle.faded($0, opacity) }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                track.setFill(faded(HostStyle.Settings.fill))
                fill.setFill(faded(HostStyle.accent))
                ticks.fillColor = faded(HostStyle.Chrome.tertiary).cgColor
                thumb.setFill(faded(.white))
                thumb.setBorder(faded(NSColor(white: 0, alpha: 0.06)), width: 0.5)
                thumb.setShadow(faded(.black), radius: 2, down: 1, opacity: 0.25)
            }
        }
    }
}
