import AppKit
import SpinnetCore

final class PluginPageActivityListComponentView: PageLayoutView {
    private let empty = HostLabel(color: .secondaryLabelColor)
    private let model: HostActivityListModel
    private var rows: [String: ActivityRow] = [:]
    var onRowsChanged: () -> Void = {}

    init(model: HostActivityListModel) {
        self.model = model
        super.init()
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
        if model.rows.isEmpty { return .init(width: width, height: empty.size(forWidth: width).height) }
        let measured = arrangedRows.map { $0.size(forWidth: width).height }
        return .init(width: width, height: measured.reduce(0, +) + 10 * CGFloat(max(0, measured.count - 1)))
    }

    override func layout() {
        super.layout()
        if !empty.isHidden { place(empty, y: 0, size: empty.size(forWidth: bounds.width)) }
        var y: CGFloat = 0
        for row in arrangedRows {
            let size = row.size(forWidth: bounds.width)
            place(row, y: y, size: size)
            y += size.height + 10
        }
    }

    private final class ActivityRow: PageLayoutView {
        private let name = HostLabel(style: HostTextStyle(size: 13, weight: .bold))
        private let status = HostLabel(style: HostTextStyle(size: 10, monospacedDigit: true))
        private let stop = PagePresentationButton()

        override init() {
            super.init()
            layer?.cornerRadius = 6
            layer?.cornerCurve = .continuous
            stop.title = localized("Stop")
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

        override func updateLayerColors() {
            layer?.backgroundColor = HostStyle.faded(.quaternaryLabelColor, 0.25).cgColor
        }

        private func sizes(_ width: CGFloat) -> (name: NSSize, status: NSSize, stop: NSSize) {
            let button = stop.intrinsicContentSize
            let available = max(1, width - button.width - 32)
            return (name.size(forWidth: available), status.size(forWidth: available), button)
        }

        override func size(forWidth width: CGFloat) -> NSSize {
            let size = sizes(width)
            return .init(width: width, height: 16 + max(size.stop.height, size.name.height + 3 + size.status.height))
        }

        override func layout() {
            super.layout()
            let size = sizes(bounds.width)
            let y = (bounds.height - size.name.height - 3 - size.status.height) / 2
            place(name, x: 8, y: y, size: size.name)
            place(status, x: 8, y: y + size.name.height + 3, size: size.status)
            place(stop, x: bounds.width - 8 - size.stop.width, y: (bounds.height - size.stop.height) / 2, size: size.stop)
        }
    }
}
