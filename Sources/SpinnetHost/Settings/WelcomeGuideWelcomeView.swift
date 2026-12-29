import AppKit

final class WelcomeGuideWelcomeView: WelcomeGuideColumnView {
    private let rows: [(moment: WelcomeGuideDemonstration.Moment, view: WelcomeGuideRowView, icon: LucideIcon, title: String, detail: String)]

    override init() {
        let lines: [(WelcomeGuideDemonstration.Moment, LucideIcon, String, String)] = [
            (.open, .mouse, localized("Open the Menu"), localized("With a mouse button, a keyboard shortcut or the trackpad.")),
            (.point, .chartPie, localized("Point at a Menu Item"), ""),
            (.run, .sparkle, localized("Click to run its Action"), localized("It works on the App you are in."))
        ]
        rows = lines.map { ($0.0, WelcomeGuideRowView(.icon($0.1), title: $0.2, detail: $0.3), $0.1, $0.2, $0.3) }
        super.init()
        append(WelcomeGuideHeaderView(), bottom: HostStyle.Settings.Space.s3)
        appendText(localized("A radial Menu for every App, set up in a few steps."))
        appendCard(rows.map(\.view))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func show(_ moment: WelcomeGuideDemonstration.Moment?) {
        for row in rows {
            row.view.update(.icon(row.icon), title: row.title, detail: row.detail, isCurrent: moment == nil || moment == row.moment)
        }
    }
}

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
