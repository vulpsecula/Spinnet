import AppKit

/// How long the trigger is held before the Menu opens. At zero the Menu opens
/// on the press; above zero a shorter press goes to the Current App as if
/// Spinnet had not seen it.
final class OpenMenuDelayRowView: OpenMenuRowContent {
    static let step: TimeInterval = 0.05

    private let title: HostLabel
    private let valueLabel = HostLabel(style: HostTextStyle(size: HostStyle.Settings.Font.bodyRegular.size, monospacedDigit: true),
                                       color: HostStyle.Chrome.secondary)
    let slider: HostCapsuleSlider
    private let padding: CGFloat

    init(title: String, note: String, range: ClosedRange<TimeInterval>, padding: CGFloat = 0,
         onChange: @escaping (TimeInterval) -> Void) {
        self.title = Self.title(title)
        self.padding = padding
        slider = HostCapsuleSlider(value: range.lowerBound, range: range, step: Self.step, onChange: onChange)
        super.init()
        slider.setAccessibilityLabel(title)
        slider.setAccessibilityHelp(note)
        for view in [self.title, valueLabel, slider] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(value: TimeInterval) {
        slider.value = value
        let milliseconds = localized("\(Int((value * 1000).rounded())) ms")
        slider.setAccessibilityValueDescription(value <= 0 ? localized("Opens at once") : milliseconds)
        valueLabel.text = value <= 0 ? localized("None") : milliseconds
    }

    private var sliderY: CGFloat { padding + max(18, title.size(forWidth: 0).height) + HostStyle.Settings.Space.s2 }

    override func height(at width: CGFloat) -> CGFloat {
        sliderY + HostStyle.Settings.Control.xs + padding
    }

    override func layout() {
        super.layout()
        let valueSize = valueLabel.size(forWidth: bounds.width)
        place(title, x: 0, y: padding, size: title.size(forWidth: bounds.width - valueSize.width - 8))
        place(valueLabel, x: bounds.width - valueSize.width, y: padding + title.openMenuBaseline - valueLabel.openMenuBaseline,
              size: valueSize)
        place(slider, x: 0, y: sliderY, size: NSSize(width: bounds.width, height: HostStyle.Settings.Control.xs))
    }
}
