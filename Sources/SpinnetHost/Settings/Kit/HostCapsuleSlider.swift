import AppKit

/// SwiftUI's HostCapsuleSlider: a 4-point track of Chrome.well(0.14),
/// filled with the accent up to the middle of a 26 × 18 white capsule
/// thumb (shadow black at 0.25, radius 2, 1 down; a 0.5-point black
/// hairline at 0.06), 24 points high, as wide as it is given. Pressing or
/// dragging anywhere sets the value under the pointer, rounded to `step`.
/// Disabled: 0.45 opacity.
final class HostCapsuleSlider: NSControl {
    /// Setting it from code moves the thumb without calling onChange.
    var value: TimeInterval {
        get { currentValue }
        set { setValue(newValue) }
    }
    var range: ClosedRange<TimeInterval> {
        didSet {
            setValue(value)
            needsLayout = true
        }
    }
    var step: TimeInterval
    var onChange: (TimeInterval) -> Void

    private static let thumbWidth: CGFloat = 26
    private let track = SettingsCapsuleLayer()
    private let fill = SettingsCapsuleLayer()
    private let thumb = SettingsCapsuleLayer()
    private var currentValue: TimeInterval
    private var isDragging = false

    init(value: TimeInterval, range: ClosedRange<TimeInterval>, step: TimeInterval, onChange: @escaping (TimeInterval) -> Void) {
        currentValue = value.isNaN ? range.lowerBound : min(max(value, range.lowerBound), range.upperBound)
        self.range = range
        self.step = step
        self.onChange = onChange
        super.init(frame: .zero)
        wantsLayer = true
        focusRingType = .exterior
        for part in [track, fill, thumb] { layer?.addSublayer(part) }
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityChildren([])
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 24) }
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
        let center = bounds.minX + thumbOffset + Self.thumbWidth / 2
        let trackFrame = CGRect(x: bounds.minX, y: bounds.midY - 2, width: bounds.width, height: 4)
        withoutLayerActions {
            track.resize(to: trackFrame)
            fill.resize(to: CGRect(x: trackFrame.minX, y: trackFrame.minY, width: center - trackFrame.minX, height: 4))
            thumb.resize(to: CGRect(x: center - Self.thumbWidth / 2, y: bounds.midY - 9,
                                    width: Self.thumbWidth, height: 18))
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
        case .leftArrow, .downArrow: adjust(by: -step)
        case .rightArrow, .upArrow: adjust(by: step)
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
        adjust(by: step)
        return true
    }
    override func accessibilityPerformDecrement() -> Bool {
        guard isEnabled else { return false }
        adjust(by: -step)
        return true
    }

    private var span: TimeInterval { range.upperBound - range.lowerBound }
    private var travel: CGFloat { max(0, bounds.width - Self.thumbWidth) }
    private var thumbOffset: CGFloat {
        guard span > 0 else { return 0 }
        return travel * (value - range.lowerBound) / span
    }

    private func followPointer(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let fraction = min(max((point.x - bounds.minX - Self.thumbWidth / 2) / max(travel, 1), 0), 1)
        let raw = range.lowerBound + fraction * span
        let rounded = step.isFinite && step > 0 ? (raw / step).rounded() * step : raw
        changeFromInput(to: rounded)
    }

    private func adjust(by delta: TimeInterval) {
        guard step.isFinite, step > 0 else { return }
        changeFromInput(to: value + delta)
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
                track.setFill(faded(HostStyle.Chrome.well(0.14)))
                fill.setFill(faded(HostStyle.accent))
                thumb.setFill(faded(.white))
                thumb.setBorder(faded(NSColor(white: 0, alpha: 0.06)), width: 0.5)
                thumb.setShadow(faded(.black), radius: 2, down: 1, opacity: 0.25)
            }
        }
    }
}
