import AppKit
import SpinnetCore

final class PageAdaptiveComponentView: PageLayoutView {
    private let children: PageComponentChildren
    private var declaration: PluginPageAdaptive?
    private var profile: PluginPageDensityProfile?
    private var viewportHeight: CGFloat?
    private var viewportColumns: Int?
    private var spacing: CGFloat = 0

    init(model: PluginPageModel, onSizeChange: @escaping () -> Void) {
        children = PageComponentChildren(model: model, onSizeChange: onSizeChange)
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ adaptive: PluginPageAdaptive, overrides: [PluginPageTextOverride], choice: ViewportChoice? = nil,
                viewportHeight: CGFloat? = nil) {
        declaration = adaptive
        profile = choice?.profile
        viewportColumns = choice?.columns
        self.viewportHeight = viewportHeight
        spacing = choice?.spacing ?? adaptive.spacing
        children.update(adaptive.content, in: self, overrides: choice?.profile.overrides ?? overrides, fillsCard: choice != nil)
        invalidatePageLayout()
    }

    private struct Measurements {
        let columns: Int
        let cardWidth: CGFloat
        let rowHeights: [CGFloat]
    }

    private func measure(width: CGFloat) -> Measurements {
        guard let adaptive = declaration else { return .init(columns: 1, cardWidth: 0, rowHeights: []) }
        let width = max(width.isFinite ? width : PageSizing.defaultItemsWidth, 0)
        let fitting = ((width + spacing) / (adaptive.minimumCardWidth + spacing)).rounded(.down)
        let fitted = Int(min(Double(adaptive.maximumColumns), max(fitting, 1)))
        let columns = viewportColumns ?? max(1, min(adaptive.maximumColumns, children.views.count, fitted))
        let cardWidth = max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        var rows: [CGFloat] = []
        for (index, child) in children.views.enumerated() {
            let height = max(profile?.minimumCardHeight ?? 0, child.size(forWidth: cardWidth).height)
            if index % columns == 0 { rows.append(height) }
            else { rows[rows.count - 1] = max(rows[rows.count - 1], height) }
        }
        if let viewportHeight {
            let naturalHeight = rows.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * spacing
            let extra = max(0, viewportHeight - naturalHeight) / CGFloat(max(1, rows.count))
            rows = rows.map { $0 + extra }
        }
        return .init(columns: columns, cardWidth: cardWidth, rowHeights: rows)
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let size = measure(width: width)
        return .init(width: width, height: size.rowHeights.reduce(0, +) + CGFloat(max(0, size.rowHeights.count - 1)) * spacing)
    }

    override func layout() {
        super.layout()
        let size = measure(width: bounds.width)
        var y: CGFloat = 0
        for (index, child) in children.views.enumerated() {
            let row = index / size.columns
            if index > 0, index % size.columns == 0 { y += size.rowHeights[row - 1] + spacing }
            let natural = child.size(forWidth: size.cardWidth)
            place(child, x: CGFloat(index % size.columns) * (size.cardWidth + spacing), y: y,
                  size: profile == nil ? natural : .init(width: natural.width, height: size.rowHeights[row]))
        }
    }
}
