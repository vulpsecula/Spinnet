import AppKit
import SpinnetCore

final class PageActionGroupView: PageLayoutView {
    private let flow = HostFlowView(spacing: PluginViewActionsRowView.buttonSpacing)
    private var actions: [PluginPageAction] = []
    private var targets: [String?] = []

    override init() {
        super.init()
        addSubview(flow)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ actions: [PluginPageAction], model: PluginPageModel) {
        let targets = actions.map { model.insertionTargetLabel(of: $0) }
        guard self.actions != actions || self.targets != targets else { return }
        self.actions = actions
        self.targets = targets
        for button in flow.arrangedSubviews { flow.removeArrangedSubview(button) }
        for (action, target) in zip(actions, targets) {
            let button = PluginActionButton(title: action.title, target: target) { [weak model] in model?.choose(action) }
            flow.addArrangedSubview(button)
        }
        invalidatePageLayout()
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        var rowWidth: CGFloat = 0, rowHeight: CGFloat = 0, maxWidth: CGFloat = 0, height: CGFloat = 0
        for view in flow.arrangedSubviews {
            let size = view.intrinsicContentSize
            if rowWidth > 0, rowWidth + flow.spacing + size.width > width {
                height += rowHeight + flow.spacing
                maxWidth = max(maxWidth, rowWidth)
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += (rowWidth > 0 ? flow.spacing : 0) + size.width
            rowHeight = max(rowHeight, size.height)
        }
        return .init(width: min(width, max(maxWidth, rowWidth)), height: height + rowHeight)
    }

    override func layout() {
        super.layout()
        flow.frame = bounds
    }
}
