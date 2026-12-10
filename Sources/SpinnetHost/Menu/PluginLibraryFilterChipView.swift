import AppKit

final class PluginLibraryFilterChipView: PluginLibraryButton {
    init(title: String, icon: PhosphorIcon?, isSelected: Bool, action: @escaping () -> Void) {
        let color = isSelected ? NSColor.white : HostStyle.Chrome.body
        var parts: [NSView] = []
        if let icon { parts.append(PluginLibraryGlyphView(icon, size: 14, color: color)) }
        parts.append(HostLabel.library(title, size: 12.5, weight: .semibold, color: color, lines: 1))
        let capsule = PluginLibraryCapsule(parts, padding: 12, height: 28)
        if isSelected {
            capsule.fill = { let colors = HostStyle.accentGradient; return (colors.top, colors.bottom) }
            capsule.border = { .clear }
            capsule.shadowTint = { HostStyle.faded(HostStyle.accentShadow, 0.30) }
        }
        super.init(title: title, content: capsule, action: action)
        selected = isSelected
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}

final class PluginLibraryFiltersView: PluginLibraryLayout {
    private let line: PluginLibraryLine

    init(label: String, chips: [PluginLibraryFilterChipView], more: PluginLibraryButton? = nil) {
        line = PluginLibraryLine(chips.map { $0 as NSView } + (more.map { [$0] } ?? []), spacing: 6)
        super.init()
        group(label)
        addSubview(line)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: min(width, line.measure(width: width).width), height: 28)
    }

    override func placeContent() {
        line.frame = bounds
    }
}
