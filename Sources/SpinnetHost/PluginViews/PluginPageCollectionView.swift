import AppKit
import SpinnetCore

/// Measurements for a page’s List or Grid.
enum PageCollectionMetrics {
    /// The width a Grid's cells share at the panel's default width: its
    /// tiles' edges on the 16 lane (DESIGN.md, Host panels), each tile 4
    /// inside its cell.
    static let contentWidth = PluginViewPanelWindow.width - 2 * gridInset
    /// How far a Grid's cells sit from the panel's sides.
    static let gridInset = PluginUIStyle.textLane - PluginUIStyle.Grid.tileInset
    /// A section header: 10 above its 14-point line and 4 below.
    static let headerHeight: CGFloat = 28
    static let listRowHeight: CGFloat = 36
    static let listRowWithSubtitleHeight: CGFloat = 48

    /// The width items are laid out in: the content width less a scroll bar
    /// that takes room ("Show scroll bars: Always"), so the grid never runs
    /// under it and is never pushed sideways.
    static var itemsWidth: CGFloat {
        guard NSScroller.preferredScrollerStyle == .legacy else { return contentWidth }
        return contentWidth - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    }

    static func cellSide(columns: Int) -> CGFloat { (itemsWidth / CGFloat(columns)).rounded(.down) }

    static func rowHeight(of collection: PluginPageCollection) -> CGFloat {
        if collection.style == .grid { return cellSide(columns: collection.columns) }
        return collection.items.contains { !($0.subtitle ?? "").isEmpty } ? listRowWithSubtitleHeight : listRowHeight
    }

    /// Whether a List's rows take their own heights: every item is given,
    /// so a one-line row is 36 and a row with a subtitle 48 (the List
    /// board). A window of a longer list keeps one height for every
    /// position, since positions it does not hold have no item to measure.
    static func hasRowsOfTheirOwnHeight(_ collection: PluginPageCollection) -> Bool {
        collection.style == .list && !collection.isWindowed
    }

    /// The height of a List row showing `item`.
    static func listRowHeight(of item: PluginPageItem?) -> CGFloat {
        (item?.subtitle ?? "").isEmpty ? listRowHeight : listRowWithSubtitleHeight
    }

    /// The padding between a List's card and its rows: 2 all round
    /// (DESIGN.md, Shapes). A Grid has no card.
    static func cardInsets(of collection: PluginPageCollection) -> NSEdgeInsets {
        guard collection.style == .list else { return NSEdgeInsetsZero }
        let padding = PluginUIStyle.List.cardPadding
        return NSEdgeInsets(top: padding, left: padding, bottom: padding, right: padding)
    }

    /// The height the collection asks for: `rows` rows, a section header,
    /// and its card's padding.
    static func height(of collection: PluginPageCollection) -> CGFloat {
        let headers = collection.sections.contains { $0.title != nil } ? headerHeight : 0
        let card = cardInsets(of: collection)
        guard hasRowsOfTheirOwnHeight(collection) else {
            return CGFloat(collection.rows) * rowHeight(of: collection) + headers + card.top + card.bottom
        }
        let rows = (0..<collection.rows).reduce(CGFloat(0)) { height, position in
            height + listRowHeight(of: collection.items.indices.contains(position) ? collection.items[position] : nil)
        }
        return rows + headers + card.top + card.bottom
    }
}

/// The card a List's rows sit on, after the List board: white in Light and
/// the content region's colour in Dark, 12-point corners. A Grid has none.
final class PageCollectionCardView: PageLayoutView {
    var showsCard = false {
        didSet { if showsCard != oldValue { refreshLayerColors() } }
    }

    override init() {
        super.init()
        wantsLayer = true
        layer?.cornerRadius = PluginUIStyle.List.cardRadius
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        layer?.backgroundColor = showsCard ? PluginUIStyle.List.card.cgColor : nil
    }
}

/// Returning pages can first mount at the default width. A bounds-width
/// change must discard cached item metrics as well as their positions.
private final class PageCollectionFlowLayout: NSCollectionViewFlowLayout {
    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        collectionView?.bounds.width != newBounds.width || super.shouldInvalidateLayout(forBoundsChange: newBounds)
    }

    override func invalidationContext(forBoundsChange newBounds: NSRect) -> NSCollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forBoundsChange: newBounds)
        if collectionView?.bounds.width != newBounds.width,
           let flow = context as? NSCollectionViewFlowLayoutInvalidationContext {
            flow.invalidateFlowLayoutDelegateMetrics = true
            flow.invalidateFlowLayoutAttributes = true
        }
        return context
    }
}

/// The scroll view holding the collection view, which it lays out in the
/// width items take and keeps in step with the page model.
final class PageCollectionScrollView: NSScrollView, PageCollectionDisplay {
    let collectionView: PageNSCollectionView
    private weak var model: PluginPageModel?
    private let flowLayout = PageCollectionFlowLayout()
    private let emptyLabel = NSTextField(labelWithString: "")
    /// What the cells are laid out for, so a new answer or size re-lays
    /// them out only when it changes.
    private var laidOut: (style: PluginPageCollection.Style, columns: Int, rowHeight: CGFloat, width: CGFloat)?
    private var collection: PluginPageCollection?
    private var lastViewport: Range<Int>?
    private var reportsViewport = false

    init(model: PluginPageModel) {
        self.model = model
        collectionView = PageNSCollectionView(frame: .zero)
        super.init(frame: NSRect(x: 0, y: 0, width: PageCollectionMetrics.contentWidth, height: 200))
        hasVerticalScroller = true
        hasHorizontalScroller = false
        drawsBackground = false
        borderType = .noBorder
        focusRingType = .none
        flowLayout.minimumInteritemSpacing = 0
        flowLayout.minimumLineSpacing = 0
        flowLayout.sectionHeadersPinToVisibleBounds = true
        collectionView.collectionViewLayout = flowLayout
        collectionView.model = model
        collectionView.isSelectable = false
        collectionView.backgroundColors = [.clear]
        collectionView.focusRingType = .none
        collectionView.register(PageGridCell.self, forItemWithIdentifier: PageGridCell.identifier)
        collectionView.register(PageListCell.self, forItemWithIdentifier: PageListCell.identifier)
        collectionView.register(PageSectionHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                                withIdentifier: PageSectionHeader.identifier)
        collectionView.source.collectionView = collectionView
        collectionView.dataSource = collectionView.source
        collectionView.delegate = collectionView.source
        documentView = collectionView
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(boundsChanged(_:)),
                                               name: NSView.boundsDidChangeNotification, object: contentView)
        emptyLabel.textColor = PluginUIStyle.List.secondary
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.alignment = .center
        emptyLabel.lineBreakMode = .byWordWrapping
        emptyLabel.maximumNumberOfLines = 0
        emptyLabel.isHidden = true
        addSubview(emptyLabel)
        model.collectionDisplay = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func detach() {
        NotificationCenter.default.removeObserver(self)
        if model?.collectionDisplay === self { model?.collectionDisplay = nil }
    }

    /// The answer's collection: its style and size, and its empty text.
    func update(_ collection: PluginPageCollection) {
        if collectionView.component != collection.id {
            collectionView.component = collection.id
            model?.register(collectionView)
        }
        collectionView.setAccessibilityLabel(model?.collectionLabel)
        self.collection = collection
        // A List that fits gives its scroll bar's room back to the rows. A
        // Grid keeps it, since its cells would change size with it.
        autohidesScrollers = collection.style == .list
        relayOut()
        emptyLabel.stringValue = collection.emptyText
        updateEmpty()
    }

    /// The width items take: the clip view's, which leaves out a scroll bar
    /// that takes room, so the grid never runs under it; the default width
    /// until the view is laid out.
    private var itemsWidth: CGFloat {
        let width = contentView.bounds.width
        return width > 0 ? width : PageCollectionMetrics.itemsWidth
    }

    /// Measures the collection for the page model, which fits an adaptive
    /// Grid's columns to the width (#80), and lays the cells out for the
    /// columns, row height and width there are now.
    private func relayOut() {
        guard let collection else { return }
        let width = itemsWidth
        var columns = model?.window?.columns(fitting: Double(width)) ?? collection.columns
        var rowHeight = Self.rowHeight(of: collection, columns: columns, width: width)
        if let model, contentView.bounds.height > 0 {
            // Rows of their own height count as one-line rows, the most
            // that can be on screen.
            let shortest = PageCollectionMetrics.hasRowsOfTheirOwnHeight(collection)
                ? PageCollectionMetrics.listRowHeight : rowHeight
            model.collectionMeasured(itemsWidth: width,
                                     visibleRows: Int((contentView.bounds.height / shortest).rounded(.up)))
            columns = model.window?.columns ?? columns
            rowHeight = Self.rowHeight(of: collection, columns: columns, width: width)
        }
        guard laidOut?.style != collection.style || laidOut?.columns != columns || laidOut?.rowHeight != rowHeight
                || laidOut?.width != width else { return }
        // Only the cells' size and places change with the width: the layout
        // is redone over the cells there are, without reloading them.
        let resizedOnly = laidOut?.style == collection.style
        laidOut = (collection.style, columns, rowHeight, width)
        collectionView.style = collection.style
        if collection.style == .grid {
            let side = rowHeight
            flowLayout.itemSize = NSSize(width: side, height: side)
            // The cells fill the row from the left; what is left over stays
            // at the right instead of spreading the cells.
            flowLayout.sectionInset = NSEdgeInsets(top: 0, left: 0, bottom: 0,
                                                   right: max(width - side * CGFloat(columns), 0))
        } else {
            flowLayout.itemSize = NSSize(width: width, height: rowHeight)
            flowLayout.sectionInset = NSEdgeInsetsZero
        }
        collectionView.rowHeight = rowHeight
        if resizedOnly {
            flowLayout.invalidateLayout()
        } else {
            reloadCollection()
        }
    }

    /// A Grid's square cell side for `columns` across `width`, or a List's
    /// row height.
    private static func rowHeight(of collection: PluginPageCollection, columns: Int, width: CGFloat) -> CGFloat {
        guard collection.style == .grid else { return PageCollectionMetrics.rowHeight(of: collection) }
        return (width / CGFloat(columns)).rounded(.down)
    }

    private func updateEmpty() {
        let empty = (model?.window?.total ?? 0) == 0
        emptyLabel.isHidden = !empty
        needsLayout = true
    }

    // MARK: PageCollectionDisplay

    func reloadCollection() {
        collectionView.reloadData()
        updateEmpty()
        layoutSubtreeIfNeeded()
        reportViewport()
    }

    func selectionMoved(from: Int?, to: Int?) {
        // A row's neighbours redraw too: contiguous selected rows join.
        collectionView.redraw(positions: [from, to].compactMap { $0 }.flatMap { [$0 - 1, $0, $0 + 1] })
        collectionView.selectionChangedForAccessibility()
    }

    func selectionChanged() {
        collectionView.redrawVisible()
        collectionView.selectionChangedForAccessibility()
    }

    func focusChanged() {
        if model?.selectsMultiple == true { return collectionView.redrawVisible() }
        if let position = model?.selectedPosition { collectionView.redraw(positions: [position]) }
    }

    func scroll(to request: PluginPageModel.ScrollRequest) {
        layoutSubtreeIfNeeded()
        collectionView.layoutSubtreeIfNeeded()
        guard let position = request.position, let indexPath = collectionView.indexPath(of: position),
              let frame = flowLayout.layoutAttributesForItem(at: indexPath)?.frame else {
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
            return reportViewport()
        }
        let visible = contentView.bounds
        let header = collectionView.pinnedHeaderHeight(at: indexPath)
        var y = visible.minY
        if request.atTop {
            y = frame.minY - header
        } else if frame.minY - header < visible.minY {
            y = frame.minY - header
        } else if frame.maxY > visible.maxY {
            y = frame.maxY - visible.height
        }
        let maximum = max(collectionView.frame.height - visible.height, 0)
        y = min(max(y, 0), maximum)
        if y != visible.minY {
            contentView.scroll(to: NSPoint(x: 0, y: y))
            reflectScrolledClipView(contentView)
        }
        reportViewport()
    }

    // MARK: The viewport

    @objc private func boundsChanged(_ notification: Notification) {
        reportViewport()
    }

    override func layout() {
        super.layout()
        relayOut()
        let region = contentView.frame.insetBy(dx: 16, dy: 8)
        let width = max(0, region.width)
        emptyLabel.preferredMaxLayoutWidth = width
        let height = min(max(0, region.height), emptyLabel.intrinsicContentSize.height)
        emptyLabel.frame = NSRect(x: region.minX, y: region.midY - height / 2, width: width, height: height)
        reportViewport()
    }

    /// A header is pinned over rows once it is below its place above its
    /// section's first row.
    private func updatePinnedHeaders() {
        let kind = NSCollectionView.elementKindSectionHeader
        for path in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
            guard let header = collectionView.supplementaryView(forElementKind: kind, at: path) as? PageSectionHeader,
                  collectionView.numberOfItems(inSection: path.section) > 0,
                  let first = flowLayout.layoutAttributesForItem(at: IndexPath(item: 0, section: path.section)),
                  let place = flowLayout.layoutAttributesForSupplementaryView(ofKind: kind, at: path) else { continue }
            header.isPinnedOverRows = place.frame.maxY > first.frame.minY + 0.5
        }
    }

    /// Tells the model which positions are on screen.
    private func reportViewport() {
        updatePinnedHeaders()
        guard !reportsViewport, let model, let window = model.window else { return }
        let visible = contentView.bounds
        let positions = flowLayout.layoutAttributesForElements(in: visible)
            .filter { $0.representedElementCategory == .item }
            .compactMap { $0.indexPath.flatMap(collectionView.position(of:)) }
        guard let first = positions.min(), let last = positions.max() else { return }
        let viewport = first..<min(last + 1, window.total)
        guard viewport != lastViewport else { return }
        lastViewport = viewport
        reportsViewport = true
        defer { reportsViewport = false }
        model.viewportChanged(viewport)
    }
}

/// The collection view itself: the page's focus target for the collection,
/// which takes its keys, clicks, context menu and ⌘C, and the data source
/// that lays the window's positions out in its sections.
final class PageNSCollectionView: NSCollectionView, PluginPageFocusTarget, NSMenuItemValidation {
    var component = ""
    weak var model: PluginPageModel?
    var style = PluginPageCollection.Style.grid
    var rowHeight: CGFloat = 0
    /// Lays the window's positions out in its sections. A separate object:
    /// a collection view that is its own delegate forwards to itself
    /// forever.
    let source = PageCollectionSource()

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        model?.didFocus(component)
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        model?.viewAppeared(self)
    }

    // MARK: Positions

    var sections: [PluginCollectionWindow.Section] {
        model?.window?.sections ?? []
    }

    func position(of indexPath: IndexPath) -> Int? {
        let sections = sections
        guard sections.indices.contains(indexPath.section) else { return nil }
        return sections[indexPath.section].start + indexPath.item
    }

    func indexPath(of position: Int) -> IndexPath? {
        guard let section = sections.firstIndex(where: { $0.range.contains(position) }) else { return nil }
        return IndexPath(item: position - sections[section].start, section: section)
    }

    /// The height of a List row of its own height at `indexPath`, or nil
    /// when every row takes the collection's one height.
    func rowHeight(at indexPath: IndexPath) -> CGFloat? {
        guard let model, let collection = model.collection,
              PageCollectionMetrics.hasRowsOfTheirOwnHeight(collection),
              let position = position(of: indexPath) else { return nil }
        return PageCollectionMetrics.listRowHeight(of: model.item(at: position))
    }

    /// The height of the header pinned above the item at `indexPath`.
    func pinnedHeaderHeight(at indexPath: IndexPath) -> CGFloat {
        let sections = sections
        guard sections.indices.contains(indexPath.section), sections[indexPath.section].title != nil else { return 0 }
        return PageCollectionMetrics.headerHeight
    }

    /// Draws the cells at `positions` again, if they are on screen.
    func redraw(positions: [Int]) {
        for position in positions {
            guard let indexPath = indexPath(of: position), let cell = item(at: indexPath) as? PageCell else { continue }
            configure(cell, at: position)
        }
    }

    /// Draws every cell on screen again: a multiple collection's selection
    /// changed.
    func redrawVisible() {
        for indexPath in indexPathsForVisibleItems() {
            guard let position = position(of: indexPath), let cell = item(at: indexPath) as? PageCell else { continue }
            configure(cell, at: position)
        }
    }

    /// Tells VoiceOver which cells on screen are selected: every selected
    /// item of a multiple collection, natively as a multiple selection, and
    /// how many are selected.
    func selectionChangedForAccessibility() {
        guard let model else { return }
        setAccessibilityValue(model.selectionAccessibilityValue)
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }

    /// The selected cells on screen, which the Host draws itself rather than
    /// through the collection view's own selection.
    override func accessibilitySelectedChildren() -> [Any]? {
        guard let model else { return [] }
        return indexPathsForVisibleItems().sorted().compactMap { indexPath -> NSView? in
            guard let position = position(of: indexPath), model.isSelected(position) else { return nil }
            return item(at: indexPath)?.view
        }
    }

    func configure(_ cell: PageCell, at position: Int) {
        guard let model else { return }
        let item = model.item(at: position)
        let selected = model.isSelected(position)
        cell.show(item, isSelected: selected, isFocused: selected && model.collectionIsFocused,
                  label: item.map(model.accessibilityLabel(of:)) ?? PluginPageModel.placeholderLabel,
                  actions: item == nil ? [] : model.menu(at: position).map { entry in
                      NSAccessibilityCustomAction(name: PluginPageModel.accessibilityName(of: entry)) { [weak model] in
                          model?.choose(entry.action, at: position)
                          return true
                      }
                  })
        if let listCell = cell as? PageListCell {
            let section = sections.first { $0.range.contains(position) }
            func joined(_ neighbour: Int) -> Bool {
                selected && section?.range.contains(neighbour) == true && model.isSelected(neighbour)
            }
            listCell.joinSelection(above: joined(position - 1), below: joined(position + 1))
            let toggles = item == nil ? [] : model.menu(at: position).filter { $0.action.toggle != nil }
            let columns = model.collection?.actions.filter { $0.toggle != nil } ?? []
            listCell.showToggles(toggles, columns: columns) { [weak model] action in
                // A reused cell's control is only authority for the item and
                // action it still displays. The Plugin owns the resulting mark.
                guard model?.item(at: position)?.id == item?.id,
                      model?.menu(at: position).contains(where: { $0.action == action }) == true else { return }
                model?.chooseAlone(action, at: position)
            }
        }
    }

    // MARK: Pointer

    /// The position of the cell under the event, from the layout: a
    /// cell's own view leaves every click to the collection view.
    private func position(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        let attributes = collectionViewLayout?.layoutAttributesForElements(in: NSRect(x: point.x, y: point.y, width: 1, height: 1))
        return attributes?.first { $0.representedElementCategory == .item && $0.frame.contains(point) }?
            .indexPath.flatMap(position(of:))
    }

    override func mouseDown(with event: NSEvent) {
        guard let model else { return }
        window?.makeFirstResponder(self)
        guard let position = position(at: event) else { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.clickCount >= 2 {
            model.doubleClick(at: position)
        } else {
            model.click(at: position, modifier: flags.contains(.command) ? .command : flags.contains(.shift) ? .shift : .none)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let position = position(at: event) { model?.rightClick(at: position) }
        super.rightMouseDown(with: event)
    }

    /// The item's context menu: its item actions, the default first. A
    /// toggle, checked when the item carries its mark, stands apart from
    /// what does something.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let model, let position = position(at: event) else { return nil }
        let entries = model.contextMenu(at: position)
        guard !entries.isEmpty else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, entry) in entries.enumerated() {
            if index > 0, (entry.action.toggle == nil) != (entries[index - 1].action.toggle == nil) { menu.addItem(.separator()) }
            let item = NSMenuItem(title: entry.title, action: #selector(chooseMenuEntry(_:)), keyEquivalent: "")
            if let icon = entry.action.icon { PageIconImageView.show(icon, on: item) }
            item.target = self
            item.isEnabled = entry.isEnabled
            item.state = entry.isChecked ? .on : .off
            item.representedObject = PageMenuChoice(action: entry.action, position: position)
            menu.addItem(item)
        }
        return menu
    }

    @objc private func chooseMenuEntry(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? PageMenuChoice else { return }
        model?.choose(choice.action, at: choice.position)
    }

    // MARK: Keys

    /// Arrows, Page and Home/End move the selection, Return performs the
    /// default item action, Tab moves between the page's fields, Escape
    /// closes, and a typed key goes to the search field when that is safe.
    override func keyDown(with event: NSEvent) {
        guard let model else { return super.keyDown(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let move: PluginPageCollection.Move?
        switch event.keyCode {
        case 126: move = .up
        case 125: move = .down
        case 123: move = .left
        case 124: move = .right
        case 116: move = .pageUp
        case 121: move = .pageDown
        case 115: move = .home
        case 119: move = .end
        default: move = nil
        }
        if let move, flags.isDisjoint(with: [.command, .control, .option]) {
            // Shift extends a multiple collection's selection.
            if flags.contains(.shift) { model.extendSelection(move) } else { model.moveSelection(move) }
            return
        }
        switch event.keyCode {
        case 36, 76:
            model.returnPressedInCollection()
            return
        case 48:
            model.moveFocus(from: component, forward: !flags.contains(.shift))
            return
        case 53:
            model.close()
            return
        default:
            break
        }
        if flags.isDisjoint(with: [.command, .control]), let characters = event.characters, !characters.isEmpty,
           characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 }) {
            // A typed key goes to the search field, which takes it as if
            // typed there; with an input method selected it is ignored
            // (C3), and so is a dead key, which types no character yet.
            if let field = model.fieldForTypedKey().flatMap({ model.focusTarget($0) }), let window {
                PluginPageModel.focus(field)
                // The field's editor now has the keyboard and takes the key
                // through its own input handling.
                if window.firstResponder !== self { window.sendEvent(event) }
            }
            return
        }
        super.keyDown(with: event)
    }

    @objc func copy(_ sender: Any?) {
        guard model?.copySelection() == true else { return NSSound.beep() }
    }

    /// ⌘A: a multiple collection selects every item.
    override func selectAll(_ sender: Any?) {
        guard model?.selectAll() == true else { return NSSound.beep() }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(selectAll(_:)) { return model?.selectsMultiple == true }
        guard menuItem.action == #selector(copy(_:)) else { return true }
        return model?.collection?.copyAction != nil
    }
}

/// The collection view's data source and layout delegate: the window's
/// positions in its sections, a cell for each, and the section headers.
final class PageCollectionSource: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    weak var collectionView: PageNSCollectionView?

    private var sections: [PluginCollectionWindow.Section] { collectionView?.sections ?? [] }

    // MARK: NSCollectionViewDataSource

    func numberOfSections(in collectionView: NSCollectionView) -> Int { max(sections.count, 1) }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        let sections = sections
        return sections.indices.contains(section) ? sections[section].count : 0
    }

    func collectionView(_ collectionView: NSCollectionView,
                        itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        guard let view = self.collectionView else { return NSCollectionViewItem() }
        let identifier = view.style == .grid ? PageGridCell.identifier : PageListCell.identifier
        let cell = collectionView.makeItem(withIdentifier: identifier, for: indexPath)
        if let cell = cell as? PageCell, let position = view.position(of: indexPath) { view.configure(cell, at: position) }
        return cell
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        let header = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: PageSectionHeader.identifier, for: indexPath)
        let sections = sections
        if let header = header as? PageSectionHeader, sections.indices.contains(indexPath.section) {
            header.show(sections[indexPath.section].title)
        }
        return header
    }

    // MARK: NSCollectionViewDelegateFlowLayout

    func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> NSSize {
        guard let flow = collectionViewLayout as? NSCollectionViewFlowLayout else { return .zero }
        // Native layout may query sizes before the parent finishes relayout;
        // a List always fills its actual clip viewport, including on return.
        if let view = collectionView as? PageNSCollectionView, view.style == .list,
           let width = view.enclosingScrollView?.contentView.bounds.width, width > 0 {
            return NSSize(width: width, height: view.rowHeight(at: indexPath) ?? flow.itemSize.height)
        }
        return flow.itemSize
    }

    func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> NSSize {
        let sections = sections
        guard sections.indices.contains(section), sections[section].title != nil else { return .zero }
        return NSSize(width: PageCollectionMetrics.itemsWidth, height: PageCollectionMetrics.headerHeight)
    }
}

private final class PageMenuChoice: NSObject {
    let action: PluginPageItemAction
    let position: Int

    init(action: PluginPageItemAction, position: Int) {
        self.action = action
        self.position = position
    }
}

// MARK: - Cells

/// A reusable cell: an item, or a placeholder for a position whose item the
/// Host does not hold yet.
class PageCell: NSCollectionViewItem {
    let background = PageCellBackground()

    override func loadView() {
        let root = PageCellView()
        background.wantsLayer = true
        background.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(background)
        view = root
    }

    func show(_ item: PluginPageItem?, isSelected: Bool, isFocused: Bool, label: String,
              actions: [NSAccessibilityCustomAction]) {
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel(label)
        view.setAccessibilitySelected(isSelected)
        view.setAccessibilityCustomActions(actions)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        view.toolTip = nil
    }
}

/// Text in a cell, which leaves the pointer to the cell.
final class PageCellLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The selection's colour behind a cell, which leaves the pointer to it.
final class PageCellBackground: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A cell's view, which shows its tooltip and leaves every click and its
/// context menu to the collection view.
final class PageCellView: NSView {
    /// Redraws the cell's layer colours for a new appearance.
    var onAppearanceChange: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }

    private var collectionView: PageNSCollectionView? {
        var view = superview
        while let current = view, !(current is PageNSCollectionView) { view = current.superview }
        return view as? PageNSCollectionView
    }

    override func mouseDown(with event: NSEvent) { collectionView?.mouseDown(with: event) }
    override func rightMouseDown(with event: NSEvent) { collectionView?.rightMouseDown(with: event) }
    override func menu(for event: NSEvent) -> NSMenu? { collectionView?.menu(for: event) }
}

/// A grid cell displaying the item's symbol, icon or title, after the Grid
/// board: a 10-point rounded tile with a 6-point gap (4 when the cells are
/// small), a 2-point accent ring and 16% tint when selected, and a small
/// filled star when the item carries a mark.
final class PageGridCell: PageCell {
    static let identifier = NSUserInterfaceItemIdentifier("PageGridCell") // Not localized: a cell identifier
    /// Cells narrower than this sit 4 points apart instead of 6.
    static let smallCellSide: CGFloat = 40
    private let label = PageCellLabel(labelWithString: "")
    private let icon = PageIconImageView()
    let markStar = NSImageView()
    private var insets: [NSLayoutConstraint] = []
    private var shown: (item: PluginPageItem?, selected: Bool, focused: Bool) = (nil, false, false)

    /// Half the gap between two cells: each cell's tile is inset by it.
    static func tileInset(side: CGFloat) -> CGFloat {
        side < smallCellSide ? PluginUIStyle.Grid.smallTileInset : PluginUIStyle.Grid.tileInset
    }

    override func loadView() {
        super.loadView()
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        icon.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(icon)
        markStar.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .bold))
        markStar.contentTintColor = PluginUIStyle.Grid.mark
        markStar.translatesAutoresizingMaskIntoConstraints = false
        markStar.isHidden = true
        markStar.setAccessibilityElement(false)
        view.addSubview(markStar)
        background.layer?.cornerRadius = PluginUIStyle.Grid.cellRadius
        background.layer?.cornerCurve = .continuous
        insets = [
            background.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: PluginUIStyle.Grid.tileInset),
            background.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -PluginUIStyle.Grid.tileInset),
            background.topAnchor.constraint(equalTo: view.topAnchor, constant: PluginUIStyle.Grid.tileInset),
            background.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -PluginUIStyle.Grid.tileInset)
        ]
        NSLayoutConstraint.activate(insets + [
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: background.widthAnchor, constant: -4),
            icon.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            icon.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.42),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            markStar.topAnchor.constraint(equalTo: background.topAnchor, constant: HostStyle.Settings.Space.s1),
            markStar.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -HostStyle.Settings.Space.s1),
            markStar.widthAnchor.constraint(equalToConstant: 10),
            markStar.heightAnchor.constraint(equalToConstant: 10)
        ])
        (view as? PageCellView)?.onAppearanceChange = { [weak self] in self?.applyColours() }
    }

    override func show(_ item: PluginPageItem?, isSelected: Bool, isFocused: Bool, label text: String,
                       actions: [NSAccessibilityCustomAction]) {
        super.show(item, isSelected: isSelected, isFocused: isFocused, label: text, actions: actions)
        shown = (item, isSelected, isFocused)
        let side = view.bounds.width > 0 ? view.bounds.width : 48
        let inset = Self.tileInset(side: side)
        for (index, constraint) in insets.enumerated() { constraint.constant = index % 2 == 0 ? inset : -inset }
        markStar.isHidden = item?.marks.isEmpty ?? true
        if let item {
            let isSymbol = item.symbol != nil
            label.stringValue = item.symbol ?? item.title
            label.font = isSymbol ? .systemFont(ofSize: (side * 0.56).rounded()) : .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.maximumNumberOfLines = isSymbol ? 1 : 2
            view.toolTip = item.title
        } else {
            label.stringValue = ""
            view.toolTip = nil
        }
        applyColours()
    }

    /// The tile, ring and icon colours, resolved for the cell's appearance.
    private func applyColours() {
        let (item, isSelected, isFocused) = shown
        let side = view.bounds.width > 0 ? view.bounds.width : 48
        let iconSide = (side * 0.42).rounded()
        let tint = isSelected && isFocused ? HostStyle.accent : PluginUIStyle.List.icon
        let appIcon: PluginPageIconSource?
        if case .app? = item?.icon { appIcon = item?.icon } else { appIcon = nil }
        icon.show(appIcon, side: iconSide, tint: tint, symbolConfiguration: .init(pointSize: iconSide, weight: .regular))
        label.isHidden = appIcon != nil
        label.textColor = PluginUIStyle.List.title
        if let item, item.symbol == nil, case .symbol(let name)? = item.icon,
           let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: iconSide, weight: .regular)) {
            let attachment = NSTextAttachment()
            attachment.image = image
            let glyph = NSMutableAttributedString(attachment: attachment)
            glyph.addAttribute(.foregroundColor, value: tint, range: NSRange(location: 0, length: glyph.length))
            label.attributedStringValue = glyph
            label.maximumNumberOfLines = 1
        }
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = view.effectiveAppearance.isDark
            let layer = background.layer
            // A selected cell: a 2-point accent ring inside it and a 16%
            // tint (#140); grey while the grid is not focused.
            layer?.borderWidth = isSelected ? 2 : 0
            layer?.borderColor = (isFocused ? HostStyle.accent : NSColor.secondaryLabelColor.withAlphaComponent(0.4)).cgColor
            if isSelected {
                layer?.backgroundColor = PluginUIStyle.List.selection(focused: isFocused, dark: dark).cgColor
            } else {
                layer?.backgroundColor = (item == nil ? PluginUIStyle.List.placeholder : PluginUIStyle.Grid.tile).cgColor
            }
            markStar.contentTintColor = PluginUIStyle.Grid.mark
        }
    }
}

/// An Item Mark's checkbox, drawn as the List board draws it: a 16-point
/// square with 5-point corners, filled with the accent and a bold check when
/// the item carries the mark. It keeps a checkbox's state and role, but
/// restores the displayed value until the Plugin answers, including when it
/// refuses the change. The control never performs the row's default.
final class PageItemToggleButton: NSButton {
    private let displayedState: NSControl.StateValue
    private let choose: () -> Void

    init(entry: PluginPageModel.MenuEntry, choose: @escaping () -> Void) {
        displayedState = entry.isChecked ? .on : .off
        self.choose = choose
        super.init(frame: .zero)
        setButtonType(.switch)
        title = ""
        isBordered = false
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PageListCell.toggleSide),
            heightAnchor.constraint(equalToConstant: PageListCell.toggleSide)
        ])
        state = displayedState
        toolTip = entry.title
        setAccessibilityLabel(entry.title)
        target = self
        action = #selector(chosen(_:))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: PageListCell.toggleSide, height: PageListCell.toggleSide) }

    @objc private func chosen(_ sender: NSButton) {
        state = displayedState
        choose()
    }

    override func draw(_ dirtyRect: NSRect) {
        let side = PluginUIStyle.List.markSide
        let box = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let checked = state == .on
        (checked ? HostStyle.accent : PluginUIStyle.List.markFill).setFill()
        NSBezierPath(roundedRect: box, xRadius: PluginUIStyle.List.markRadius, yRadius: PluginUIStyle.List.markRadius).fill()
        guard checked else { return }
        // Phosphor's bold check at 11 points: a 1.8-point stroke, round ends.
        let check = NSBezierPath()
        let flip: (CGFloat) -> CGFloat = { [isFlipped] y in isFlipped ? box.minY + y : box.maxY - y }
        check.move(to: NSPoint(x: box.minX + 4.2, y: flip(8.3)))
        check.line(to: NSPoint(x: box.minX + 6.9, y: flip(11)))
        check.line(to: NSPoint(x: box.minX + 11.8, y: flip(5.4)))
        check.lineWidth = 1.8
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        PluginUIStyle.List.markCheck.setStroke()
        check.stroke()
    }
}

/// A placeholder row for a position the Host does not hold yet: an 18-point
/// square and two bars, as on the List board.
final class PageListPlaceholderView: NSView {
    private let square = CALayer()
    private let bar = CALayer()
    private let trailing = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for part in [square, bar, trailing] {
            part.cornerRadius = 5
            layer?.addSublayer(part)
        }
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let padding = PluginUIStyle.List.rowPadding, side = PluginUIStyle.List.iconSide
        let midY = bounds.midY
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        square.frame = NSRect(x: padding, y: midY - side / 2, width: side, height: side)
        let textX = padding + side + PluginUIStyle.List.rowGap
        let trailingWidth: CGFloat = 36
        let textWidth = max(0, bounds.width - textX - padding - trailingWidth - PluginUIStyle.List.rowGap)
        bar.frame = NSRect(x: textX, y: midY - 4.5, width: (textWidth * 0.6).rounded(), height: 9)
        trailing.frame = NSRect(x: bounds.width - padding - trailingWidth, y: midY - 4.5, width: trailingWidth, height: 9)
        CATransaction.commit()
        updateLayer()
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            square.backgroundColor = PluginUIStyle.List.placeholder.cgColor
            bar.backgroundColor = PluginUIStyle.List.skeleton.cgColor
            trailing.backgroundColor = PluginUIStyle.List.skeleton.cgColor
        }
    }
}

/// A list row after the List board: leading marks, an 18-point icon or
/// symbol, title and subtitle, and a trailing accessory, 10 points in from
/// either side with 10 between them.
final class PageListCell: PageCell {
    static let identifier = NSUserInterfaceItemIdentifier("PageListCell") // Not localized: a cell identifier
    static let toggleSide: CGFloat = PluginUIStyle.List.markSide
    private static let iconSide = PluginUIStyle.List.iconSide
    private let symbol = PageCellLabel(labelWithString: "")
    private let icon = PageIconImageView()
    private let titleField = PageCellLabel(labelWithString: "")
    private let subtitle = PageCellLabel(labelWithString: "")
    private let accessory = PageCellLabel(labelWithString: "")
    private let toggles = NSStackView()
    private let row = NSStackView()
    let placeholder = PageListPlaceholderView()
    private var toggleWidth: NSLayoutConstraint!
    private var shown: (item: PluginPageItem?, selected: Bool, focused: Bool) = (nil, false, false)
    /// Whether the rows above and below are selected too: contiguous
    /// selected rows join into one shape, rounded only at its ends.
    private(set) var joins: (above: Bool, below: Bool) = (false, false)

    override func loadView() {
        super.loadView()
        background.layer?.cornerRadius = PluginUIStyle.List.rowRadius
        background.layer?.cornerCurve = .continuous
        titleField.font = .systemFont(ofSize: 13)
        subtitle.font = .systemFont(ofSize: 12)
        accessory.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        symbol.font = .systemFont(ofSize: 15)
        symbol.alignment = .center
        for field in [titleField, subtitle] {
            field.lineBreakMode = .byTruncatingTail
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        accessory.setContentHuggingPriority(.required, for: .horizontal)
        let text = NSStackView(views: [titleField, subtitle])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 0
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        toggles.orientation = .horizontal
        toggles.spacing = PluginUIStyle.List.markGap
        toggles.setContentHuggingPriority(.required, for: .horizontal)
        toggleWidth = toggles.widthAnchor.constraint(equalToConstant: 0)
        toggleWidth.isActive = true
        for view in [toggles, symbol, icon, text, accessory] as [NSView] { row.addArrangedSubview(view) }
        row.orientation = .horizontal
        row.distribution = .fill
        row.spacing = PluginUIStyle.List.rowGap
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        placeholder.isHidden = true
        view.addSubview(placeholder)
        let padding = PluginUIStyle.List.rowPadding
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            background.topAnchor.constraint(equalTo: view.topAnchor),
            background.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            placeholder.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            placeholder.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            placeholder.topAnchor.constraint(equalTo: view.topAnchor),
            placeholder.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: padding),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -padding),
            row.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            symbol.widthAnchor.constraint(equalToConstant: Self.iconSide),
            icon.widthAnchor.constraint(equalToConstant: Self.iconSide),
            icon.heightAnchor.constraint(equalToConstant: Self.iconSide)
        ])
        (view as? PageCellView)?.onAppearanceChange = { [weak self] in self?.applyColours() }
    }

    func showToggles(_ entries: [PluginPageModel.MenuEntry], columns: [PluginPageItemAction],
                     choose: @escaping (PluginPageItemAction) -> Void) {
        for control in toggles.arrangedSubviews {
            toggles.removeArrangedSubview(control)
            control.removeFromSuperview()
        }
        for column in columns {
            if let entry = entries.first(where: { $0.action.id == column.id }) {
                toggles.addArrangedSubview(PageItemToggleButton(entry: entry) { choose(entry.action) })
            } else {
                // Items that cannot toggle still occupy the same column as
                // their neighbours. A blank slot is neither a disabled action
                // nor an accessibility control.
                let spacer = NSView()
                spacer.setAccessibilityElement(false)
                toggles.addArrangedSubview(spacer)
                spacer.widthAnchor.constraint(equalToConstant: Self.toggleSide).isActive = true
                spacer.heightAnchor.constraint(equalToConstant: Self.toggleSide).isActive = true
            }
        }
        toggleWidth.constant = CGFloat(columns.count) * Self.toggleSide + CGFloat(max(0, columns.count - 1)) * toggles.spacing
        toggles.isHidden = columns.isEmpty
        view.setAccessibilityRole(entries.isEmpty ? .button : .group)
        view.setAccessibilityChildren(entries.isEmpty ? nil : toggles.arrangedSubviews.filter { $0 is NSButton })
    }

    /// Joins a selected row to selected neighbours, rounding only the
    /// shape's outer corners.
    func joinSelection(above: Bool, below: Bool) {
        joins = (above, below)
        var corners: CACornerMask = []
        // The cell's layer is not flipped: min Y is the bottom edge.
        if !above { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
        if !below { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
        background.layer?.maskedCorners = corners
        background.layer?.cornerRadius = corners.isEmpty ? 0 : PluginUIStyle.List.rowRadius
    }

    override func show(_ item: PluginPageItem?, isSelected: Bool, isFocused: Bool, label text: String,
                       actions: [NSAccessibilityCustomAction]) {
        super.show(item, isSelected: isSelected, isFocused: isFocused, label: text, actions: actions)
        shown = (item, isSelected, isFocused)
        placeholder.isHidden = item != nil
        row.isHidden = item == nil
        symbol.stringValue = item?.symbol ?? ""
        symbol.isHidden = item?.symbol == nil
        titleField.stringValue = item?.title ?? ""
        subtitle.stringValue = item?.subtitle ?? ""
        subtitle.isHidden = (item?.subtitle ?? "").isEmpty
        accessory.stringValue = item?.accessory ?? ""
        accessory.isHidden = (item?.accessory ?? "").isEmpty
        applyColours()
    }

    /// The text, icon and selection colours, resolved for the cell's
    /// appearance.
    private func applyColours() {
        let (item, isSelected, isFocused) = shown
        let style = PluginUIStyle.List.self
        let iconTint = isSelected && isFocused ? HostStyle.accent : style.icon
        icon.show(item?.icon, side: Self.iconSide, tint: iconTint,
                  symbolConfiguration: .init(pointSize: 15, weight: .regular))
        icon.isHidden = item?.icon == nil
        titleField.textColor = style.title
        symbol.textColor = style.title
        subtitle.textColor = style.secondary
        accessory.textColor = style.accessory
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            background.layer?.backgroundColor = isSelected
                ? style.selection(focused: isFocused, dark: view.effectiveAppearance.isDark).cgColor : nil
        }
    }
}

/// A section's title, pinned while its items scroll: 11-point semibold
/// capitals tracked 0.06 em. It lets the list's card show until rows scroll
/// under it, and is opaque only then.
final class PageSectionHeader: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("PageSectionHeader") // Not localized: a cell identifier
    let label = NSTextField(labelWithString: "")
    private var title: String?
    var isPinnedOverRows = false {
        didSet { if isPinnedOverRows != oldValue { needsDisplay = true } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: PluginUIStyle.List.rowPadding),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -PluginUIStyle.List.rowPadding),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ title: String?) {
        self.title = title
        applyText()
        setAccessibilityLabel(title)
        // VoiceOver reads a section title as a heading.
        setAccessibilityRoleDescription(title == nil ? nil : "heading")
    }

    private func applyText() {
        label.attributedStringValue = NSAttributedString(string: (title ?? "").localizedUppercase, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .kern: PluginUIStyle.List.headerTracking,
            .foregroundColor: PluginUIStyle.List.header
        ])
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = isPinnedOverRows ? PluginUIStyle.List.pinnedHeader.cgColor : nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
