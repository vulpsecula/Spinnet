import AppKit

final class PluginLibraryEmptyStateView: PluginLibraryLayout {
    private let card: PluginLibraryLayout

    /// A search or a filter that shows nothing: one line, and the way to
    /// what was looked for, without a card.
    init(line: String, action: NSView? = nil) {
        let stack = PluginLibraryStack()
        stack.alignment = .center
        stack.insets = NSEdgeInsets(top: HostStyle.Settings.emptySearchTop, left: HostStyle.Settings.Space.s5,
                                    bottom: HostStyle.Settings.Space.s6, right: HostStyle.Settings.Space.s5)
        let label = HostLabel(line, style: HostStyle.Settings.Font.bodyRegular)
        label.alignment = .center
        stack.setViews([label, action].compactMap { $0 }, spacing: HostStyle.Settings.Space.s3)
        card = stack
        super.init()
        addSubview(card)
    }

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
