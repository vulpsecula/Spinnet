import AppKit
import Carbon
import SpinnetCore

final class ClipboardHistoryListView: HostView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private final class Row: NSObject {
        let copy: ClipboardHistoryCopy?
        var hasPreview: Bool
        private var measurement: (width: CGFloat, locale: Locale, hasPreview: Bool, height: CGFloat)?

        init(_ copy: ClipboardHistoryCopy?) {
            self.copy = copy
            hasPreview = copy.flatMap { ClipboardHistoryCopyPresentation(copy: $0).primary?.imagePreview?.thumbnail }
                .flatMap(NSImage.init(data:)) != nil
        }

        @MainActor
        func height(for width: CGFloat) -> CGFloat {
            guard let copy else { return 36 }
            let locale = HostLocalization.locale
            if let measurement, measurement.width == width, measurement.locale == locale, measurement.hasPreview == hasPreview {
                return measurement.height
            }
            let height = ClipboardHistoryCopyCellView.height(for: copy, width: width, hasPreview: hasPreview)
            measurement = (width, locale, hasPreview, height)
            return height
        }
    }

    private let scroll = NSScrollView()
    let table = ClipboardHistoryTable()
    private let noMatches = ClipboardHistoryControls.label(localized("No entries match."))
    private var rows: [Row] = []
    private var copies: [ClipboardHistoryCopy] = []
    private var selected = Set<UUID>()
    private var includesSpinner = false
    private var selecting = false
    private var width: CGFloat = 560
    private var minute = ClipboardHistoryListView.startOfMinute(Date())
    private var ageTimer: Timer?
    private var paginationScheduled = false
    private var mayLoadMore = false
    var onSelectionChange: (Set<UUID>) -> Void = { _ in }
    var onPaste: () -> Void = {}
    var onToggle: () -> Bool = { false }
    var onPin: (Set<UUID>) -> Void = { _ in }
    var onDelete: () -> Bool = { false }
    var onStep: (Int) -> Bool = { _ in false }
    var onOpen: (ClipboardHistoryCopy) -> Void = { _ in }
    var onMenu: (Set<UUID>) -> NSMenu? = { _ in nil }
    var onLoadMore: () -> Void = {}
    var loadPreview: ((UUID) async -> NSImage?)?

    override init() {
        super.init()
        table.style = .inset
        table.rowSizeStyle = .custom
        table.rowHeight = 24
        table.intercellSpacing = NSSize(width: 17, height: 2)
        table.gridStyleMask = []
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.usesAlternatingRowBackgroundColors = false
        table.allowsMultipleSelection = true
        table.headerView = nil
        table.indentationPerLevel = 0
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ListColumn")) // Not localized: a table column identifier
        column.isEditable = false
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.outlineTableColumn = column
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClick(_:))
        table.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        table.onMenu = { [weak self] row in self?.menu(for: row) }

        scroll.borderType = .noBorder
        scroll.contentInsets = NSEdgeInsets()
        scroll.automaticallyAdjustsContentInsets = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = table
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(visibleRowsChanged),
                                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        addSubview(scroll)
        addSubview(noMatches)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            updateAges()
            checkPagination()
        } else {
            ageTimer?.invalidate()
            ageTimer = nil
        }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        let newWidth = scroll.contentSize.width
        if newWidth > 0, newWidth != width {
            width = newWidth
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: rows.indices))
        }
        let size = noMatches.intrinsicContentSize
        ClipboardHistoryControls.place(noMatches, x: (bounds.width - size.width) / 2, centerY: bounds.height / 2)
        checkPagination()
    }

    func update(copies: [ClipboardHistoryCopy], selection: Set<UUID>, loadingMore: Bool, mayLoadMore: Bool) {
        self.mayLoadMore = mayLoadMore
        selecting = true
        defer { selecting = false }
        if self.copies != copies || includesSpinner != loadingMore {
            let old = Dictionary(uniqueKeysWithValues: rows.compactMap { row in row.copy.map { ($0.id, row) } })
            self.copies = copies
            includesSpinner = loadingMore
            rows = copies.map { copy in
                if let row = old[copy.id], row.copy == copy { return row }
                return Row(copy)
            }
            if loadingMore { rows.append(Row(nil)) }
            table.reloadData()
        }
        selected = selection
        let indexes = IndexSet(rows.indices.filter { rows[$0].copy.map { selection.contains($0.id) } == true })
        if table.selectedRowIndexes != indexes { table.selectRowIndexes(indexes, byExtendingSelection: false) }
        refreshSelectionAppearance()
        noMatches.isHidden = !copies.isEmpty || loadingMore
        checkPagination()
    }

    func scrollToCopy(_ id: UUID) {
        if let index = copies.firstIndex(where: { $0.id == id }) { table.scrollRowToVisible(index) }
    }

    @objc private func doubleClick(_ sender: NSTableView) {
        guard copies.indices.contains(sender.clickedRow) else { return }
        onPaste()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        switch (Int(event.keyCode), modifiers) {
        case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []): onPaste(); return true
        case (kVK_Space, []): return onToggle()
        case (kVK_ANSI_P, .command) where !selected.isEmpty:
            if !event.isARepeat { onPin(selected) }
            return true
        case (kVK_LeftArrow, []): return onStep(-1)
        case (kVK_RightArrow, []): return onStep(1)
        case (kVK_Delete, .command): return onDelete()
        case (kVK_Delete, []), (kVK_ForwardDelete, []): return true
        default: return false
        }
    }

    private func menu(for index: Int) -> NSMenu? {
        guard copies.indices.contains(index) else { return nil }
        let id = copies[index].id
        return onMenu(selected.contains(id) ? selected : [id])
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !selecting else { return }
        selected = Set(table.selectedRowIndexes.compactMap { copies.indices.contains($0) ? copies[$0].id : nil })
        refreshSelectionAppearance()
        onSelectionChange(selected)
    }

    private func refreshSelectionAppearance() {
        table.enumerateAvailableRowViews { view, index in self.updateDecorations(for: view, at: index) }
    }

    private func updateDecorations(for view: NSTableRowView, at index: Int) {
        guard let rowView = view as? ClipboardHistoryListRowView else { return }
        let currentSelected = isSelected(at: index)
        (view.view(atColumn: 0) as? ClipboardHistoryCopyCellView)?.updateSelection(currentSelected)
        rowView.updateSelection(joinsPrevious: currentSelected && isSelected(at: index - 1),
                                joinsNext: currentSelected && isSelected(at: index + 1))
    }

    private func isSelected(at row: Int) -> Bool {
        copies.indices.contains(row) && selected.contains(copies[row].id)
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil ? rows.count : 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { rows[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { false }
    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { (item as? Row)?.copy != nil }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        (item as? Row)?.height(for: width - 32) ?? 36
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let row = item as? Row else { return nil }
        guard let copy = row.copy else { return ClipboardHistoryPagingCell() }
        let identifier = NSUserInterfaceItemIdentifier("ClipboardHistoryCopy") // Not localized: a table cell reuse identifier
        let cell = table.makeView(withIdentifier: identifier, owner: self) as? ClipboardHistoryCopyCellView
            ?? ClipboardHistoryCopyCellView()
        cell.identifier = identifier
        cell.configure(copy: copy, selected: selected.contains(copy.id), minute: minute,
                       open: ClipboardHistoryDetail.opens(copy) ? { [weak self] in self?.onOpen(copy) } : nil,
                       pin: { [weak self, id = copy.id] in self?.onPin([id]) },
                       loadPreview: loadPreview) { [weak self, weak row] in
            guard let self, let row, !row.hasPreview else { return }
            row.hasPreview = true
            let index = self.table.row(forItem: row)
            if index >= 0 { self.table.noteHeightOfRows(withIndexesChanged: IndexSet(integer: index)) }
        }
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        ClipboardHistoryListRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int) {
        updateDecorations(for: rowView, at: row)
    }

    @objc private func visibleRowsChanged() { checkPagination() }

    private func checkPagination() {
        guard mayLoadMore, !paginationScheduled, window != nil, !rows.isEmpty, scroll.contentSize.height > 0,
              table.rect(ofRow: rows.count - 1).maxY <= scroll.documentVisibleRect.maxY else { return }
        paginationScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.paginationScheduled = false
            if self.mayLoadMore, self.window != nil { self.onLoadMore() }
        }
    }

    private static func startOfMinute(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date
    }

    private func updateAges() {
        ageTimer?.invalidate()
        minute = Self.startOfMinute(Date())
        table.enumerateAvailableRowViews { view, _ in
            (view.view(atColumn: 0) as? ClipboardHistoryCopyCellView)?.updateAge(self.minute)
        }
        let timer = Timer(fire: minute.addingTimeInterval(60), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateAges() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ageTimer = timer
    }
}

final class ClipboardHistoryTable: NSOutlineView {
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onMenu: (Int) -> NSMenu? = { _ in nil }

    override func keyDown(with event: NSEvent) {
        if !onKey(event) { super.keyDown(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        let feedback = row < 0 ? nil : rowView(atRow: row, makeIfNecessary: false)?.pointerFeedback
        if let feedback { feedback.hold { super.mouseDown(with: event) } } else { super.mouseDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu(row(at: convert(event.locationInWindow, from: nil)))
    }
}

private final class ClipboardHistoryListRowView: NSTableRowView {
    private var joinsTop = false
    private var joinsBottom = false

    init() {
        super.init(frame: .zero)
        answerPointer(.row(radius: HostStyle.Settings.Radius.lg, inset: NSSize(width: HostStyle.panelSurfaceInset, height: 0)))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updateSelection(joinsPrevious: Bool, joinsNext: Bool) {
        guard joinsTop != joinsPrevious || joinsBottom != joinsNext else { return }
        joinsTop = joinsPrevious
        joinsBottom = joinsNext
        needsDisplay = true
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        let radius = HostStyle.Settings.Radius.lg
        var rect = bounds.insetBy(dx: HostStyle.panelSurfaceInset, dy: 0)
        let extendsAtMinY = isFlipped ? joinsTop : joinsBottom
        let extendsAtMaxY = isFlipped ? joinsBottom : joinsTop
        if extendsAtMinY { rect.origin.y -= radius; rect.size.height += radius }
        if extendsAtMaxY { rect.size.height += radius }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        let color = HostStyle.faded(HostStyle.accent, 0.15)
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

}

private final class ClipboardHistoryPagingCell: NSTableCellView {
    private let spinner = ClipboardHistoryControls.smallProgress()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(spinner)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        spinner.frame = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
    }
}
