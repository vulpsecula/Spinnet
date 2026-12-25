import AppKit

final class PluginUpdatesBannerView: PluginLibraryLayout {
    private let updates: PluginUpdatesModel
    private let stack = PluginLibraryStack()

    init(updates: PluginUpdatesModel) {
        self.updates = updates
        super.init()
        stack.alignment = .fill
        addSubview(stack)
        observe(updates)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        let caption = localized("Check All for Updates")
        let capsule = PluginLibraryCapsule([
            PluginLibraryGlyphView(.refreshCw, size: 13, color: HostStyle.Chrome.body),
            HostLabel.library(caption, size: 12, weight: .semibold, lines: 1)
        ], spacing: HostStyle.Settings.glyphGap, padding: HostStyle.Settings.Space.s3, height: HostStyle.Settings.Control.sm)
        capsule.fill = { (HostStyle.Chrome.well(0.08), nil) }
        capsule.border = { .clear }
        let check = PluginLibraryButton(title: caption, content: capsule, action: updates.checkNow)
        check.isEnabled = !updates.isCheckingAll && updates.canCheckAll
        capsule.alphaValue = check.isEnabled ? 1 : 0.45
        check.toolTip = updates.canCheckAll ? nil : localized("No installed Plugin declares an Update Source.")
        check.setAccessibilityHelp(check.toolTip)
        let auto = PluginUpdatesAutoToggleView(updates: updates)
        let autoLabel = HostLabel.library(localized("Auto-update"), size: 12, color: HostStyle.Chrome.secondary, lines: 1)
        let controls = PluginLibraryLine([check, NSView(), autoLabel, auto], spacing: 8, flexible: 1)
        controls.setAccessibilityChildren([check, autoLabel, auto])
        controls.insets = NSEdgeInsets(top: 0, left: 14, bottom: 8, right: 14)
        var views: [NSView] = []
        if updates.isCheckingAll {
            let text = localized("Checking for updates…")
            views.append(banner(tint: .controlAccentColor,
                                icon: PluginLibraryFixedFrame(PluginLibraryProgressIndicator(exposesProgress: false), width: 22, height: 22),
                                labels: [HostLabel.library(text, weight: .semibold)], spoken: text, busy: true))
        } else if updates.availableUpdateCount > 0 {
            let text = PluginUpdatesBlockView.availableTitle(updates.availableUpdateCount)
            let checked = PluginUpdatesBlockView.lastChecked(updates)
            var labels = [HostLabel.library(text, weight: .semibold)]
            if let checked { labels.append(.library(checked, size: 11, color: HostStyle.Chrome.secondary)) }
            views.append(banner(tint: .controlAccentColor, icon: PluginLibraryGlyphView(.circleArrowUp.solid, size: 22, color: .controlAccentColor),
                                labels: labels, spoken: [text, checked].compactMap { $0 }.joined(separator: ", "),
                                trailing: PanelPillButton(title: localized("Update All"), prominent: true, action: updates.updateAll)))
        } else if let failure = updates.runFailure {
            views.append(banner(tint: .systemOrange, icon: PluginLibraryGlyphView(.triangleAlert, size: 20, color: .systemOrange),
                                labels: [HostLabel.library(failure, size: 11)], spoken: failure))
        }
        stack.setViews(views + [controls], spacing: 0)
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private func banner(tint: NSColor, icon: NSView, labels: [HostLabel], spoken: String, trailing: NSView? = nil, busy: Bool = false) -> NSView {
        let copy = PluginLibraryStack()
        copy.setViews(labels, spacing: 0)
        for label in labels { label.accessibilityKind = .hidden }
        let line = PluginUpdatesStatusView(tint: tint, icon: icon, text: copy, spoken: spoken, updateButton: trailing as? NSButton, busy: busy)
        let inset = PluginLibraryStack()
        inset.insets = NSEdgeInsets(top: 0, left: 12, bottom: 8, right: 12)
        inset.alignment = .fill
        inset.setViews([line], spacing: 0)
        return inset
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        setNeedsModelUpdate()
    }

    override func measure(width: CGFloat) -> NSSize { stack.measure(width: width) }
    override func placeContent() { stack.frame = bounds }
}
