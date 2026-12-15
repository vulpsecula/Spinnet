import AppKit

/// A section of the Configuration Sheet with measured rows in a Settings card.
final class SlotConfigurationSectionView: PluginLibraryLayout, PluginSheetMeasuring {
    private let card = SettingsGroupedRowsView([])
    private let section: PluginLibrarySectionView
    private var rows: [SlotConfigurationCardRow] = []

    init(title: String) {
        section = PluginLibrarySectionView(title: title, count: nil, content: card)
        super.init()
        addSubview(section)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setRows(_ contents: [NSView]) {
        rows = contents.map { content in
            rows.first { $0.content === content } ?? SlotConfigurationCardRow(content)
        }
        card.setRows(rows)
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    func size(forWidth width: CGFloat) -> NSSize { measure(width: width) }
    override func measure(width: CGFloat) -> NSSize { section.measure(width: width) }
    override func placeContent() { section.frame = bounds }
}

/// Gives a Configuration Sheet row the Settings card's padding.
final class SlotConfigurationCardRow: PluginLibraryLayout {
    let content: NSView

    init(_ content: NSView) {
        self.content = content
        super.init()
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func contentSize(width: CGFloat) -> NSSize {
        let available = max(0, width - 2 * HostStyle.Settings.Space.s4)
        return (content as? PluginSheetMeasuring)?.size(forWidth: available) ?? content.librarySize(width: available)
    }

    override func measure(width: CGFloat) -> NSSize {
        let size = contentSize(width: width)
        return NSSize(width: width.isFinite ? width : size.width + 2 * HostStyle.Settings.Space.s4,
                      height: max(HostStyle.Settings.Control.lg, size.height + 2 * HostStyle.Settings.Space.s2))
    }

    override func placeContent() {
        let inset = HostStyle.Settings.Space.s4
        let size = contentSize(width: bounds.width)
        place(content, x: inset, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }
}
