import AppKit
import SpinnetCore

/// The Plugin View's detail: a vertical scroll view of sections on one
/// detail card, parted by 0.5-point hairlines. The card is a surface
/// (DESIGN.md, Host panels): 8 in from the panel with radius 14.
final class PluginViewDetailView: PageLayoutView {
    static let minimumViewportHeight: CGFloat = 64
    static let maximumNaturalHeight: CGFloat = 380

    private let model: PluginViewModel
    private let scroll = NSScrollView()
    private let surface = PluginViewDetailSurfaceView()
    private var sectionCount = 0

    init(model: PluginViewModel) {
        self.model = model
        super.init()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.verticalScroller = HostScroller()
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.focusRingType = .none
        scroll.documentView = surface
        addSubview(scroll)
        layer?.cornerRadius = PluginUIStyle.surfaceRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        refreshLayerColors()
    }

    override func updateLayerColors() {
        layer?.backgroundColor = PluginUIStyle.List.card.cgColor
        layer?.borderWidth = HostStyle.increaseContrast ? 1 : 0
        layer?.borderColor = HostStyle.contrastLine.cgColor
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        guard let detail = model.description.detail else {
            isHidden = true
            sectionCount = 0
            surface.update(sections: [], model: model)
            invalidatePageLayout()
            return
        }
        isHidden = false
        sectionCount = detail.sections.count
        surface.update(sections: detail.sections, model: model)
        invalidatePageLayout()
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        guard !isHidden else { return .zero }
        let contentHeight = surface.size(forWidth: width).height
        let floor = CGFloat(sectionCount) * Self.minimumViewportHeight
        let height = min(max(contentHeight, floor), Self.maximumNaturalHeight)
        return NSSize(width: width, height: height)
    }

    override func layout() {
        super.layout()
        guard !isHidden else { return }
        scroll.frame = bounds
        let contentHeight = surface.size(forWidth: bounds.width).height
        surface.frame = NSRect(x: 0, y: 0, width: bounds.width, height: contentHeight)
    }
}
