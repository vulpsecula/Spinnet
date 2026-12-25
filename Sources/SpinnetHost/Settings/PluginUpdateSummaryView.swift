import AppKit

/// What was updated, at the top of the Library until the user reads it or
/// dismisses it.
final class PluginUpdateSummaryView: PluginLibraryLayout {
    let show: PluginLibraryButton
    let dismiss: PluginLibraryToolButton
    private let card: SettingsGroupedRowsView

    /// `show` gets the button a menu opens from.
    init(_ summary: PluginUpdatesModel.Summary, show: @escaping (NSView) -> Void, dismiss: @escaping () -> Void) {
        let labels = PluginLibraryStack()
        let detail = HostLabel(summary.detail, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        detail.lineLimit = 2
        detail.toolTip = summary.detail
        let title = HostLabel(summary.title, style: HostStyle.Settings.Font.body)
        title.lineLimit = 1
        labels.setViews([title, detail], spacing: HostStyle.Settings.subtitleGap)
        let glyph = summary.hasFailure
            ? PluginLibraryGlyphView(.circleAlert.solid, size: 22, color: HostStyle.Status.needsAttention)
            : PluginLibraryGlyphView(.circleCheck.solid, size: 22, color: .controlAccentColor)
        let button = MarketplaceInstallControl.button(summary.hasFailure ? localized("Details") : localized("What’s New")) {}
        self.show = button
        button.actionHandler = { [weak button] in button.map { show($0) } }
        self.dismiss = PluginLibraryToolButton(icon: .x, label: localized("Dismiss"), size: HostStyle.Settings.Control.sm,
                                               quiet: true, action: dismiss)
        let row = PluginLibraryLine([glyph, labels, button, self.dismiss], spacing: HostStyle.Settings.Space.s3, flexible: 1)
        row.minimumHeight = HostStyle.Settings.libraryUpdateBlockHeight
        row.insets = NSEdgeInsets(top: HostStyle.Settings.Space.s2, left: HostStyle.Settings.Space.s4,
                                  bottom: HostStyle.Settings.Space.s2, right: HostStyle.Settings.Space.s2)
        card = SettingsGroupedRowsView([row])
        super.init()
        group(localized("Recent Updates"))
        addSubview(card)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { card.measure(width: width) }
    override func placeContent() { card.frame = bounds }
}
