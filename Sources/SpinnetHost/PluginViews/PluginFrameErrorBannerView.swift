import AppKit

final class PluginFrameErrorBannerView: PageLayoutView {
    private let icon = NSImageView()
    private let message = HostLabel()
    private let guidance = HostLabel(style: HostStyle.TextStyle.secondary, color: .secondaryLabelColor)
    private let repair = HostCapsuleButton(title: "", action: {})
    private let iconSize = NSSize(width: 16, height: 15)

    override init() {
        super.init()
        layer?.cornerRadius = HostStyle.Radius.chip
        layer?.cornerCurve = .continuous
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        icon.contentTintColor = .systemOrange
        icon.setAccessibilityElement(false)
        repair.refusesFirstResponder = true
        for view in [icon, message, guidance, repair] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(message: String, guidance: String?, repairTitle: String?, repair: @escaping () -> Void) {
        self.message.text = message
        self.guidance.text = guidance ?? ""
        self.guidance.isHidden = guidance == nil || repairTitle == nil
        self.repair.title = repairTitle ?? ""
        self.repair.isHidden = repairTitle == nil
        self.repair.actionHandler = repair
        let accessibleViews: [NSView] = [self.message, self.guidance, self.repair]
        setAccessibilityChildren(accessibleViews.filter { !$0.isHidden })
        invalidatePageLayout()
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.faded(.systemOrange, 0.12).cgColor
    }

    private func measurements(_ width: CGFloat) -> (message: NSSize, guidance: NSSize, repair: NSSize) {
        let repairSize = repair.isHidden ? .zero : repair.intrinsicContentSize
        let messageSize = message.size(forWidth: max(1, width - 24 - iconSize.width - 8))
        let guidanceSize = guidance.isHidden ? .zero : guidance.size(forWidth: max(1, width - 24 - repairSize.width - 8))
        return (messageSize, guidanceSize, repairSize)
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let sizes = measurements(width)
        return NSSize(width: width, height: 24 + max(iconSize.height, sizes.message.height)
            + (repair.isHidden ? 0 : 8 + max(sizes.guidance.height, sizes.repair.height)))
    }

    override func layout() {
        super.layout()
        let sizes = measurements(bounds.width)
        let firstHeight = max(iconSize.height, sizes.message.height)
        place(icon, x: 12, y: 12, size: iconSize)
        place(message, x: 12 + iconSize.width + 8, y: 12, size: sizes.message)
        guard !repair.isHidden else { return }
        let y = 12 + firstHeight + 8
        let rowHeight = max(sizes.guidance.height, sizes.repair.height)
        place(guidance, x: 12, y: y + (rowHeight - sizes.guidance.height) / 2, size: sizes.guidance)
        place(repair, x: bounds.width - 12 - sizes.repair.width, y: y + (rowHeight - sizes.repair.height) / 2, size: sizes.repair)
    }
}
