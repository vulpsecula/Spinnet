import AppKit

final class PluginUpdatesBlockView: PluginLibraryLayout {
    private let card: SettingsGroupedRowsView

    init(updates: PluginUpdatesModel, available: [PluginUpdatesModel.Confirmation.Item]) {
        let labels = PluginLibraryStack()
        let count = available.count
        let title = count == 1 ? localized("1 update") : localized("\(count) updates")
        let detail: String
        if available.count == 1, let single = available.first {
            detail = "\(single.installed.name) \(single.installedVersion) → \(single.offer.manifest.version)"
        } else {
            detail = available.map(\.installed.name)
                .formatted(.list(type: .and).locale(HostLocalization.locale))
        }
        let data = HostLabel(detail, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        data.lineLimit = 2
        data.toolTip = detail
        labels.setViews([HostLabel(title, style: HostStyle.Settings.Font.body), data], spacing: 1)

        let glyph = PluginLibraryGlyphView(.arrowCircleUp.weight(.regular), size: 12, color: .controlAccentColor)
        let badge = PluginLibraryCapsule([glyph], padding: 0, height: HostStyle.Settings.badgeSize,
                                         width: HostStyle.Settings.badgeSize)
        badge.fill = { (NSColor.controlAccentColor.withAlphaComponent(HostStyle.Settings.badgeTint), nil) }
        badge.border = { .clear }
        let actionTitle = count == 1 ? localized("Update") : localized("Update All")
        let action = HostLabel(actionTitle, style: HostStyle.Settings.Font.bodyStrong, color: .white)
        let capsule = PluginLibraryCapsule([action], padding: HostStyle.Settings.Space.s3, height: HostStyle.Settings.Control.sm,
                                           width: max(HostStyle.Settings.libraryUpdateButtonWidth, action.intrinsicContentSize.width + 2 * HostStyle.Settings.Space.s3),
                                           cornerRadius: HostStyle.Settings.Radius.sm)
        capsule.fill = { (HostStyle.accentGradient.top, HostStyle.accentGradient.bottom) }
        capsule.border = { .clear }
        let button = PluginLibraryButton(title: actionTitle, content: capsule, action: updates.updateAll)
        button.isEnabled = !updates.isCheckingAll
        let row = PluginLibraryLine([badge, labels, button], spacing: HostStyle.Settings.Space.s3, flexible: 1)
        let x = HostStyle.Settings.Space.s4
        let y = HostStyle.Settings.Space.s2
        row.minimumHeight = HostStyle.Settings.libraryUpdateBlockHeight
        row.insets = NSEdgeInsets(top: y, left: x, bottom: y, right: x)
        card = SettingsGroupedRowsView([row])
        super.init()
        group(localized("Plugin Updates"))
        addSubview(card)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { card.measure(width: width) }
    override func placeContent() { card.frame = bounds }

    static func availableTitle(_ count: Int) -> String {
        count == 1 ? localized("1 Plugin update available") : localized("\(count) Plugin updates available")
    }

    static func lastChecked(_ updates: PluginUpdatesModel) -> String? {
        guard let last = updates.shownLastCheck else { return nil }
        return localized("Last checked \(last.formatted(.relative(presentation: .named).locale(HostLocalization.locale)))")
    }
}
