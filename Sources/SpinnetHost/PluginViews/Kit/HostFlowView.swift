import AppKit

/// SwiftUI's PluginViewFlowLayout: its arranged views in rows, each at its
/// own fitting size, `spacing` apart in both directions. A view moves to a
/// new row when the row is full. Each is centred vertically in its row.
/// Its intrinsic height follows its width; its intrinsic width is the
/// widest row.
final class HostFlowView: HostView {
    var spacing: CGFloat { didSet { invalidateRows() } }
    private(set) var arrangedSubviews: [NSView] = []

    private let measurement = NSTextField()
    private var positions: [NSView: [NSLayoutConstraint]] = [:]
    private var childSizes: [NSView: NSSize] = [:]

    init(spacing: CGFloat = 6) {
        self.spacing = spacing
        super.init()
        let cell = FlowMeasurementCell(textCell: "")
        cell.flow = self
        measurement.cell = cell
        measurement.isEditable = false
        measurement.isSelectable = false
        measurement.isBordered = false
        measurement.isHidden = true
        measurement.cell?.wraps = true
        measurement.cell?.lineBreakMode = .byWordWrapping
        measurement.translatesAutoresizingMaskIntoConstraints = false
        measurement.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(measurement)
        NSLayoutConstraint.activate([
            measurement.leadingAnchor.constraint(equalTo: leadingAnchor),
            measurement.trailingAnchor.constraint(equalTo: trailingAnchor),
            measurement.topAnchor.constraint(equalTo: topAnchor),
            measurement.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        clipsToBounds = false
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func addArrangedSubview(_ view: NSView) {
        guard !arrangedSubviews.contains(view) else { return }
        arrangedSubviews.append(view)
        addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        let constraints = [view.leadingAnchor.constraint(equalTo: leadingAnchor),
                           view.topAnchor.constraint(equalTo: topAnchor)]
        positions[view] = constraints
        childSizes[view] = view.frame.size
        NSLayoutConstraint.activate(constraints)
        view.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(childFrameChanged(_:)),
                                               name: NSView.frameDidChangeNotification, object: view)
        invalidateRows()
    }

    func removeArrangedSubview(_ view: NSView) {
        if arrangedSubviews.contains(view) { view.removeFromSuperview() }
    }

    override func willRemoveSubview(_ subview: NSView) {
        if let constraints = positions.removeValue(forKey: subview) {
            NSLayoutConstraint.deactivate(constraints)
            childSizes.removeValue(forKey: subview)
            NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: subview)
            arrangedSubviews.removeAll { $0 === subview }
            invalidateRows()
        }
        super.willRemoveSubview(subview)
    }

    override var intrinsicContentSize: NSSize { measure(width: bounds.width > 0 ? bounds.width : .infinity).asOwnSize }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged {
            invalidateRows()
            placeSubviews()
        }
    }

    override func layout() {
        super.layout()
        placeSubviews()
    }

    private func placeSubviews() {
        let sizes = arrangedSubviews.map(\.fittingSize)
        var y = bounds.minY
        for row in rows(for: sizes, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = sizes[index]
                let view = arrangedSubviews[index]
                let origin = NSPoint(x: x, y: y + (row.height - size.height) / 2)
                if let constraints = positions[view], view.frame.origin != origin {
                    constraints[0].constant = origin.x
                    constraints[1].constant = origin.y
                    // The current layout pass may already have assigned the
                    // child's old frame. Apply its new origin in this pass.
                    view.setFrameOrigin(origin)
                }
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    fileprivate func measure(width: CGFloat) -> NSSize {
        let rows = rows(for: arrangedSubviews.map(\.fittingSize), width: width)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        // As SwiftUI's sizeThatFits: never wider than the width it was
        // offered, even when one view alone is wider and overflows.
        return NSSize(width: min(rows.map(\.width).max() ?? 0, width), height: height)
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for sizes: [NSSize], width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in sizes.indices {
            let size = sizes[index]
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty, needed > width {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }

    @objc private func childFrameChanged(_ notification: Notification) {
        guard let child = notification.object as? NSView, childSizes[child] != child.frame.size else { return }
        childSizes[child] = child.frame.size
        invalidateRows()
    }

    private func invalidateRows() {
        measurement.invalidateIntrinsicContentSize()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}

// AppKit asks a wrapping cell for its height at the solver's proposed
// width, including before the first frame has been assigned.
private final class FlowMeasurementCell: NSTextFieldCell {
    weak var flow: HostFlowView?

    override var cellSize: NSSize { flow?.measure(width: .infinity) ?? .zero }

    override func cellSize(forBounds rect: NSRect) -> NSSize {
        flow?.measure(width: rect.width > 0 ? rect.width : .infinity) ?? .zero
    }
}
