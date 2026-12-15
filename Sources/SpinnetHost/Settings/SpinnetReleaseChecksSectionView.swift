import AppKit

/// The automatic Spinnet release check and the result of the most recent check.
final class SpinnetReleaseChecksSectionView: HostView {
    private let releases: SpinnetReleaseChecksModel
    private let toggle: GeneralSettingsToggle
    private let result: SpinnetReleaseResultView

    init(releases: SpinnetReleaseChecksModel) {
        self.releases = releases
        let title = localized("Check for Spinnet updates automatically")
        let detail = Self.detail(for: releases)
        toggle = GeneralSettingsToggle(label: title, hint: detail) { releases.checksAutomatically = $0 }
        let automaticRow = SettingsCardRowView(title: title, control: toggle, verticalPadding: HostStyle.Settings.Space.s2)
        result = SpinnetReleaseResultView(releases: releases)
        super.init()
        let rows = GeneralSettingsStack()
        rows.addRow(automaticRow)
        rows.addRow(AboutSettingsHairline())
        rows.addRow(result)
        pinGeneralContent(rows)
        observe(releases)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        toggle.isOn = releases.checksAutomatically
        toggle.isEnabled = !releases.isDevelopmentBuild
        result.update()
    }

    private static func detail(for releases: SpinnetReleaseChecksModel) -> String {
        releases.isDevelopmentBuild
            ? SpinnetReleaseChecksModel.developmentBuildNote
            : localized("Once a day, ask GitHub for a newer Spinnet release. Nothing downloads or installs.")
    }
}

private final class SpinnetReleaseResultView: HostView {
    private let releases: SpinnetReleaseChecksModel
    private let spinner = ReleaseCheckSpinner()
    private let summary = HostLabel(style: HostStyle.Settings.Font.body)
    private let checked = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let failure = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refusedText)
    private let releaseButton: PanelPillButton
    private let checkButton: PanelPillButton
    private let spacing: CGFloat = 10
    private let verticalInset = HostStyle.Settings.Space.s2

    init(releases: SpinnetReleaseChecksModel) {
        self.releases = releases
        releaseButton = PanelPillButton(title: localized("View Release"), prominent: true, action: releases.openAvailableRelease)
        checkButton = PanelPillButton(title: localized("Check Now"), prominent: false, action: releases.checkNow)
        super.init()
        releaseButton.setAccessibilityHelp(localized("Open the release page on GitHub. Nothing is downloaded."))
        checkButton.setAccessibilityLabel(localized("Check Now for Spinnet updates"))
        checkButton.setAccessibilityTitle("")
        checkButton.cell?.setAccessibilityTitle("")
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true
        for view in [spinner, summary, checked, failure, releaseButton, checkButton] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        let checking = releases.isChecking
        if spinner.isHidden == checking {
            spinner.isHidden = !checking
            if checking { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        }
        releaseButton.isHidden = releases.availableRelease == nil
        checkButton.isEnabled = !checking
        if case .upToDate(let latest) = releases.status, latest != nil {
            summary.text = localized("Spinnet \(releases.runningVersion) is the latest release")
        } else {
            summary.text = releases.summary
        }
        let shownFailure = checking ? nil : releases.shownFailure
        failure.text = shownFailure ?? ""
        failure.isHidden = shownFailure == nil
        let time = checking ? nil : releases.shownLastCheck
        checked.text = time.map { localized("Last checked \($0.formatted(.relative(presentation: .named).locale(HostLocalization.locale)))") } ?? ""
        checked.isHidden = time == nil
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private var buttons: [PanelPillButton] { releaseButton.isHidden ? [checkButton] : [releaseButton, checkButton] }

    private var summaryWidth: CGFloat {
        let buttonWidth = buttons.reduce(0) { $0 + $1.intrinsicContentSize.width + spacing }
        return max(1, (bounds.width > 0 ? bounds.width : 600) - (spinner.isHidden ? 0 : 22) - buttonWidth)
    }

    private var textHeight: CGFloat {
        summary.size(forWidth: summaryWidth).height
            + (checked.isHidden ? 0 : 1 + checked.size(forWidth: summaryWidth).height)
            + (failure.isHidden ? 0 : 1 + failure.size(forWidth: summaryWidth).height)
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 2 * verticalInset + max(textHeight, checkButton.intrinsicContentSize.height))
    }

    override func applyModelState() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let summarySize = summary.size(forWidth: summaryWidth)
        // The divider snaps to a pixel before the centres are resolved.
        // Text with a half-point centre shares the upper pixel at 1x.
        let y = verticalInset + pixelRounded((bounds.height - 2 * verticalInset - textHeight) / 2, .down)
        let left: CGFloat = spinner.isHidden ? 0 : 22
        summary.frame = NSRect(x: left, y: y, width: summaryWidth, height: summarySize.height)
        var bottom = summary.frame.maxY
        for line in [checked, failure] where !line.isHidden {
            let size = line.size(forWidth: summaryWidth)
            line.frame = NSRect(x: left, y: bottom + 1, width: summaryWidth, height: size.height)
            bottom = line.frame.maxY
        }
        let spinnerSize = spinner.fittingSize
        spinner.frame = NSRect(x: 0, y: (bounds.height - spinnerSize.height) / 2, width: spinnerSize.width, height: spinnerSize.height)
        var x = summary.frame.maxX
        for button in buttons {
            let size = button.intrinsicContentSize
            x += spacing
            let origin = NSPoint(x: x, y: pixelRounded((bounds.height - size.height) / 2))
            placeAboutPill(button, at: origin, titleRoundsUp: true)
            x += size.width
        }
    }
}

private final class ReleaseCheckSpinner: NSProgressIndicator {
    override func isAccessibilityElement() -> Bool { !isHiddenOrHasHiddenAncestor }
    override func accessibilityRole() -> NSAccessibility.Role? { .busyIndicator }
    // An indeterminate indicator has no measured fraction of completed work.
    override func accessibilityValue() -> NSNumber? { 0 }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.busyIndicator.rawValue
        case .value: return accessibilityValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
