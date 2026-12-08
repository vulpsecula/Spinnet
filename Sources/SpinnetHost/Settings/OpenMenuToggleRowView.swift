import AppKit

final class OpenMenuToggleRowView: OpenMenuRowContent {
    private let title: HostLabel
    private let note: HostLabel
    let toggle = NSSwitch()
    private let onChange: (Bool) -> Void

    // The small SwiftUI switch uses a 46 × 22 native hosting frame.
    private static let switchSize = NSSize(width: 46, height: 22)

    init(title: String, note: String, keepLastWordsTogether: Bool = false, onChange: @escaping (Bool) -> Void) {
        self.title = Self.title(title)
        self.note = Self.note(note, keepLastWordsTogether: keepLastWordsTogether)
        self.onChange = onChange
        super.init()
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(change)
        toggle.setAccessibilityLabel(title)
        // The note is also the switch's hint when it's focused.
        toggle.setAccessibilityHelp(note)
        for view in [self.title, self.note, toggle] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func textWidth(_ width: CGFloat) -> CGFloat { width - 20 - Self.switchSize.width }

    override func height(at width: CGFloat) -> CGFloat {
        let width = textWidth(width)
        return max(Self.switchSize.height, title.size(forWidth: width).height + 2 + note.size(forWidth: width).height)
    }

    override func layout() {
        super.layout()
        let width = textWidth(bounds.width)
        let titleSize = title.size(forWidth: width)
        let noteSize = note.size(forWidth: width)
        let top = (bounds.height - titleSize.height - 2 - noteSize.height) / 2
        place(title, x: 0, y: top, size: titleSize)
        place(note, x: 0, y: top + titleSize.height + 2, size: noteSize)
        let size = Self.switchSize
        place(toggle, x: bounds.width - size.width + 1, y: (bounds.height - size.height) / 2, size: size)
    }

    @objc private func change() { onChange(toggle.state == .on) }
}
