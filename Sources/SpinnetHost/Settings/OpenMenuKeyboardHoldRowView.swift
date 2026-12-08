import AppKit

final class OpenMenuKeyboardHoldRowView: OpenMenuRowContent {
    let delay: OpenMenuDelayRowView
    let none: OpenMenuPlainButton
    private let noneLabel: HostLabel
    private let title = OpenMenuRowContent.title(localized("Hold for"))
    private let note = OpenMenuRowContent.note(localized("The shortcut opens the Menu at once."))

    init(onShowDelay: @escaping () -> Void, onChange: @escaping (TimeInterval) -> Void) {
        delay = OpenMenuDelayRowView(title: localized("Hold for"),
                                     note: localized("A shorter press stays with the App. Holding needs Accessibility."),
                                     range: MenuTriggerConfiguration.openingDelayRange, padding: 6, onChange: onChange)
        noneLabel = HostLabel(localized("None"), style: HostTextStyle(size: 12, weight: .semibold),
                              color: HostStyle.Chrome.secondary)
        noneLabel.accessibilityKind = .hidden
        none = OpenMenuPlainButton(title: localized("None"), artwork: noneLabel, onPress: onShowDelay)
        none.toolTip = localized("Hold the shortcut before the Menu opens")
        super.init()
        for view in [delay, none, title, note] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ value: TimeInterval, showsSlider: Bool) {
        delay.isHidden = !showsSlider
        for view in [title, none, note] { view.isHidden = showsSlider }
        delay.update(value: value)
    }

    override func height(at width: CGFloat) -> CGFloat {
        if !delay.isHidden { return delay.height(at: width) }
        return title.size(forWidth: width - 20 - none.intrinsicContentSize.width).height + 2
            + note.size(forWidth: width).height
    }

    override func layout() {
        super.layout()
        if !delay.isHidden {
            delay.frame = bounds
            delay.needsLayout = true
            return
        }
        let noneSize = none.intrinsicContentSize
        let size = title.size(forWidth: bounds.width - 20 - noneSize.width)
        place(title, x: 0, y: 0, size: size)
        place(none, x: bounds.width - noneSize.width, y: title.openMenuBaseline - noneLabel.openMenuBaseline, size: noneSize)
        place(note, x: 0, y: size.height + 2, size: note.size(forWidth: bounds.width))
    }
}
