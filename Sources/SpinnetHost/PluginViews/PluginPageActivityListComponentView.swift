import AppKit
import SpinnetCore

final class PluginPageActivityListComponentView: PageLayoutView {
    private let empty = HostLabel(color: PluginUIStyle.List.secondary)
    /// Hairlines between rows, as on the Progress board.
    private var separators: [HostView] = []
    static let rowHeight: CGFloat = 44
    private let model: HostActivityListModel
    private var rows: [String: ActivityRow] = [:]
    var onRowsChanged: () -> Void = {}

    init(model: HostActivityListModel) {
        self.model = model
        super.init()
        empty.alignment = .center
        addSubview(empty)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Active activities"))
        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ declaration: PluginPageActivityList) {
        empty.text = declaration.emptyText
        invalidatePageLayout()
    }

    override func applyModelState() {
        let activities = model.rows
        let ids = Set(activities.map(\.id))
        for id in rows.keys.filter({ !ids.contains($0) }) {
            rows.removeValue(forKey: id)?.removeFromSuperview()
        }
        for activity in activities {
            let row = rows[activity.id] ?? ActivityRow()
            if row.superview == nil {
                addSubview(row)
                rows[activity.id] = row
            }
            let id = activity.id
            row.update(activity) { [weak model] in model?.stop(id) }
        }
        empty.isHidden = !activities.isEmpty
        while separators.count < max(0, activities.count - 1) {
            let line = ActivitySeparator()
            addSubview(line)
            separators.append(line)
        }
        while separators.count > max(0, activities.count - 1) { separators.removeLast().removeFromSuperview() }
        setAccessibilityChildren(activities.isEmpty ? [empty] : arrangedRows)
        invalidatePageLayout()
        onRowsChanged()
    }

    private var arrangedRows: [ActivityRow] { model.rows.compactMap { rows[$0.id] } }

    override func accessibilityFrame() -> NSRect {
        if model.rows.isEmpty { return empty.accessibilityFrame() }
        return super.accessibilityFrame()
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        if model.rows.isEmpty { return .init(width: width, height: max(Self.rowHeight, empty.size(forWidth: width).height)) }
        let measured = arrangedRows.map { $0.size(forWidth: width).height }
        return .init(width: width, height: measured.reduce(0, +) + CGFloat(max(0, measured.count - 1)))
    }

    override func layout() {
        super.layout()
        if !empty.isHidden {
            let size = empty.size(forWidth: bounds.width)
            place(empty, x: (bounds.width - size.width) / 2, y: (max(Self.rowHeight, size.height) - size.height) / 2, size: size)
        }
        var y: CGFloat = 0
        for (index, row) in arrangedRows.enumerated() {
            let size = row.size(forWidth: bounds.width)
            place(row, y: y, size: size)
            y += size.height
            if separators.indices.contains(index) {
                place(separators[index], y: y, size: .init(width: bounds.width, height: 1))
                y += 1
            }
        }
    }

    private final class ActivitySeparator: HostView {
        override func updateLayerColors() { layer?.backgroundColor = PluginUIStyle.Progress.track.cgColor }
    }

    private final class ActivityRow: PageLayoutView {
        private let name = HostLabel(style: HostTextStyle(size: 13, weight: .semibold))
        private let status = HostLabel(style: HostTextStyle(size: 12, monospacedDigit: true), color: PluginUIStyle.List.secondary)
        let stop = PagePresentationButton(size: .small)

        override init() {
            super.init()
            stop.title = localized("Stop")
            stop.attributedTitle = NSAttributedString(string: stop.title, attributes: [
                .foregroundColor: PluginUIStyle.Progress.failedText,
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold)
            ])
            stop.setAccessibilityHelp(localized("Stop this Host-owned activity"))
            for view in [name, status, stop] as [NSView] { addSubview(view) }
            setAccessibilityElement(true)
            setAccessibilityRole(.group)
            setAccessibilityChildren([name, status, stop])
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func update(_ activity: HostActivity, stop: @escaping () -> Void) {
            name.text = activity.localizedName
            status.text = activity.localizedStatus
            self.stop.isEnabled = activity.canStop
            self.stop.setAccessibilityLabel(localized("Stop \(activity.localizedName), \(activity.localizedStatus)"))
            self.stop.onPress = stop
            invalidatePageLayout()
        }

        private func sizes(_ width: CGFloat) -> (name: NSSize, status: NSSize, stop: NSSize) {
            let button = stop.intrinsicContentSize
            let available = max(1, width - button.width - 10)
            return (name.size(forWidth: available), status.size(forWidth: available), button)
        }

        override func size(forWidth width: CGFloat) -> NSSize {
            let size = sizes(width)
            return .init(width: width, height: max(PluginPageActivityListComponentView.rowHeight,
                                                   8 + max(size.stop.height, size.name.height + size.status.height)))
        }

        override func layout() {
            super.layout()
            let size = sizes(bounds.width)
            let y = (bounds.height - size.name.height - size.status.height) / 2
            place(name, y: y, size: size.name)
            place(status, y: y + size.name.height, size: size.status)
            place(stop, x: bounds.width - size.stop.width, y: (bounds.height - size.stop.height) / 2, size: size.stop)
        }
    }
}
