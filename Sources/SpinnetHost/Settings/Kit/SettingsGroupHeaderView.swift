import AppKit

/// The first row of a group card that carries one large icon for the group,
/// so that the rows under it need none of their own.
final class SettingsGroupHeaderView: PrivacyLayoutView {
    static let iconSide = HostStyle.Settings.Control.lg
    static let textIndent = HostStyle.Settings.Space.s4 + iconSide + HostStyle.Settings.Space.s3

    private let icon: SettingsGlyphBadgeView
    private let title: HostLabel
    private let countLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let divider = SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)

    var count: String {
        get { countLabel.text }
        set {
            guard countLabel.text != newValue else { return }
            countLabel.text = newValue
            countLabel.isHidden = newValue.isEmpty
            invalidatePrivacyLayout()
        }
    }

    init(_ glyph: LucideIcon, title text: String) {
        icon = SettingsGlyphBadgeView(glyph, side: Self.iconSide, glyphSize: 24, cornerRadius: HostStyle.Settings.Radius.md)
        title = HostLabel(text, style: HostStyle.Settings.Font.cta, color: HostStyle.Chrome.label)
        super.init()
        title.accessibilityKind = .heading
        countLabel.isHidden = true
        for view in [icon, title, countLabel, divider] { addSubview(view) }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let side = Self.iconSide
        let padding = HostStyle.Settings.Space.s3
        let textWidth = max(1, width - Self.textIndent - HostStyle.Settings.Space.s4)
        let titleHeight = title.size(forWidth: textWidth).height
        let countHeight = countLabel.isHidden ? 0 : countLabel.size(forWidth: textWidth).height
        let gap = countLabel.isHidden ? 0 : HostStyle.Settings.subtitleGap
        let text = titleHeight + gap + countHeight
        let height = max(side, text) + 2 * padding
        let top = (height - text) / 2
        place(icon, x: HostStyle.Settings.Space.s4, y: (height - side) / 2, width: side, height: side, placing: placing)
        place(title, x: Self.textIndent, y: top, width: textWidth, height: titleHeight, placing: placing)
        place(countLabel, x: Self.textIndent, y: top + titleHeight + gap, width: textWidth, height: countHeight, placing: placing)
        place(divider, y: height, width: width, height: HostStyle.Settings.hairline, placing: placing)
        return height + HostStyle.Settings.hairline
    }
}
