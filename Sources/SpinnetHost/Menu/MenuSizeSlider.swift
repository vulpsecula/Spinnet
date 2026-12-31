import AppKit

final class MenuSizeSliderView: NSView {
    enum Dimension {
        case menu, hub

        var title: String { self == .hub ? localized("Hub Size") : localized("Menu Size") }
        var fieldLabel: String { self == .hub ? localized("Hub Size Percentage") : localized("Menu Size Percentage") }
        var range: ClosedRange<Double> {
            if self == .hub { return MenuAppearanceConfiguration.hubSizeRange }
            return MenuAppearanceConfiguration.menuSizeMinimumPercentage...MenuAppearanceConfiguration.menuSizeMaximumPercentage
        }

        func percentage(in model: MenuAppearanceModel) -> Double {
            if self == .hub { return model.draggedHubSize ?? model.hubSize }
            return MenuAppearanceConfiguration.menuSizePercentage(from: model.draggedMenuSize ?? model.menuSize)
        }
    }

    private final class TrackingSlider: NSSlider {
        var onEditingChanged: ((Bool) -> Void)?

        private var isEditing = false

        private func beginEditing() {
            guard !isEditing else { return }
            isEditing = true
            onEditingChanged?(true)
        }

        func endEditing() {
            guard isEditing else { return }
            isEditing = false
            onEditingChanged?(false)
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                doubleValue = 100
                sendAction(action, to: target)
                return
            }
            beginEditing()
            // NSSlider tracks through the release inside mouseDown.
            defer { endEditing() }
            super.mouseDown(with: event)
        }

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .leftArrow, .downArrow: step(by: -5)
            case .rightArrow, .upArrow: step(by: 5)
            default: super.keyDown(with: event)
            }
        }

        private func step(by delta: Double) {
            doubleValue = min(maxValue, max(minValue, doubleValue + delta))
            sendAction(action, to: target)
        }

        override func accessibilityPerformIncrement() -> Bool {
            step(by: 5)
            return true
        }

        override func accessibilityPerformDecrement() -> Bool {
            step(by: -5)
            return true
        }
    }

    private final class MenuSizeSliderCell: NSSliderCell {
        override func drawBar(inside rect: NSRect, flipped: Bool) {
            let track = NSRect(x: rect.minX, y: rect.midY - 2, width: rect.width, height: 4)
            let path = NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2)
            HostStyle.Settings.fill.setFill()
            path.fill()

            // Draw the selected portion in the accent even in an inactive
            // Settings window. The native cell still positions the knob.
            let knob = knobRect(flipped: flipped)
            let width = min(max(0, knob.midX - track.minX), track.width)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            ((controlView as? NSSlider)?.trackFillColor ?? NSColor.controlAccentColor).setFill()
            NSRect(x: track.minX, y: track.minY, width: width, height: track.height).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    static let labelHeight: CGFloat = 16
    static let sliderHeight: CGFloat = 26
    private static let horizontalInset: CGFloat = 0

    private let slider: TrackingSlider
    private let dimension: Dimension
    private let sizes = MenuAppearanceConfiguration.Size.allCases
    private let range: ClosedRange<Double>
    private var cachedNativeThumbTravel: ClosedRange<CGFloat>?
    private var lastLaidOutBounds: NSRect?

    var accentColor: NSColor {
        didSet { slider.trackFillColor = accentColor; needsDisplay = true }
    }
    var textScale: CGFloat = 1 {
        didSet { needsDisplay = true }
    }

    var onValueChanged: ((Double) -> Void)?
    var onEditingChanged: ((Bool) -> Void)? {
        didSet {
            slider.onEditingChanged = onEditingChanged
        }
    }

    init(
        value: Double,
        range: ClosedRange<Double>,
        dimension: Dimension = .menu,
        accentColor: NSColor = .controlAccentColor
    ) {
        self.range = range
        self.dimension = dimension
        self.accentColor = accentColor
        self.slider = TrackingSlider(frame: .zero)
        super.init(frame: .zero)

        slider.cell = MenuSizeSliderCell()
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.doubleValue = value
        slider.isContinuous = true
        slider.trackFillColor = accentColor
        slider.numberOfTickMarks = MenuAppearanceConfiguration.Size.allCases.count
        slider.tickMarkPosition = .below
        slider.allowsTickMarkValuesOnly = false
        slider.target = self
        slider.action = #selector(sliderValueChanged(_:))
        slider.setAccessibilityLabel(dimension.title)
        slider.cell?.setAccessibilityLabel(dimension.title)
        slider.setAccessibilityValue(
            localized("\(MenuAppearanceConfiguration.menuSizePercentageText(forPercentage: value)) percent")
        )
        addSubview(slider)
    }

    required init?(coder: NSCoder) {
        fatalError("MenuSizeSliderView is not decoded from a nib")
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.labelHeight + Self.sliderHeight)
    }

    override func layout() {
        super.layout()
        if lastLaidOutBounds != bounds {
            cachedNativeThumbTravel = nil
            lastLaidOutBounds = bounds
        }
        slider.frame = NSRect(
            x: Self.horizontalInset,
            y: 0,
            width: max(0, bounds.width - 2 * Self.horizontalInset),
            height: Self.sliderHeight
        )
        cacheNativeThumbTravel()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let thumbTravel = nativeThumbTravel
        guard thumbTravel.upperBound > thumbTravel.lowerBound else { return }

        let activeSize = activeSnapPoint
        let approachingSize = snapPoint(near: slider.doubleValue)
        for (index, size) in sizes.enumerated() {
            let isActive = activeSize == size
            let isApproaching = approachingSize == size && !isActive
            let x = thumbTravel.lowerBound
                + (thumbTravel.upperBound - thumbTravel.lowerBound) * normalizedValue(for: percentage(at: size))
            let title = dimension == .hub && size == .medium ? localized("Default") : localized(key: size.rawValue)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11 * textScale, weight: isActive ? .semibold : .regular),
                .foregroundColor: isActive ? accentColor
                    : isApproaching ? accentColor.withAlphaComponent(0.82) : NSColor.secondaryLabelColor
            ]
            let titleSize = (title as NSString).size(withAttributes: attributes)
            let left: CGFloat
            switch index {
            case 0: left = slider.frame.minX
            case sizes.count - 1: left = slider.frame.maxX - titleSize.width
            default: left = x - titleSize.width / 2
            }
            // At a point, not in a rect: a rect a hair too narrow wraps the
            // name out of sight.
            (title as NSString).draw(at: NSPoint(x: left, y: Self.sliderHeight), withAttributes: attributes)
        }
    }

    /// The thumb-center travel range of the same NSSlider used for
    /// interaction. Labels and ticks must follow the thumb centers, not the
    /// visual track's outer edges.
    var nativeThumbTravel: ClosedRange<CGFloat> {
        if let cachedNativeThumbTravel {
            return cachedNativeThumbTravel
        }
        return slider.frame.minX...slider.frame.maxX
    }

    /// The knob's centre runs from half a knob in from the slider's left
    /// edge to half a knob in from its right. Worked out from the knob's
    /// width: `knobRect` follows the value only while AppKit lays the
    /// slider out, so setting values to measure its ends can report one
    /// point for both.
    private func cacheNativeThumbTravel() {
        guard let cell = slider.cell as? NSSliderCell, slider.bounds.width > 0 else {
            cachedNativeThumbTravel = nil
            return
        }
        let knobWidth = cell.knobRect(flipped: slider.isFlipped).width
        guard knobWidth > 0, slider.frame.width > knobWidth else {
            cachedNativeThumbTravel = nil
            return
        }
        cachedNativeThumbTravel = (slider.frame.minX + knobWidth / 2)...(slider.frame.maxX - knobWidth / 2)
    }

    var snapPointXPositions: [CGFloat] {
        let travel = nativeThumbTravel
        return sizes.map { size in
            travel.lowerBound
                + (travel.upperBound - travel.lowerBound)
                    * normalizedValue(for: percentage(at: size))
        }
    }

    var nativeSlider: NSSlider { slider }

    func endTracking() { slider.endEditing() }

    var activeSnapPoint: MenuAppearanceConfiguration.Size? {
        sizes.first {
            abs(percentage(at: $0) - slider.doubleValue) < 0.000001
        }
    }

    private func percentage(at size: MenuAppearanceConfiguration.Size) -> Double {
        switch size {
        case .small: return range.lowerBound
        case .medium: return 100
        case .large: return range.upperBound
        }
    }

    private func snapPoint(near value: Double) -> MenuAppearanceConfiguration.Size? {
        if dimension == .menu { return MenuAppearanceConfiguration.menuSizeSnapPoint(near: value) }
        return sizes.first { abs(percentage(at: $0) - value) <= MenuAppearanceConfiguration.hubSizeSnapDistance }
    }

    func snappedValue(_ value: Double) -> Double {
        snapPoint(near: value).map(percentage(at:)) ?? value
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), point.y >= Self.sliderHeight else { return }
        for (size, x) in zip(sizes, snapPointXPositions) where abs(point.x - x) <= 32 * textScale {
            onValueChanged?(percentage(at: size))
            return
        }
    }

    func setValue(_ value: Double) {
        let clampedValue = min(max(value, range.lowerBound), range.upperBound)
        guard abs(slider.doubleValue - clampedValue) > 0.000001 else {
            needsDisplay = true
            return
        }
        slider.doubleValue = clampedValue
        slider.setAccessibilityValue(
            localized("\(MenuAppearanceConfiguration.menuSizePercentageText(forPercentage: clampedValue)) percent")
        )
        needsDisplay = true
    }

    @objc private func sliderValueChanged(_ sender: NSSlider) {
        sender.setAccessibilityValue(
            localized("\(MenuAppearanceConfiguration.menuSizePercentageText(forPercentage: sender.doubleValue)) percent")
        )
        onValueChanged?(sender.doubleValue)
        needsDisplay = true
    }

    private func normalizedValue(for percentage: Double) -> CGFloat {
        guard range.upperBound > range.lowerBound else { return 0 }
        return CGFloat(
            min(
                max(
                    (percentage - range.lowerBound) / (range.upperBound - range.lowerBound),
                    0
                ),
                1
            )
        )
    }
}
