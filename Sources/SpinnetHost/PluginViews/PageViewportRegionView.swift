import AppKit
import SpinnetCore

final class PageViewportRegionView: PageLayoutView {
    private let cards: PageAdaptiveComponentView
    private let scroll = PageScrollingView()
    private var adaptive: PluginPageAdaptive?
    private var fit: PluginPageViewportFit?
    private var choiceSize: NSSize?

    init(model: PluginPageModel, onSizeChange: @escaping () -> Void) {
        cards = PageAdaptiveComponentView(model: model, onSizeChange: onSizeChange)
        super.init()
        scroll.documentView = cards
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ adaptive: PluginPageAdaptive, fit: PluginPageViewportFit) {
        self.adaptive = adaptive
        self.fit = fit
        choiceSize = nil
        needsLayout = true
    }

    override func size(forWidth width: CGFloat) -> NSSize { .init(width: width, height: 460) }

    override func layout() {
        super.layout()
        guard let adaptive, let fit else { return }
        scroll.frame = bounds
        if choiceSize != bounds.size {
            let choice = ViewportChoice(adaptive: adaptive, fit: fit, size: bounds.size)
            cards.update(adaptive, overrides: [], choice: choice, viewportHeight: bounds.height)
            choiceSize = bounds.size
        }
        cards.setFrameSize(cards.size(forWidth: bounds.width))
    }
}
