import AppKit

final class OpenMenuDelayRowView: OpenMenuRowContent {
    private let title: HostLabel
    private let valueLabel = HostLabel(style: HostTextStyle(size: 11.5, weight: .semibold, monospacedDigit: true),
                                       color: HostStyle.accent)
    private let note: HostLabel
    let slider: HostCapsuleSlider
    private let padding: CGFloat

    init(title: String, note: String, range: ClosedRange<TimeInterval>, padding: CGFloat = 0,
         keepLastWordsTogether: Bool = false, onChange: @escaping (TimeInterval) -> Void) {
        self.title = Self.title(title)
        self.note = Self.note(note, keepLastWordsTogether: keepLastWordsTogether)
        self.padding = padding
        slider = HostCapsuleSlider(value: range.lowerBound, range: range, step: MenuOpeningDelayRow.step, onChange: onChange)
        super.init()
        slider.setAccessibilityLabel(title)
        for view in [self.title, valueLabel, slider, self.note] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(value: TimeInterval, enabled: Bool = true) {
        slider.value = value
        slider.isEnabled = enabled
        slider.setAccessibilityValueDescription(MenuOpeningDelayRow.valueText(for: value))
        valueLabel.text = value <= 0 ? localized("None") : localized("\(Int((value * 1000).rounded())) ms")
    }

    private var sliderY: CGFloat { padding + title.size(forWidth: 0).height + 4 }
    private var noteY: CGFloat { sliderY + slider.intrinsicContentSize.height + 2 }

    override func height(at width: CGFloat) -> CGFloat {
        noteY + note.size(forWidth: width).height + padding
    }

    override func layout() {
        super.layout()
        let valueSize = valueLabel.size(forWidth: bounds.width)
        place(title, x: 0, y: padding, size: title.size(forWidth: bounds.width - valueSize.width - 8))
        place(valueLabel, x: bounds.width - valueSize.width, y: padding + title.openMenuBaseline - valueLabel.openMenuBaseline,
              size: valueSize)
        place(slider, x: 0, y: sliderY, size: NSSize(width: bounds.width, height: slider.intrinsicContentSize.height))
        place(note, x: 0, y: noteY, size: note.size(forWidth: bounds.width))
    }
}
