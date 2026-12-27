import AppKit

final class OpenMenuDelayRowView: OpenMenuRowContent {
    static let step: TimeInterval = 0.1

    private static let dotSize: CGFloat = 2
    private static let dotGap: CGFloat = 2
    private static let labelStyle = HostTextStyle(size: 11, monospacedDigit: true)
    private static let chosenLabelStyle = HostTextStyle(size: 11, weight: .semibold, monospacedDigit: true)

    private let title: HostLabel
    private let valueLabel = HostLabel(style: HostTextStyle(size: HostStyle.Settings.Font.bodyRegular.size, monospacedDigit: true),
                                       color: HostStyle.Chrome.secondary)
    let slider: HostCapsuleSlider
    /// Shown while the pointer is on the slider; its room is always kept, so
    /// the panel holds still.
    let scale = HostView()
    private let dots = CAShapeLayer()
    private let stopLabels: [(stop: TimeInterval, label: HostLabel)]
    private let padding: CGFloat

    init(title: String, note: String, range: ClosedRange<TimeInterval>, padding: CGFloat = 0,
         onChange: @escaping (TimeInterval) -> Void) {
        self.title = Self.title(title)
        self.padding = padding
        slider = HostCapsuleSlider(value: range.lowerBound, range: range, step: Self.step, onChange: onChange)
        stopLabels = [range.lowerBound, 0.5, range.upperBound].map {
            let label = HostLabel(Self.number($0, decimals: 0...2), style: Self.labelStyle, color: HostStyle.Chrome.secondary)
            label.accessibilityKind = .hidden
            return ($0, label)
        }
        super.init()
        slider.setAccessibilityLabel(title)
        slider.setAccessibilityHelp(note)
        scale.layer?.addSublayer(dots)
        for (_, label) in stopLabels { scale.addSubview(label) }
        scale.alphaValue = 0
        for view in [self.title, valueLabel, scale, slider] { addSubview(view) }
        slider.onEngagedChange = { [weak self] isEngaged in
            HostMotion.settle.animate { self?.scale.animator().alphaValue = isEngaged ? 1 : 0 }
        }
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(value: TimeInterval) {
        slider.value = value
        let seconds = localized("\(Self.number(value, decimals: 1...2)) s")
        slider.setAccessibilityValueDescription(value <= 0 ? localized("Opens at once") : seconds)
        valueLabel.text = value <= 0 ? localized("None") : seconds
        for (stop, label) in stopLabels {
            let isChosen = stop == value
            label.style = isChosen ? Self.chosenLabelStyle : Self.labelStyle
            label.textColor = isChosen ? HostStyle.accent : HostStyle.Chrome.secondary
        }
        needsLayout = true
    }

    private static func number(_ value: TimeInterval, decimals: ClosedRange<Int>) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).locale(HostLocalization.locale))
    }

    private var sliderY: CGFloat { padding + max(18, title.size(forWidth: 0).height) + HostStyle.Settings.Space.s2 }
    private var dotsY: CGFloat { sliderY + HostStyle.Settings.Control.xs + Self.dotGap }
    private var labelsY: CGFloat { dotsY + Self.dotSize + Self.dotGap }

    override func height(at width: CGFloat) -> CGFloat {
        labelsY + (stopLabels.map { $0.label.size(forWidth: width).height }.max() ?? 0) + padding
    }

    override func layout() {
        super.layout()
        let valueSize = valueLabel.size(forWidth: bounds.width)
        place(title, x: 0, y: padding, size: title.size(forWidth: bounds.width - valueSize.width - 8))
        place(valueLabel, x: bounds.width - valueSize.width, y: padding + title.openMenuBaseline - valueLabel.openMenuBaseline,
              size: valueSize)
        place(slider, x: 0, y: sliderY, size: NSSize(width: bounds.width, height: HostStyle.Settings.Control.xs))
        scale.frame = bounds
        for (stop, label) in stopLabels {
            let size = label.size(forWidth: bounds.width)
            let x = min(max(slider.center(of: stop) - size.width / 2, 0), bounds.width - size.width)
            place(label, x: x, y: labelsY, size: size)
        }
        withoutLayerActions {
            dots.frame = bounds
            let path = CGMutablePath()
            for stop in slider.stops {
                path.addEllipse(in: CGRect(x: slider.center(of: stop) - Self.dotSize / 2, y: dotsY,
                                           width: Self.dotSize, height: Self.dotSize))
            }
            dots.path = path
        }
    }

    override func updateLayerColors() {
        withoutLayerActions { dots.fillColor = HostStyle.Chrome.tertiary.cgColor }
    }
}
