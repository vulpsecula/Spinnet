import AppKit

final class PluginFrameErrorBannerView: PageLayoutView {
    private let icon = HostIconView(.warning.weight(.fill), size: 18, color: HostStyle.warningGlyph)
    private let message = HostLabel()
    private let repair = HostCapsuleButton(title: "", action: {})
    private let inset = HostStyle.Settings.Space.s3
    private let gap = HostStyle.Settings.Space.s2

    override init() {
        super.init()
        layer?.cornerRadius = HostStyle.Settings.Radius.md
        repair.textStyle = HostStyle.Settings.Font.bodySmStrong
        for view in [icon, message, repair] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(message: String, guidance: String?, repairTitle: String?, repair: @escaping () -> Void) {
        self.message.text = message
        self.repair.title = repairTitle ?? ""
        self.repair.isHidden = repairTitle == nil
        self.repair.actionHandler = repair
        self.repair.toolTip = guidance
        self.repair.setAccessibilityHelp(guidance)
        let accessibleViews: [NSView] = [self.message, self.repair]
        setAccessibilityChildren(accessibleViews.filter { !$0.isHidden })
        invalidatePageLayout()
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.warningFill.cgColor
    }

    private func measurements(_ width: CGFloat) -> (message: NSSize, repair: NSSize) {
        let available = max(1, width - 2 * inset - icon.intrinsicContentSize.width - 10)
        var button = repair.isHidden ? .zero : repair.intrinsicContentSize
        button.width = min(button.width, available * 0.46)
        return (message.size(forWidth: max(1, available - button.width - (repair.isHidden ? 0 : gap))), button)
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let sizes = measurements(width)
        return NSSize(width: width, height: max(56, 20 + max(sizes.message.height, sizes.repair.height)))
    }

    override func layout() {
        super.layout()
        let sizes = measurements(bounds.width)
        let iconSize = icon.intrinsicContentSize
        place(icon, x: inset, y: (bounds.height - iconSize.height) / 2, size: iconSize)
        place(message, x: inset + iconSize.width + 10, y: (bounds.height - sizes.message.height) / 2, size: sizes.message)
        place(repair, x: bounds.width - inset - sizes.repair.width, y: (bounds.height - sizes.repair.height) / 2,
              size: sizes.repair)
    }
}
