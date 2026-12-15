import AppKit

final class OpenMenuToggleRowView: OpenMenuRowContent {
    private let title: HostLabel
    let toggle = NSSwitch()
    private let onChange: (Bool) -> Void

    init(title: String, note: String, onChange: @escaping (Bool) -> Void) {
        self.title = Self.title(title)
        self.onChange = onChange
        super.init()
        toggle.focusRingType = .none
        toggle.target = self
        toggle.action = #selector(change)
        toggle.setAccessibilityLabel(title)
        // The note is also the switch's hint when it's focused.
        toggle.setAccessibilityHelp(note)
        for view in [self.title, toggle] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func textWidth(_ width: CGFloat) -> CGFloat { width - 20 - HostStyle.Settings.switchSize.width }

    override func height(at width: CGFloat) -> CGFloat {
        let width = textWidth(width)
        return max(HostStyle.Settings.switchSize.height, title.size(forWidth: width).height)
    }

    override func layout() {
        super.layout()
        let width = textWidth(bounds.width)
        let titleSize = title.size(forWidth: width)
        let top = (bounds.height - titleSize.height) / 2
        place(title, x: 0, y: top, size: titleSize)
        let size = HostStyle.Settings.switchSize
        place(toggle, x: bounds.width - size.width, y: (bounds.height - size.height) / 2, size: size)
    }

    @objc private func change() { onChange(toggle.state == .on) }
}
