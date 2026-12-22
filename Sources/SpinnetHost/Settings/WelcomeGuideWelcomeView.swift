import AppKit

/// The Welcome Guide's first step: what Spinnet is, and the three moments of
/// a run, lit in turn as the stage beside them plays them.
final class WelcomeGuideWelcomeView: WelcomeGuideColumnView {
    private let rows: [(moment: WelcomeGuideDemonstration.Moment, view: WelcomeGuideRowView, icon: PhosphorIcon, title: String, detail: String)]

    override init() {
        let lines: [(WelcomeGuideDemonstration.Moment, PhosphorIcon, String, String)] = [
            (.open, .mouse, localized("Open the Menu"), localized("With a mouse button, a keyboard shortcut or the trackpad, in any App.")),
            (.point, .chartDonut, localized("Point at a Menu Item"), localized("The Slot under the pointer rises.")),
            (.run, .sparkle, localized("Click to run its Action"), localized("The Menu closes, and the Action works on the App you are in."))
        ]
        rows = lines.map { ($0.0, WelcomeGuideRowView(.icon($0.1), title: $0.2, detail: $0.3), $0.1, $0.2, $0.3) }
        super.init()
        append(WelcomeGuideHeaderView(), bottom: HostStyle.Settings.Space.s3)
        appendText(localized("Spinnet opens a radial Menu wherever you are. This guide sets it up with you, and then you run it once yourself."))
        appendCard(rows.map(\.view), bottom: HostStyle.Settings.Space.s4)
        appendText(localized("You can change all of this later in Settings, and reopen this guide from General."),
                   color: HostStyle.Chrome.secondary)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Nil lights every row: the stage is still.
    func show(_ moment: WelcomeGuideDemonstration.Moment?) {
        for row in rows {
            row.view.update(.icon(row.icon), title: row.title, detail: row.detail, isCurrent: moment == nil || moment == row.moment)
        }
    }
}

/// Spinnet's icon over the welcome, as About and General show its name.
private final class WelcomeGuideHeaderView: PrivacyLayoutView {
    private let icon = GeneralSettingsDecorationImage()
    private let title = HostLabel(WelcomeGuideStep.welcome.title, style: HostStyle.Settings.Font.titleSm)

    override init() {
        super.init()
        setAccessibilityElement(false)
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleAxesIndependently
        icon.setAccessibilityElement(false)
        title.accessibilityKind = .heading
        title.tracking = -0.44
        addSubview(icon)
        addSubview(title)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let side: CGFloat = 68
        let titleHeight = title.size(forWidth: width).height
        place(icon, x: 0, y: 0, width: side, height: side, placing: placing)
        place(title, x: HostStyle.Settings.Space.s1, y: side + HostStyle.Settings.Space.s3, width: width, height: titleHeight,
              placing: placing)
        return side + HostStyle.Settings.Space.s3 + titleHeight
    }
}
