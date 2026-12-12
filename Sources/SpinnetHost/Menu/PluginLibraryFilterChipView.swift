import AppKit

final class PluginLibraryFilterChipView: PluginLibraryButton {
    init(title: String, count: Int? = nil, isSelected: Bool, action: @escaping () -> Void) {
        let color: NSColor = isSelected ? .controlAccentColor : HostStyle.Chrome.label
        let style = isSelected ? HostStyle.Settings.Font.bodySmStrong : HostStyle.Settings.Font.bodySmMedium
        let label = HostLabel(title, style: style, color: color)
        label.lineLimit = 1
        var parts: [NSView] = [label]
        if let count {
            parts.append(HostLabel(String(count), style: HostStyle.Settings.Font.caption, color: HostStyle.Chrome.secondary))
        }
        let capsule = PluginLibraryCapsule(parts, spacing: 6, padding: HostStyle.Settings.Space.s3,
                                           height: HostStyle.Settings.Control.sm)
        capsule.fill = { (isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.12) : HostStyle.Settings.fill, nil) }
        capsule.border = { .clear }
        super.init(title: title, content: capsule, action: action)
        if let count { setAccessibilityHelp(String(count)) }
        selected = isSelected
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}

final class PluginLibraryFiltersView: PluginLibraryLayout {
    private let buttons: [PluginLibraryButton]
    private let gap: CGFloat = 6

    init(label: String, chips: [PluginLibraryFilterChipView], more: PluginLibraryButton? = nil) {
        buttons = chips + (more.map { [$0] } ?? [])
        super.init()
        group(label)
        buttons.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func frames(width: CGFloat) -> [NSRect] {
        var x: CGFloat = 0
        var y: CGFloat = 0
        let height = HostStyle.Settings.Control.sm
        return buttons.map { button in
            let size = min(width, button.intrinsicContentSize.width)
            if x > 0, x + size > width {
                x = 0
                y += height + gap
            }
            let frame = NSRect(x: x, y: y, width: size, height: height)
            x += size + gap
            return frame
        }
    }

    override func measure(width: CGFloat) -> NSSize {
        let frames = frames(width: width)
        return NSSize(width: frames.map(\.maxX).max() ?? 0, height: frames.last?.maxY ?? 0)
    }

    override func placeContent() {
        for (button, frame) in zip(buttons, frames(width: bounds.width)) { button.frame = frame }
    }
}
