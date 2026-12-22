import AppKit

final class PluginLibraryEmptyStateView: PluginLibraryLayout {
    private let card: SettingsGroupedRowsView

    init(title: String, detail: String, actions: [NSView] = []) {
        let stack = PluginLibraryStack()
        stack.alignment = .center
        // Library empty states: padding 24 20.
        let vertical = HostStyle.Settings.Space.s6, side = HostStyle.Settings.Space.s5
        stack.insets = NSEdgeInsets(top: vertical, left: side, bottom: vertical, right: side)
        let description = HostLabel(detail, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        description.alignment = .center
        var items: [PluginLibraryStack.Item] = [
            .init(HostLabel(title, style: HostStyle.Settings.Font.bodyStrong), after: detail.isEmpty ? 0 : HostStyle.Settings.Space.s1)
        ]
        if !detail.isEmpty { items.append(.init(description, after: actions.isEmpty ? 0 : HostStyle.Settings.columnSectionGap)) }
        if !actions.isEmpty { items.append(.init(PluginLibraryLine(actions, spacing: HostStyle.Settings.Space.s2))) }
        stack.items = items
        card = SettingsGroupedRowsView([stack])
        super.init()
        addSubview(card)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { card.measure(width: width) }
    override func placeContent() { card.frame = bounds }
}
