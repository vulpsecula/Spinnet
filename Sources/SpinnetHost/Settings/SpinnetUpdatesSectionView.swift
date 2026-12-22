import AppKit

/// Spinnet updates on About: the two automatic choices and betas, then what the last
/// check found. A source build has only the link to the releases page.
final class SpinnetUpdatesSectionView: HostView {
    private let updates: SpinnetUpdatesModel
    private let checks: GeneralSettingsToggle
    private let installs: GeneralSettingsToggle
    private let betas: GeneralSettingsToggle
    private let status: SpinnetUpdateStatusView

    init(updates: SpinnetUpdatesModel) {
        self.updates = updates
        let checksTitle = localized("Check for Spinnet updates automatically")
        let installsTitle = localized("Download and install Spinnet updates automatically")
        let betasTitle = localized("Receive beta updates")
        checks = GeneralSettingsToggle(label: checksTitle, hint: localized("Check once a day for a newer Spinnet.")) {
            updates.checksAutomatically = $0
        }
        installs = GeneralSettingsToggle(label: installsTitle, hint: localized("Updates are installed when Spinnet quits.")) {
            updates.installsAutomatically = $0
        }
        betas = GeneralSettingsToggle(label: betasTitle, hint: localized("Betas come out earlier and are less tested.")) {
            updates.receivesBetas = $0
        }
        status = SpinnetUpdateStatusView(updates: updates)
        super.init()
        let rows = GeneralSettingsStack()
        if updates.updatesItself {
            for (title, toggle) in [(checksTitle, checks), (installsTitle, installs), (betasTitle, betas)] {
                rows.addRow(SettingsCardRowView(title: title, control: toggle, verticalPadding: HostStyle.Settings.Space.s2))
                rows.addRow(AboutSettingsHairline())
            }
        }
        rows.addRow(status)
        pinGeneralContent(rows)
        observe(updates)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        checks.isOn = updates.checksAutomatically
        installs.isOn = updates.installsAutomatically
        installs.isEnabled = updates.allowsAutomaticInstallation
        betas.isOn = updates.receivesBetas
        status.update()
    }
}

private final class SpinnetUpdateStatusView: HostView {
    private let updates: SpinnetUpdatesModel
    private let summary = HostLabel(style: HostStyle.Settings.Font.body)
    private let checked = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let button: PanelPillButton
    private let spacing: CGFloat = 10
    private let verticalInset = HostStyle.Settings.Space.s2

    init(updates: SpinnetUpdatesModel) {
        self.updates = updates
        button = PanelPillButton(title: "", prominent: false) {
            if updates.updatesItself { updates.checkForUpdates() } else { updates.openReleases() }
        }
        super.init()
        button.setAccessibilityTitle("")
        button.cell?.setAccessibilityTitle("")
        for view in [summary, checked, button] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        summary.text = updates.summary
        checked.text = updates.lastCheckText ?? ""
        checked.isHidden = updates.lastCheckText == nil
        if !updates.updatesItself {
            button.title = localized("View Releases")
            button.setAccessibilityLabel(button.title)
            button.setAccessibilityHelp(localized("Open Spinnet's releases on GitHub."))
        } else if updates.available != nil {
            button.title = localized("Update…")
            button.setAccessibilityLabel(localized("Update Spinnet…"))
        } else {
            button.title = localized("Check Now")
            button.setAccessibilityLabel(localized("Check Now for Spinnet updates"))
        }
        button.prominent = updates.available != nil
        button.isEnabled = !updates.updatesItself || updates.canCheck
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private var summaryWidth: CGFloat {
        max(1, (bounds.width > 0 ? bounds.width : 600) - button.intrinsicContentSize.width - spacing)
    }

    private var textHeight: CGFloat {
        summary.size(forWidth: summaryWidth).height
            + (checked.isHidden ? 0 : 1 + checked.size(forWidth: summaryWidth).height)
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 2 * verticalInset + max(textHeight, button.intrinsicContentSize.height))
    }

    override func applyModelState() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // The divider snaps to a pixel before the centres are resolved.
        // Text with a half-point centre shares the upper pixel at 1x.
        let y = verticalInset + pixelRounded((bounds.height - 2 * verticalInset - textHeight) / 2, .down)
        summary.frame = NSRect(x: 0, y: y, width: summaryWidth, height: summary.size(forWidth: summaryWidth).height)
        if !checked.isHidden {
            checked.frame = NSRect(x: 0, y: summary.frame.maxY + 1, width: summaryWidth,
                                   height: checked.size(forWidth: summaryWidth).height)
        }
        let origin = NSPoint(x: summary.frame.maxX + spacing,
                             y: pixelRounded((bounds.height - button.intrinsicContentSize.height) / 2))
        placeAboutPill(button, at: origin, titleRoundsUp: true)
    }
}
