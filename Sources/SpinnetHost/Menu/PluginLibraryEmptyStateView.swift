import AppKit

final class PluginLibraryEmptyStateView: PluginLibraryLayout {
    private let card: SettingsGroupedRowsView

    init(title: String, detail: String, actions: [NSView] = []) {
        let stack = PluginLibraryStack()
        stack.alignment = .center
        let inset = HostStyle.Settings.badgeSize
        stack.insets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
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
