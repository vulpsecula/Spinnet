import AppKit

final class PluginFrameTitleBarView: PageLayoutView {
    private let titleBar = HostTitleBar(title: "", closeLabel: PluginViewModel.closeLabel, closeHelp: localized("Close (Esc)"))
    let busyLine = PluginFrameBusyLineView()

    override init() {
        super.init()
        addSubview(titleBar)
        addSubview(busyLine)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(title: String, subtitle: String?, isPinned: Bool, togglePin: @escaping () -> Void,
                close: @escaping () -> Void, isBusy: Bool, operationBusy: String?) {
        titleBar.title = title
        titleBar.subtitle = subtitle
        titleBar.pin = .init(isPinned: isPinned, label: PluginViewModel.pinLabel(isPinned),
                             help: isPinned ? localized("Unpin") : localized("Keep this view open"))
        titleBar.onTogglePin = togglePin
        titleBar.onClose = close
        busyLine.update(isBusy: isBusy || operationBusy != nil,
                        label: isBusy ? PluginViewModel.busyLabel : operationBusy, help: operationBusy)
        invalidatePageLayout()
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        NSSize(width: width, height: titleBar.intrinsicContentSize.height + PluginFrameBusyLineView.height)
    }

    override func layout() {
        super.layout()
        let height = titleBar.intrinsicContentSize.height
        place(titleBar, y: 0, size: .init(width: bounds.width, height: height))
        place(busyLine, y: height, size: .init(width: bounds.width, height: PluginFrameBusyLineView.height))
    }
}
