import AppKit

final class AppListView: HostView, NSTextFieldDelegate {
    static let width: CGFloat = 256
    static let rowHeight: CGFloat = 32
    private static let padding = HostStyle.Settings.Space.s1

    let model: AppListModel
    let search = SettingsSearchRow(prompt: localized("Search Apps"))
    var onChoose: (ListedApp) -> Void = { _ in }
    var onFinder: () -> Void = {}
    var onRemoval: () -> Void = {}
    var onClose: () -> Void = {}

    private let listHeight: CGFloat
    private let scroll = HostScrollView()
    private let list = HostView()
    private let empty = HostLabel(style: HostStyle.Settings.Font.bodyRegular, color: HostStyle.Chrome.secondary)
    private var rowViews: [HostView] = []
    private var shownRows: [AppListModel.Row]?
    private var scrollsAtLayout = false
    private let finder: AppListRowView
    private let removal: AppListRowView
    private let finderLine = SettingsRowDividerView(inset: HostStyle.Settings.Space.s2)
    private let removalLine = SettingsRowDividerView(inset: HostStyle.Settings.Space.s2)

    init(model: AppListModel, listHeight: CGFloat) {
        self.model = model
        self.listHeight = listHeight
        finder = AppListRowView(title: localized("Choose in Finder"), glyph: .folder, shortcut: "⌘O")
        removal = AppListRowView(title: model.content.removal?.title ?? "", glyph: .trash2, isDestructive: true)
        super.init()
        search.field.delegate = self
        search.field.setAccessibilityLabel(localized("Search Apps"))
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.installHostScroller()
        scroll.documentView = list
        list.setAccessibilityElement(true)
        list.setAccessibilityRole(.list)
        list.setAccessibilityLabel(localized("Apps"))
        empty.lineLimit = 2
        empty.alignment = .center
        for view in [search, scroll, empty, finderLine, finder, removalLine, removal] as [NSView] { addSubview(view) }
        wire(finder, .finder) { [weak self] in self?.onFinder() }
        wire(removal, .removal) { [weak self] in self?.onRemoval() }
        removal.onLeave = { [weak self] in
            guard let self, model.highlight == .removal else { return }
            highlight(.none)
        }
        reload(scrolls: true)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        var height = 2 * Self.padding + search.intrinsicContentSize.height + Self.padding + listHeight
        height += Self.lineSpace + Self.rowHeight
        if model.content.removal != nil { height += Self.lineSpace + Self.rowHeight }
        return NSSize(width: Self.width, height: height)
    }

    private static let lineSpace = 2 * HostStyle.Settings.Space.s1 + HostStyle.Settings.hairline

    private func wire(_ row: AppListRowView, _ target: AppListModel.Highlight, choose: @escaping () -> Void) {
        row.onPoint = { [weak self] in self?.highlight(target) }
        row.onChoose = choose
    }

    func reload(scrolls: Bool) {
        if shownRows != model.rows { rebuildRows() }
        showHighlight(scrolls: false)
        scrollsAtLayout = scrollsAtLayout || scrolls
        empty.isHidden = !model.rows.isEmpty
        empty.text = model.trimmedQuery.isEmpty ? localized("Reading Apps…") : localized("No App named “\(model.trimmedQuery)”")
        needsLayout = true
    }

    private func rebuildRows() {
        shownRows = model.rows
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = model.rows.enumerated().map { index, row in
            switch row.kind {
            case .header(let title): return AppListHeaderView(title)
            case .app(let app):
                let view = AppListRowView(app: app, row: row)
                wire(view, .row(index)) { [weak self] in self?.choose(app, mark: row.mark) }
                return view
            }
        }
        rowViews.forEach(list.addSubview)
        list.setAccessibilityChildren(rowViews)
        layoutList()
    }

    private func layoutList() {
        var y: CGFloat = 0
        for view in rowViews {
            let height = view is AppListHeaderView ? AppListHeaderView.height : Self.rowHeight
            view.frame = NSRect(x: 0, y: y, width: Self.width - 2 * Self.padding, height: height)
            y += height
        }
        list.setFrameSize(NSSize(width: Self.width - 2 * Self.padding, height: y))
    }

    override func layout() {
        super.layout()
        let width = bounds.width - 2 * Self.padding
        var y = Self.padding
        search.frame = NSRect(x: Self.padding, y: y, width: width, height: search.intrinsicContentSize.height)
        y = search.frame.maxY + Self.padding
        scroll.frame = NSRect(x: Self.padding, y: y, width: width, height: listHeight)
        scroll.tile()
        let emptyHeight = empty.size(forWidth: width - 2 * HostStyle.Settings.Space.s3).height
        empty.frame = NSRect(x: Self.padding + HostStyle.Settings.Space.s3, y: y + (listHeight - emptyHeight) / 2,
                             width: width - 2 * HostStyle.Settings.Space.s3, height: emptyHeight)
        y += listHeight
        for (line, row) in [(finderLine, finder), (removalLine, removal)] {
            let isShown = row === finder || model.content.removal != nil
            line.isHidden = !isShown
            row.isHidden = !isShown
            line.frame = NSRect(x: Self.padding, y: y + HostStyle.Settings.Space.s1, width: width, height: HostStyle.Settings.hairline)
            row.frame = NSRect(x: Self.padding, y: y + Self.lineSpace, width: width, height: Self.rowHeight)
            y = row.frame.maxY
        }
        if scrollsAtLayout {
            scrollsAtLayout = false
            showHighlight(scrolls: true)
        }
    }

    private func highlight(_ target: AppListModel.Highlight) {
        guard model.highlight != target else { return }
        model.highlight(target)
        showHighlight(scrolls: false)
    }

    private func showHighlight(scrolls: Bool) {
        finder.isHighlighted = model.highlight == .finder
        removal.isHighlighted = model.highlight == .removal
        for (index, view) in rowViews.enumerated() {
            guard let row = view as? AppListRowView else { continue }
            row.isHighlighted = model.highlight == .row(index)
            if row.isHighlighted, scrolls {
                let isFirst = index > 0 && rowViews[index - 1] is AppListHeaderView
                scroll.reveal(isFirst ? row.frame.union(rowViews[index - 1].frame) : row.frame, of: list)
            }
        }
    }

    private func choose(_ app: ListedApp, mark: AppListContent.Mark) {
        guard mark != .locked else { return }
        onChoose(app)
    }

    func chooseHighlighted() {
        switch model.highlight {
        case .none: return
        case .row(let index):
            guard model.rows.indices.contains(index), let app = model.rows[index].app else { return }
            choose(app, mark: model.rows[index].mark)
        case .finder: onFinder()
        case .removal: onRemoval()
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        model.search(search.field.stringValue)
        reload(scrolls: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)): move(by: -1)
        case #selector(NSResponder.moveDown(_:)): move(by: 1)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): move(by: -8)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): move(by: 8)
        case #selector(NSResponder.insertNewline(_:)): chooseHighlighted()
        case #selector(NSResponder.cancelOperation(_:)): onClose()
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
        default: return false
        }
        return true
    }

    private func move(by step: Int) {
        model.moveHighlight(by: step)
        showHighlight(scrolls: true)
        let name: String
        switch model.highlight {
        case .none: return
        case .row: name = model.highlightedApp?.name ?? ""
        case .finder: name = localized("Choose in Finder")
        case .removal: name = model.content.removal?.title ?? ""
        }
        guard let window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: name, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }
}

final class AppListHeaderView: HostView {
    static let height: CGFloat = 24
    private let label: HostLabel

    init(_ title: String) {
        label = HostLabel(title, style: HostTextStyle(size: 11, weight: .semibold), color: HostStyle.Chrome.secondary)
        super.init()
        addSubview(label)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let size = label.intrinsicContentSize
        let inset = HostStyle.Settings.Space.s2
        label.frame = NSRect(x: inset, y: bounds.height - HostStyle.Settings.Space.s1 - size.height,
                             width: max(0, bounds.width - 2 * inset), height: size.height)
    }
}

final class AppListRowView: HostView {
    private static let iconSide: CGFloat = 20

    var onPoint: () -> Void = {}
    var onLeave: () -> Void = {}
    var onChoose: () -> Void = {}
    var isHighlighted = false { didSet { if isHighlighted != oldValue { showHighlight() } } }

    private let icon = NSImageView()
    private var glyph: HostIconView?
    private let title: HostLabel
    private let detail = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private var mark: HostIconView?
    private let isDestructive: Bool
    private var isPressed = false { didSet { if isDestructive { refreshLayerColors() } } }

    convenience init(app: ListedApp, row: AppListModel.Row) {
        self.init(title: app.name, detail: row.detail)
        icon.image = row.icon ?? app.icon ?? NSWorkspace.shared.icon(for: .applicationBundle)
        switch row.mark {
        case .none: break
        case .chosen: setMark(.check, color: HostStyle.accent)
        case .locked: setMark(.lock, color: HostStyle.Chrome.secondary)
        }
        setAccessibilityLabel([app.name, row.detail].compactMap { $0 }.joined(separator: ", "))
        setAccessibilitySelected(row.mark != .none)
        setAccessibilityEnabled(row.mark != .locked)
        toolTip = app.url == nil ? app.bundleID : nil
    }

    init(title: String, detail: String? = nil, glyph: LucideIcon? = nil, shortcut: String? = nil, isDestructive: Bool = false) {
        self.title = HostLabel(title, style: HostStyle.Settings.Font.body,
                               color: isDestructive ? HostStyle.Chrome.refusedText : .labelColor)
        self.isDestructive = isDestructive
        super.init()
        layer?.cornerRadius = HostStyle.Settings.Radius.xs
        for label in [self.title, self.detail] {
            label.lineLimit = 1
            label.accessibilityKind = .hidden
            addSubview(label)
        }
        self.detail.text = detail ?? shortcut ?? ""
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        addSubview(icon)
        if let glyph {
            let view = HostIconView(glyph, size: 16, color: isDestructive ? HostStyle.Chrome.refusedText : HostStyle.Chrome.label)
            addSubview(view)
            self.glyph = view
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func setMark(_ icon: LucideIcon, color: NSColor) {
        let view = HostIconView(icon, size: 12, color: color)
        addSubview(view)
        mark = view
        markColor = color
    }

    private var markColor: NSColor?

    private func showHighlight() {
        if isDestructive {
            refreshLayerColors()
            return
        }
        let onAccent = NSColor.alternateSelectedControlTextColor
        title.textColor = isHighlighted ? onAccent : .labelColor
        detail.textColor = isHighlighted ? onAccent : HostStyle.Chrome.secondary
        glyph?.color = isHighlighted ? onAccent : HostStyle.Chrome.label
        if let markColor { mark?.color = isHighlighted ? onAccent : markColor }
        refreshLayerColors()
    }

    override func updateLayerColors() {
        layer?.backgroundColor = isDestructive
            ? HostStyle.Chrome.removalFill(highlighted: isHighlighted, pressed: isPressed)?.cgColor
            : isHighlighted ? HostStyle.accent.cgColor : nil
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s2, gap = HostStyle.Settings.Space.s2
        icon.frame = NSRect(x: inset, y: (bounds.height - Self.iconSide) / 2, width: Self.iconSide, height: Self.iconSide)
        if let glyph {
            glyph.frame = NSRect(x: icon.frame.midX - glyph.size / 2, y: icon.frame.midY - glyph.size / 2,
                                 width: glyph.size, height: glyph.size)
        }
        var end = bounds.width - inset
        if let mark {
            mark.frame = NSRect(x: end - mark.size, y: (bounds.height - mark.size) / 2, width: mark.size, height: mark.size)
            end = mark.frame.minX - gap
        }
        if !detail.text.isEmpty {
            let size = detail.intrinsicContentSize
            detail.frame = NSRect(x: end - size.width, y: pixelRounded((bounds.height - size.height) / 2),
                                  width: size.width, height: size.height)
            end = detail.frame.minX - gap
        }
        let x = icon.frame.maxX + gap
        let height = title.intrinsicContentSize.height
        title.frame = NSRect(x: x, y: pixelRounded((bounds.height - height) / 2), width: max(0, end - x), height: height)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        trackPointer(.mouseMoved)
    }

    override func mouseEntered(with event: NSEvent) {
        if isDestructive { onPoint() }
    }
    override func mouseExited(with event: NSEvent) {
        isPressed = false
        onLeave()
    }
    override func mouseMoved(with event: NSEvent) { onPoint() }
    override func mouseDown(with event: NSEvent) {
        isPressed = true
        onPoint()
    }
    override func mouseDragged(with event: NSEvent) {
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
        if isDestructive { isPressed ? onPoint() : onLeave() }
    }
    override func mouseUp(with event: NSEvent) {
        isPressed = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onChoose() }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool {
        onChoose()
        return true
    }
}
