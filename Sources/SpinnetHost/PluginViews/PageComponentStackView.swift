import AppKit
import SpinnetCore

final class PageComponentStackView: PageBoxStyleView {
    private let children: PageComponentChildren
    private let horizontal: Bool
    private var fillsCard = false

    init(model: PluginPageModel, horizontal: Bool, onSizeChange: @escaping () -> Void) {
        children = PageComponentChildren(model: model, onSizeChange: onSizeChange)
        self.horizontal = horizontal
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ stack: PluginPageStack, overrides: [PluginPageTextOverride], fillsCard: Bool) {
        self.fillsCard = fillsCard
        boxStyle = stack.style
        children.update(stack.content, in: self, overrides: overrides)
        invalidatePageLayout()
    }

    private var spacing: CGFloat { horizontal ? 8 : 4 }

    /// A horizontal stack offers the least flexible children their shares first.
    private func measurements(width: CGFloat) -> [NSSize] {
        let views = children.views
        guard horizontal else { return views.map { $0.size(forWidth: width) } }
        let limits = views.map { ($0.size(forWidth: 1).width, $0.size(forWidth: width).width) }
        let order = views.indices.sorted { limits[$0].1 - limits[$0].0 < limits[$1].1 - limits[$1].0 }
        var remaining = width - CGFloat(max(0, views.count - 1)) * spacing
        var sizes = Array(repeating: NSSize.zero, count: views.count)
        for (index, child) in order.enumerated() {
            let share = max(1, remaining / CGFloat(order.count - index))
            sizes[child] = views[child].size(forWidth: share)
            remaining -= sizes[child].width
        }
        return sizes
    }

    /// Where each child of a row starts and how tall the row is. Children
    /// share one control line: a button beside a titled field sits level
    /// with the field's box, not with the title and box together.
    private func rowMetrics(_ sizes: [NSSize]) -> (tops: [CGFloat], height: CGFloat) {
        let centres = zip(children.views, sizes).map { $0.controlCentre(forWidth: $1.width) }
        let line = centres.max() ?? 0
        let tops = centres.map { line - $0 }
        return (tops, zip(tops, sizes).map { $0 + $1.height }.max() ?? 0)
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        let sizes = measurements(width: max(1, width - 2 * padding))
        let gaps = CGFloat(max(0, sizes.count - 1)) * spacing
        let widthTaken = horizontal && !fillsCard ? sizes.map(\.width).reduce(0, +) + gaps + 2 * padding : width
        let height = horizontal ? rowMetrics(sizes).height : sizes.map(\.height).reduce(0, +) + gaps
        return .init(width: widthTaken, height: height + 2 * padding)
    }

    override func layout() {
        super.layout()
        let sizes = measurements(width: max(1, bounds.width - 2 * padding))
        let row = horizontal ? rowMetrics(sizes) : (tops: [], height: 0)
        var offset = padding
        for (index, (child, size)) in zip(children.views, sizes).enumerated() {
            let x = horizontal ? offset : padding
            let y = horizontal ? padding + row.tops[index] : offset
            place(child, x: x, y: y, size: size)
            offset += (horizontal ? size.width : size.height) + spacing
        }
    }
}
