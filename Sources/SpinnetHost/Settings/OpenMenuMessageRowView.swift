import AppKit

/// An inset icon next to a wrapping keyboard hint or conflict warning.
final class OpenMenuMessageRowView: OpenMenuRowContent {
    let icon: HostIconView
    let note: HostLabel
    private let spacing: CGFloat
    private let padding: CGFloat

    init(_ text: String, icon: PhosphorIcon, size: CGFloat, color: NSColor, spacing: CGFloat,
         padding: CGFloat = 0, textColor: NSColor = HostStyle.Chrome.secondary) {
        note = Self.note(text, color: textColor)
        self.icon = HostIconView(icon, size: size, color: color)
        self.spacing = spacing
        self.padding = padding
        super.init()
        addSubview(self.icon)
        addSubview(note)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func noteSize(at width: CGFloat) -> NSSize { note.size(forWidth: width - icon.size - spacing) }

    override func height(at width: CGFloat) -> CGFloat { padding + max(icon.size + 1, noteSize(at: width).height) }

    override func layout() {
        super.layout()
        place(icon, x: 0, y: padding + 1, size: icon.intrinsicContentSize)
        place(note, x: icon.size + spacing, y: padding, size: noteSize(at: bounds.width))
    }
}
