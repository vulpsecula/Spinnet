import AppKit

final class PluginLibraryEmptyStateView: PluginLibraryLayout {
    private let stack = PluginLibraryStack()

    init(title: String, detail: String) {
        super.init()
        stack.alignment = .center
        stack.insets = NSEdgeInsets(top: 26, left: 0, bottom: 26, right: 0)
        let detail = HostLabel.library(detail, size: 11.5, color: HostStyle.Chrome.secondary)
        detail.alignment = .center
        stack.setViews([
            PluginLibraryGlyphView(.magnifyingGlass, size: 22, color: HostStyle.Chrome.tertiary),
            HostLabel(title, style: HostStyle.TextStyle.bodyEmphasis), detail
        ], spacing: 6)
        addSubview(stack)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { stack.measure(width: width) }
    override func placeContent() { stack.frame = bounds }
}
