import AppKit

/// The panel's content layout. The scroll view proposes its width to every
/// row, and the rows return their height at that width.
class PluginLibraryLayout: HostView {
    private var groupingRole: NSAccessibility.Role?

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
    }

    func measure(width: CGFloat) -> NSSize { .zero }
    func placeContent() {}

    override var intrinsicContentSize: NSSize {
        let width = !translatesAutoresizingMaskIntoConstraints && bounds.width > 0 ? bounds.width : .infinity
        return measure(width: width).asOwnSize
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = frame.width != newSize.width
        super.setFrameSize(newSize)
        if widthChanged && !translatesAutoresizingMaskIntoConstraints { invalidateIntrinsicContentSize() }
    }
    override func layout() {
        super.layout()
        placeContent()
    }

    func place(_ view: NSView, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        let left = pixelRounded(x)
        let top = pixelRounded(y)
        view.frame = NSRect(x: left, y: top, width: max(0, pixelRounded(x + width) - left),
                            height: max(0, pixelRounded(y + height) - top))
    }

    func group(_ label: String) { configureAccessibility(role: .group, label: label) }

    func configureAccessibility(role: NSAccessibility.Role, label: String?) {
        setAccessibilityElement(true)
        groupingRole = role
        setAccessibilityRole(role)
        setAccessibilityLabel(label)
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityRole() -> NSAccessibility.Role? { groupingRole ?? super.accessibilityRole() }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if let groupingRole, attribute == .role { return groupingRole.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }
}

extension NSView {
    func librarySize(width: CGFloat = .infinity) -> NSSize {
        if let view = self as? PluginLibraryLayout { return view.measure(width: width) }
        if let label = self as? HostLabel { return label.size(forWidth: width) }
        if let row = self as? PrivacyLayoutView { return NSSize(width: width, height: row.contentHeight(forWidth: width)) }
        let size = intrinsicContentSize
        return NSSize(width: min(width, size.width >= 0 ? size.width : fittingSize.width),
                      height: size.height >= 0 ? size.height : fittingSize.height)
    }
}

extension HostLabel {
    static func library(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
                        color: NSColor = HostStyle.Chrome.label, lines: Int? = nil) -> HostLabel {
        let label = HostLabel(text, style: HostTextStyle(size: size, weight: weight), color: color)
        label.lineLimit = lines
        return label
    }

    static func librarySystem(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
                              color: NSColor = .labelColor) -> HostLabel {
        let label = HostLabel(text, color: color)
        label.attributedText = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)])
        return label
    }
}

final class PluginLibraryStack: PluginLibraryLayout {
    struct Item {
        let view: NSView
        let gap: CGFloat

        init(_ view: NSView, after gap: CGFloat = 0) {
            self.view = view
            self.gap = gap
        }
    }

    enum Alignment { case leading, center, fill }
    var items: [Item] = [] {
        didSet {
            for item in oldValue where !items.contains(where: { $0.view === item.view }) {
                item.view.removeFromSuperview()
            }
            for item in items where item.view.superview !== self { addSubview(item.view) }
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }
    var insets = NSEdgeInsets()
    var alignment: Alignment = .leading

    func setViews(_ views: [NSView], spacing: CGFloat) {
        items = views.enumerated().map { Item($0.element, after: $0.offset + 1 == views.count ? 0 : spacing) }
    }

    override func measure(width: CGFloat) -> NSSize {
        let available = max(1, width - insets.left - insets.right)
        var size = NSSize(width: 0, height: insets.top + insets.bottom)
        for item in items {
            let fitting = item.view.librarySize(width: available)
            size.width = max(size.width, fitting.width)
            size.height += fitting.height + item.gap
        }
        size.width += insets.left + insets.right
        return size
    }

    override func placeContent() {
        let width = max(1, bounds.width - insets.left - insets.right)
        var y = insets.top
        for item in items {
            let size = item.view.librarySize(width: width)
            let x = alignment == .center ? (width - size.width) / 2 : 0
            place(item.view, x: insets.left + x, y: y, width: alignment == .fill ? width : size.width, height: size.height)
            y += size.height + item.gap
        }
    }
}

final class PluginLibraryLine: PluginLibraryLayout {
    let views: [NSView]
    let spacing: CGFloat
    let flexible: Int?
    let topAligned: Bool
    var insets = NSEdgeInsets()
    var minimumHeight: CGFloat = 0
    var roundsCenterDown: [NSView] = []
    var roundsScaledCenterDown: [NSView] = []
    var compressedChild: Int?
    var fillsChild: Int?
    var centerRounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero

    /// A flexible child takes the available width. An empty view in that
    /// position acts as a spacer, with its minimum included in the spacing.
    init(_ views: [NSView], spacing: CGFloat, flexible: Int? = nil, topAligned: Bool = false) {
        self.views = views
        self.spacing = spacing
        self.flexible = flexible
        self.topAligned = topAligned
        super.init()
        views.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func sizes(width: CGFloat) -> [NSSize] {
        var sizes = views.map { $0.librarySize() }
        guard let child = flexible ?? fillsChild ?? compressedChild, width.isFinite else { return sizes }
        let fixed = sizes.enumerated().reduce(CGFloat.zero) { $0 + ($1.offset == child ? 0 : $1.element.width) }
        let available = max(1, width - fixed - spacing * CGFloat(max(0, views.count - 1)) - insets.left - insets.right)
        sizes[child] = views[child].librarySize(width: available)
        if flexible != nil || fillsChild != nil { sizes[child].width = available }
        return sizes
    }

    override func measure(width: CGFloat) -> NSSize {
        let sizes = sizes(width: width)
        return NSSize(width: sizes.map(\.width).reduce(0, +) + CGFloat(max(0, views.count - 1)) * spacing + insets.left + insets.right,
                      height: max(minimumHeight, (sizes.map(\.height).max() ?? 0) + insets.top + insets.bottom))
    }

    override func placeContent() {
        var x = insets.left
        let height = bounds.height - insets.top - insets.bottom
        for (view, size) in zip(views, sizes(width: bounds.width)) {
            let roundDown = roundsCenterDown.contains { $0 === view }
                || (hostEnvironment.textScale > 1 && roundsScaledCenterDown.contains { $0 === view })
            let rounding = roundDown ? FloatingPointRoundingRule.down : centerRounding
            let offset = topAligned ? 0 : (height - size.height) / 2
            let centered = (view as? PluginLibraryFixedFrame)?.centeredTop(offset, rounding: rounding, width: size.width)
                ?? pixelRounded(offset, rounding)
            let top = insets.top + centered
            place(view, x: x, y: top, width: size.width, height: size.height)
            x += size.width + spacing
        }
    }
}

final class PluginLibraryScrollView: NSScrollView {
    let list = PluginLibraryStack()
    private var observer: NSObjectProtocol?

    init(hostScroller: Bool = true) {
        super.init(frame: .zero)
        drawsBackground = false
        contentView.clipsToBounds = true
        borderType = .noBorder
        list.alignment = .fill
        documentView = list
        if hostScroller {
            installScroller()
            observer = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                                               object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.installScroller() }
            }
        } else {
            hasVerticalScroller = true
            scrollerStyle = .overlay
            autohidesScrollers = true
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    deinit { observer.map(NotificationCenter.default.removeObserver) }

    private func installScroller() {
        if !(verticalScroller is HostScroller) { verticalScroller = HostScroller() }
        if !hasVerticalScroller { hasVerticalScroller = true }
        if hasHorizontalScroller { hasHorizontalScroller = false }
        if scrollerStyle != .overlay { scrollerStyle = .overlay }
        if !autohidesScrollers { autohidesScrollers = true }
    }

    func layoutList() {
        let origin = contentView.bounds.origin
        let width = contentSize.width
        list.frame = NSRect(x: 0, y: 0, width: width, height: list.measure(width: width).height)
        contentView.scroll(to: contentView.constrainBoundsRect(NSRect(origin: origin, size: contentSize)).origin)
        reflectScrolledClipView(contentView)
        list.needsLayout = true
    }

    /// Brings a view of the list to the middle, as far as the list goes.
    func reveal(_ view: NSView) {
        let rect = view.convert(view.bounds, to: list)
        let origin = NSPoint(x: 0, y: rect.midY - contentSize.height / 2)
        contentView.scroll(to: contentView.constrainBoundsRect(NSRect(origin: origin, size: contentSize)).origin)
        reflectScrolledClipView(contentView)
    }
}

/// A single group card for measured rows, with inset Settings hairlines.
final class SettingsGroupedRowsView: PluginLibraryLayout {
    private let card = SettingsCardView()
    private var rows: [NSView] = []
    private var dividers: [SettingsRowDividerView] = []

    init(_ rows: [NSView]) {
        super.init()
        addSubview(card)
        setRows(rows)
    }

    func setRows(_ rows: [NSView]) {
        guard !self.rows.elementsEqual(rows, by: { $0 === $1 }) else { return }
        for row in self.rows where !rows.contains(where: { $0 === row }) { row.removeFromSuperview() }
        for row in rows where row.superview !== card.contentView { card.contentView.addSubview(row) }
        self.rows = rows
        dividers.forEach { $0.removeFromSuperview() }
        dividers = (0..<max(0, rows.count - 1)).map { _ in SettingsRowDividerView() }
        dividers.forEach(card.contentView.addSubview)
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize {
        let sizes = rows.map { $0.librarySize(width: width) }
        return NSSize(width: width.isFinite ? width : sizes.map(\.width).max() ?? 0,
                      height: sizes.reduce(0) { $0 + $1.height } + CGFloat(dividers.count) * HostStyle.Settings.hairline)
    }

    override func placeContent() {
        card.frame = bounds
        let inset = HostStyle.Settings.Space.s2_5
        let width = bounds.width
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let height = row.librarySize(width: width).height
            place(row, x: 0, y: y, width: width, height: height)
            y += height
            if dividers.indices.contains(index) {
                let hairline = HostStyle.Settings.hairline
                dividers[index].frame = NSRect(x: inset, y: y, width: max(0, width - 2 * inset), height: hairline)
                y += hairline
            }
        }
    }
}
