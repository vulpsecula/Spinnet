import AppKit
import SpinnetCore

struct MenuItemIconChoice {
    let name: String
    let icon: MenuItemOwnIcon
    let picture: Picture

    enum Picture {
        case lucide(LucideIcon)
        case glyph(SymbolGlyphs.Glyph)
        case symbol
        /// Its glyph is still being drawn.
        case pending
    }
}

struct MenuItemIconSection {
    let title: String
    let choices: [MenuItemIconChoice]
}

/// Thousands of icons in eight columns. Only the cells on view exist.
final class MenuItemIconGrid: HostScrollView {
    static let columns = 8
    private let collection = IconCollectionView()
    private let arrangement = IconGridLayout()
    private(set) var sections: [MenuItemIconSection] = []
    private(set) var selected: MenuItemOwnIcon?
    private(set) var color: MenuItemIconColor?
    var onSelect: (MenuItemOwnIcon) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        installHostScroller()
        collection.collectionViewLayout = arrangement
        collection.backgroundColors = [.clear]
        collection.register(IconCell.self, forItemWithIdentifier: IconCell.identifier)
        collection.register(IconGridHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                            withIdentifier: IconGridHeader.identifier)
        collection.dataSource = self
        collection.grid = self
        collection.setAccessibilityLabel(localized("Icons"))
        documentView = collection
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var fadeLength: CGFloat { 28 }
    var focusTarget: NSView { collection }

    func show(_ sections: [MenuItemIconSection], selected: MenuItemOwnIcon?, color: MenuItemIconColor?) {
        self.sections = sections
        self.selected = selected
        self.color = color
        arrangement.scale = hostEnvironment.textScale
        arrangement.counts = sections.map(\.choices.count)
        collection.cursor = nil
        collection.reloadData()
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }

    /// The same icons, now with their pictures.
    func replacePictures(_ sections: [MenuItemIconSection]) {
        self.sections = sections
        refreshCells()
    }

    func mark(selected: MenuItemOwnIcon?, color: MenuItemIconColor?) {
        self.selected = selected
        self.color = color
        refreshCells()
    }

    /// Waits for the grid to have its size.
    func revealSelected() {
        revealsSelected = true
        needsLayout = true
    }

    private var revealsSelected = false

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        iconHint?.hide()
    }

    override func layout() {
        super.layout()
        guard revealsSelected, contentSize.height > 0 else { return }
        revealsSelected = false
        guard let path = path(of: selected) else { return }
        collection.layoutSubtreeIfNeeded()
        reveal(arrangement.frame(at: path), of: collection)
    }

    fileprivate func path(of icon: MenuItemOwnIcon?) -> IndexPath? {
        guard let icon else { return nil }
        for (index, section) in sections.enumerated() {
            if let item = section.choices.firstIndex(where: { $0.icon == icon }) { return IndexPath(item: item, section: index) }
        }
        return nil
    }

    fileprivate func refreshCells() {
        for path in collection.indexPathsForVisibleItems() {
            (collection.item(at: path) as? IconCell).map { configure($0, at: path) }
        }
    }

    private func configure(_ cell: IconCell, at path: IndexPath) {
        let choice = sections[path.section].choices[path.item]
        cell.button.show(choice, color: color.map { HostStyle.color($0) } ?? HostStyle.Chrome.label,
                         isSelected: choice.icon == selected,
                         isFocused: collection.cursor == path && collection.showsCursor) { [weak self] in
            self?.onSelect(choice.icon)
        }
    }

    fileprivate func choose(_ path: IndexPath) {
        onSelect(sections[path.section].choices[path.item].icon)
    }

    fileprivate func frame(at path: IndexPath) -> NSRect { arrangement.frame(at: path) }
}

extension MenuItemIconGrid: NSCollectionViewDataSource {
    func numberOfSections(in collectionView: NSCollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].choices.count
    }

    func collectionView(_ collectionView: NSCollectionView,
                        itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: IconCell.identifier, for: indexPath)
        if let cell = item as? IconCell { configure(cell, at: indexPath) }
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: IconGridHeader.identifier, for: indexPath)
        (view as? IconGridHeader)?.label.text = sections[indexPath.section].title
        return view
    }
}

private final class IconGridLayout: NSCollectionViewLayout {
    private static let cellHeight: CGFloat = 40
    private static let gap: CGFloat = 2
    var counts: [Int] = [] { didSet { invalidateLayout() } }
    var scale: CGFloat = 1

    private var headerHeight: CGFloat { (28 * scale).rounded() }
    private var width: CGFloat { collectionView?.enclosingScrollView?.contentSize.width ?? 0 }

    private func rows(_ count: Int) -> Int { (count + MenuItemIconGrid.columns - 1) / MenuItemIconGrid.columns }
    private func height(_ count: Int) -> CGFloat {
        headerHeight + CGFloat(rows(count)) * (Self.cellHeight + Self.gap)
    }
    private func top(of section: Int) -> CGFloat { counts.prefix(section).reduce(0) { $0 + height($1) } }

    override var collectionViewContentSize: NSSize { NSSize(width: width, height: top(of: counts.count)) }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool { false }

    func frame(at path: IndexPath) -> NSRect {
        let share = (width + Self.gap) / CGFloat(MenuItemIconGrid.columns)
        let (row, column) = path.item.quotientAndRemainder(dividingBy: MenuItemIconGrid.columns)
        let left = (CGFloat(column) * share).rounded(), right = (CGFloat(column + 1) * share).rounded() - Self.gap
        return NSRect(x: left, y: top(of: path.section) + headerHeight + CGFloat(row) * (Self.cellHeight + Self.gap),
                      width: right - left, height: Self.cellHeight)
    }

    override func layoutAttributesForItem(at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: path)
        attributes.frame = frame(at: path)
        return attributes
    }

    override func layoutAttributesForSupplementaryView(ofKind kind: NSCollectionView.SupplementaryElementKind,
                                                       at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        let attributes = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: kind, with: path)
        attributes.frame = NSRect(x: 0, y: top(of: path.section), width: width, height: headerHeight)
        return attributes
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        var found: [NSCollectionViewLayoutAttributes] = [], y: CGFloat = 0
        for (section, count) in counts.enumerated() {
            defer { y += height(count) }
            guard y < rect.maxY, y + height(count) > rect.minY else { continue }
            if y + headerHeight > rect.minY, let header = layoutAttributesForSupplementaryView(
                ofKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)) { found.append(header) }
            let step = Self.cellHeight + Self.gap, body = y + headerHeight
            let first = max(0, Int(((rect.minY - body) / step).rounded(.down)))
            let last = min(rows(count), Int(((rect.maxY - body) / step).rounded(.up)))
            guard first < last else { continue }
            for item in (first * MenuItemIconGrid.columns)..<min(count, last * MenuItemIconGrid.columns) {
                layoutAttributesForItem(at: IndexPath(item: item, section: section)).map { found.append($0) }
            }
        }
        return found
    }
}

/// One stop for the keyboard: the arrow keys move a cursor from icon to icon,
/// Space or Return chooses.
private final class IconCollectionView: NSCollectionView {
    weak var grid: MenuItemIconGrid?
    var cursor: IndexPath?
    private(set) var showsCursor = false

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { grid?.isHiddenOrHasHiddenAncestor == false && grid?.sections.isEmpty == false }

    override func becomeFirstResponder() -> Bool {
        guard let grid, !grid.sections.isEmpty else { return false }
        focusRingType = .none
        showsCursor = NSApp.currentEvent?.type == .keyDown
        move(to: cursor ?? grid.path(of: grid.selected) ?? IndexPath(item: 0, section: 0))
        return true
    }

    override func resignFirstResponder() -> Bool {
        showsCursor = false
        grid?.iconHint?.hide()
        grid?.refreshCells()
        return super.resignFirstResponder()
    }

    private func move(to path: IndexPath) {
        guard let grid else { return }
        cursor = path
        if showsCursor { grid.reveal(grid.frame(at: path), of: self) }
        grid.layoutSubtreeIfNeeded()
        grid.refreshCells()
        if let cell = item(at: path) as? IconCell {
            if showsCursor { cell.button.showHint() }
            NSAccessibility.post(element: cell.button, notification: .focusedUIElementChanged)
        }
    }

    override var accessibilityFocusedUIElement: Any? {
        cursor.flatMap { (item(at: $0) as? IconCell)?.button } ?? self
    }

    override func keyDown(with event: NSEvent) {
        guard let grid, let cursor,
              event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        let columns = MenuItemIconGrid.columns
        let count = grid.sections[cursor.section].choices.count
        var next = cursor
        switch event.specialKey {
        case .leftArrow?:
            if cursor.item > 0 { next.item -= 1 } else if cursor.section > 0 {
                next = IndexPath(item: grid.sections[cursor.section - 1].choices.count - 1, section: cursor.section - 1)
            }
        case .rightArrow?:
            if cursor.item + 1 < count { next.item += 1 } else if cursor.section + 1 < grid.sections.count {
                next = IndexPath(item: 0, section: cursor.section + 1)
            }
        case .upArrow?:
            if cursor.item >= columns { next.item -= columns } else if cursor.section > 0 {
                let above = grid.sections[cursor.section - 1].choices.count
                next = IndexPath(item: min(above - 1, (above - 1) / columns * columns + cursor.item), section: cursor.section - 1)
            }
        case .downArrow?:
            if cursor.item / columns < (count - 1) / columns { next.item = min(count - 1, cursor.item + columns) } else if cursor.section + 1 < grid.sections.count {
                next = IndexPath(item: min(cursor.item % columns, grid.sections[cursor.section + 1].choices.count - 1),
                                 section: cursor.section + 1)
            }
        case .home?: next = IndexPath(item: 0, section: 0)
        case .end?: next = IndexPath(item: (grid.sections.last?.choices.count ?? 1) - 1, section: grid.sections.count - 1)
        case .carriageReturn?, .enter?: return grid.choose(cursor)
        default:
            if event.charactersIgnoringModifiers == " " { return grid.choose(cursor) }
            return super.keyDown(with: event)
        }
        showsCursor = true
        move(to: next)
    }
}

private final class IconGridHeader: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("IconGridHeader") // Not localized: a reuse identifier
    let label = HostLabel(style: HostStyle.Settings.Font.bodySmStrong, color: HostStyle.Chrome.secondary)

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.accessibilityKind = .heading
        label.lineLimit = 1
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s1
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: inset, y: pixelRounded(bounds.maxY - inset - height), width: bounds.width - 2 * inset, height: height)
    }
}

private final class IconCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("IconCell") // Not localized: a reuse identifier
    let button = IconCellButton()

    override func loadView() { view = button }
}

private final class IconCellButton: HostFeedbackButton {
    private var choice: MenuItemIconChoice?
    private var color = NSColor.labelColor
    private var isChosen = false
    private var isFocused = false
    private var run: () -> Void = {}

    init() {
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(choose), feedback: .row(radius: HostStyle.Settings.Radius.sm)) { [weak self] state in
            guard let self else { return }
            if state == .rest { iconHint?.hide(over: self) } else { showHint() }
        }
        refusesFirstResponder = true
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    @objc private func choose() { run() }

    func showHint() { choice.map { iconHint?.show($0.name, over: self) } }

    func show(_ choice: MenuItemIconChoice, color: NSColor, isSelected: Bool, isFocused: Bool, run: @escaping () -> Void) {
        self.choice = choice
        self.color = color
        self.isFocused = isFocused
        self.run = run
        isChosen = isSelected
        setAccessibilityLabel(choice.name)
        cell?.setAccessibilityLabel(choice.name)
        if iconHint?.isShown(over: self) == true { showHint() }
        needsDisplay = true
    }

    override func isAccessibilitySelected() -> Bool { isChosen }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let choice, let context = NSGraphicsContext.current?.cgContext else { return }
        if isChosen { MenuItemIconMark.draw(in: bounds) }
        func centred(_ size: NSSize) -> NSRect {
            NSRect(x: pixelRounded(bounds.midX - size.width / 2), y: pixelRounded(bounds.midY - size.height / 2),
                   width: size.width, height: size.height)
        }
        switch choice.picture {
        case let .lucide(icon):
            icon.draw(at: CGPoint(x: bounds.midX, y: bounds.midY), size: (SymbolGlyphs.pointSize * MenuIconProportion.lucide).rounded(),
                      color: color, in: context, isFlipped: isFlipped)
        case let .glyph(glyph):
            glyph.draw(in: centred(glyph.size), color: color, in: context, isFlipped: isFlipped)
        case .symbol:
            guard let image = SymbolGlyphs.image(of: choice.name, color: color) else { break }
            image.draw(in: centred(SymbolGlyphs.fitted(image.size)), from: .zero, operation: .sourceOver, fraction: 1,
                       respectFlipped: true, hints: nil)
        case .pending: break
        }
        if isFocused { MenuItemIconMark.drawFocus(in: bounds) }
    }
}

enum MenuItemIconMark {
    static func draw(in bounds: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: HostStyle.Settings.Radius.sm - 0.75,
                                yRadius: HostStyle.Settings.Radius.sm - 0.75)
        HostStyle.faded(.controlAccentColor, HostStyle.Settings.badgeTint).setFill()
        path.fill()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }

    /// Inside the cell, whose neighbours would cover a ring around it.
    static func drawFocus(in bounds: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: HostStyle.Settings.Radius.sm - 1.5,
                                yRadius: HostStyle.Settings.Radius.sm - 1.5)
        NSColor.keyboardFocusIndicatorColor.setStroke()
        path.lineWidth = 3
        path.stroke()
    }
}
