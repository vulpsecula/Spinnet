import AppKit

final class MenuSizeSliderView: NSView {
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
            beginEditing()
            // NSSlider tracks through the release inside mouseDown.
            defer { endEditing() }
            super.mouseDown(with: event)
        }

        override func keyDown(with event: NSEvent) {
            beginEditing()
            super.keyDown(with: event)
        }

        override func keyUp(with event: NSEvent) {
            super.keyUp(with: event)
            endEditing()
        }

        override func accessibilityPerformIncrement() -> Bool {
            beginEditing()
            defer { endEditing() }
            return super.accessibilityPerformIncrement()
        }

        override func accessibilityPerformDecrement() -> Bool {
            beginEditing()
            defer { endEditing() }
            return super.accessibilityPerformDecrement()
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

    // The native slider with its ticks on top, the names under the ticks:
    // Small at the left end, Medium in the middle, Large at the right end.
    static let labelHeight: CGFloat = 16
    static let sliderHeight: CGFloat = 26
    private static let horizontalInset: CGFloat = 0

    private let slider: TrackingSlider
    private let sizes = MenuAppearanceConfiguration.Size.allCases
    private let range: ClosedRange<Double>
    private var cachedNativeThumbTravel: ClosedRange<CGFloat>?
    private var lastLaidOutBounds: NSRect?

    var accentColor: NSColor {
        didSet { slider.trackFillColor = accentColor; needsDisplay = true }
    }
    /// The Settings window's Text Size, for the names under the track.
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
        accentColor: NSColor = .controlAccentColor
    ) {
        self.range = range
        self.accentColor = accentColor
        self.slider = TrackingSlider(frame: .zero)
        super.init(frame: .zero)

        slider.cell = MenuSizeSliderCell()
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.doubleValue = value
        slider.isContinuous = true
        slider.trackFillColor = accentColor
        // The native ticks under the track, one per named size: the ends
        // and the middle.
        slider.numberOfTickMarks = MenuAppearanceConfiguration.Size.allCases.count
        slider.tickMarkPosition = .below
        slider.allowsTickMarkValuesOnly = false
        slider.target = self
        slider.action = #selector(sliderValueChanged(_:))
        slider.setAccessibilityLabel(localized("Menu Size"))
        slider.cell?.setAccessibilityLabel(localized("Menu Size"))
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
        let approachingSize = MenuAppearanceConfiguration.menuSizeSnapPoint(near: slider.doubleValue)
        for (index, size) in sizes.enumerated() {
            let isActive = activeSize == size
            let isApproaching = approachingSize == size && !isActive
            let x = thumbTravel.lowerBound
                + (thumbTravel.upperBound - thumbTravel.lowerBound) * normalizedValue(for: size.percentage)
            // Names only: the exact percentage is in the field beside it.
            let title = localized(key: size.rawValue)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11 * textScale, weight: isActive ? .semibold : .regular),
                .foregroundColor: isActive ? accentColor
                    : isApproaching ? accentColor.withAlphaComponent(0.82) : NSColor.secondaryLabelColor
            ]
            let titleSize = (title as NSString).size(withAttributes: attributes)
            // The end names line up with the track's ends; the middle one
            // centres on its tick.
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
                    * normalizedValue(for: size.percentage)
        }
    }

    var nativeSlider: NSSlider { slider }

    func endTracking() { slider.endEditing() }

    var activeSnapPoint: MenuAppearanceConfiguration.Size? {
        sizes.first {
            abs($0.percentage - slider.doubleValue) < 0.000001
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
