import AppKit

final class PluginLibraryEmptyStateView: PluginLibraryLayout {
    private let card: SettingsGroupedRowsView

    init(title: String, detail: String, actions: [NSView] = []) {
        let stack = PluginLibraryStack()
        stack.alignment = .center
        let inset = HostStyle.Settings.Space.s4
        stack.insets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        let description = HostLabel(detail, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        description.alignment = .center
        var copy: [NSView] = [HostLabel(title, style: HostStyle.Settings.Font.bodyStrong), description]
        if !actions.isEmpty { copy.append(PluginLibraryLine(actions, spacing: HostStyle.Settings.Space.s2)) }
        stack.setViews(copy, spacing: HostStyle.Settings.Space.s2)
        card = SettingsGroupedRowsView([stack])
        super.init()
        addSubview(card)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { card.measure(width: width) }
    override func placeContent() { card.frame = bounds }
}
