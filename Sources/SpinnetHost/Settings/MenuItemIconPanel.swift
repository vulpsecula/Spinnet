import AppKit
import SpinnetCore

/// What the icon panel chooses from and shows as chosen.
struct MenuItemIconState {
    var icon: MenuItemOwnIcon?
    var color: MenuItemIconColor?
    var defaultIcon: MenuItemIcon
    var offers: [MenuItemIcon.Offer] = []

    var isDefault: Bool { icon == nil && color == nil }
}

final class MenuItemIconPanel: HostView, NSTextFieldDelegate {
    enum Page: Int, CaseIterable {
        case symbols, lucide, images

        static func showing(_ state: MenuItemIconState) -> Page {
            switch state.icon {
            case .symbol?: return .symbols
            case .picture?: return .images
            case .lucide?: return .lucide
            case nil: return .symbols
            }
        }
    }

    private typealias Space = HostStyle.Settings.Space
    private static let width: CGFloat = 376
    private static let inset = Space.s5
    private static let gridHeight: CGFloat = 316
    private static let colourRowHeight: CGFloat = 50
    private static let line = HostStyle.Settings.hairline

    private(set) var state: MenuItemIconState
    private(set) var page: Page
    private let onChange: (MenuItemOwnIcon?, MenuItemIconColor?) -> Void
    private let onChooseFile: () -> Void
    /// Read once another Lucide group than Common, or a search, needs it.
    private lazy var lucide = LucideLibrary.entries()
    private lazy var commonLucide = LucideLibrary.entries(named: MenuItemIconPicker.commonLucideIcons)
    private lazy var glyphs = SymbolGlyphs.Store.shared.glyphs { [weak self] in self?.glyphsAreReady() }
    /// The group each icon set shows, nil for all of them.
    private var symbolGroup: MenuItemIconGroup? = .common
    private var lucideGroup: MenuItemIconGroup? = .common
    /// A search starts in every group, and leaves the groups above alone.
    private var searchGroup: MenuItemIconGroup?
    private var group: MenuItemIconGroup? { isSearching ? searchGroup : page == .lucide ? lucideGroup : symbolGroup }
    private var query = ""
    private var symbolMatches: [MenuItemIconPicker.Symbol] = []
    private var lucideMatches: [LucideLibrary.Entry] = []

    private let search = SettingsSearchRow(prompt: localized("Search icons"))
    private let groups: SettingsCapsulePopUpButton
    private let pages: CapsuleSegmentedControl
    private let grid = MenuItemIconGrid()
    private let images = MenuItemIconImagesView()
    private let empty = EmptyResult()
    private let colours: MenuItemIconColourRow
    private let lines = [HostLineView(), HostLineView()]
    private let reset: PluginLibraryButton
    fileprivate let hint = MenuItemIconHint()

    init(state: MenuItemIconState, page: Page? = nil, problem: String? = nil,
         onChooseFile: @escaping () -> Void, onChange: @escaping (MenuItemOwnIcon?, MenuItemIconColor?) -> Void) {
        self.state = state
        self.page = page ?? .showing(state)
        self.onChooseFile = onChooseFile
        self.onChange = onChange
        groups = SettingsCapsulePopUpButton(label: localized("Icon Group"),
                                            titles: [localized("All Groups")] + MenuItemIconGroup.allCases.map(\.title),
                                            selectedIndex: 0, onSelect: { _ in })
        groups.shownTitle = { $0 == 0 ? localized("All") : MenuItemIconGroup.allCases[$0 - 1].title }
        groups.keepsWidth = true
        pages = CapsuleSegmentedControl(titles: [], selectedIndex: self.page.rawValue, onSelect: { _ in })
        colours = MenuItemIconColourRow(selected: state.color)
        let resetLabel = SettingsGlyphLabel(.rotateCcw, localized("Reset Icon and Color"))
        reset = PluginLibraryButton(title: localized("Reset Icon and Color"), content: resetLabel, feedback: .quiet())
        super.init()
        showGroupOfChosenIcon()
        for view in [search, groups, pages, grid, images, empty, colours, reset] + lines + [hint] { addSubview(view) }
        search.field.delegate = self
        search.onClear = { [weak self] in self?.show(query: "") }
        groups.onSelect = { [weak self] in self?.show(group: $0) }
        pages.onSelect = { [weak self] in self?.show(page: Page(rawValue: $0) ?? .symbols) }
        empty.onShowOther = { [weak self] in
            guard let self else { return }
            show(page: self.page == .symbols ? .lucide : .symbols)
        }
        grid.onSelect = { [weak self] in self?.choose($0) }
        images.problem = problem
        images.onChooseFile = { [weak self] in self?.onChooseFile() }
        images.onSelect = { [weak self] in self?.choose($0) }
        images.onOffer = { [weak self] in self?.choose($0) }
        colours.onSelect = { [weak self] color in self.map { $0.change(icon: $0.state.icon, color: color) } }
        reset.actionHandler = { [weak self] in self?.change(icon: nil, color: nil) }
        refreshMatches()
        frame.size = intrinsicContentSize
        grid.revealSelected()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The whole Lucide set and its outlines are only for the open panel.
    deinit { LucideIcon.forgetShapes() }

    private var controlHeight: CGFloat { HostStyle.Settings.Control.sm }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.width, height: Self.inset + 2 * controlHeight + Space.s3 + Space.s1 + Self.gridHeight
               + Self.colourRowHeight + 2 * Self.line + Space.s2 + controlHeight + Space.s2_5)
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        guard grid.superview != nil else { return }
        refreshMatches()
        grid.revealSelected()
    }

    override func layout() {
        super.layout()
        let inset = Self.inset, inner = bounds.width - 2 * inset
        let groupsWidth = min(groups.intrinsicContentSize.width, 160)
        groups.frame = NSRect(x: bounds.width - inset - groupsWidth, y: inset, width: groupsWidth, height: controlHeight)
        search.frame = NSRect(x: inset, y: inset, width: inner - groupsWidth - Space.s2, height: controlHeight)
        pages.frame = NSRect(x: inset, y: search.frame.maxY + Space.s3, width: inner, height: controlHeight)
        let top = pages.frame.maxY + Space.s1
        let resetTop = bounds.height - Space.s2_5 - controlHeight
        let lowerLine = resetTop - Space.s2 - Self.line
        let upperLine = lowerLine - Self.colourRowHeight - Self.line
        lines[0].frame = NSRect(x: 0, y: upperLine, width: bounds.width, height: Self.line)
        lines[1].frame = NSRect(x: 0, y: lowerLine, width: bounds.width, height: Self.line)
        colours.frame = NSRect(x: Space.s6, y: upperLine + Self.line, width: bounds.width - 2 * Space.s6, height: Self.colourRowHeight)
        reset.frame = NSRect(x: inset, y: resetTop, width: inner, height: controlHeight)
        grid.frame = NSRect(x: inset, y: top, width: inner, height: upperLine - top)
        empty.frame = grid.frame
        images.frame = NSRect(x: inset, y: top, width: inner, height: lowerLine - top)
    }

    // MARK: Showing

    func show(page: Page) {
        self.page = page
        if pages.selectedIndex != page.rawValue { pages.selectedIndex = page.rawValue }
        if isSearching { refreshPage() } else { refreshMatches() }
        if query.isEmpty { grid.revealSelected() }
    }

    func show(query: String) {
        if search.field.stringValue != query { search.field.stringValue = query }
        search.refreshClear()
        guard query != self.query else { return }
        let wasSearching = isSearching
        self.query = query
        if !wasSearching { searchGroup = nil }
        refreshMatches()
        if wasSearching, !isSearching { grid.revealSelected() }
    }

    func show(group index: Int) {
        let group = index == 0 ? nil : MenuItemIconGroup.allCases[index - 1]
        if isSearching { searchGroup = group } else { (symbolGroup, lucideGroup) = (group, group) }
        refreshMatches()
    }

    /// Common hides most icons, so the page of a chosen one that it lacks
    /// opens on that icon's own group.
    private func showGroupOfChosenIcon() {
        switch state.icon {
        case let .symbol(name)? where !MenuItemIconPicker.commonSymbols.contains(name):
            symbolGroup = MenuItemIconPicker.catalog.first { $0.name == name }?.group ?? .common
        case let .lucide(name)? where !MenuItemIconPicker.commonLucideIcons.contains(name):
            lucideGroup = LucideLibrary.entries(named: [name]).first.flatMap { MenuItemIconGroup(rawValue: $0.group) } ?? .common
        default: break
        }
    }

    private var isSearching: Bool { !MenuItemIconQuery(query).isEmpty }

    private func refreshMatches() {
        symbolMatches = page == .symbols || isSearching ? MenuItemIconPicker.symbols(matching: query, in: group) : []
        lucideMatches = page == .lucide || isSearching ? lucideIcons(matching: query, in: group) : []
        groups.selectedIndex = group.flatMap(MenuItemIconGroup.allCases.firstIndex).map { $0 + 1 } ?? 0
        func title(_ name: String, _ count: Int) -> String { isSearching ? "\(name) \(count)" : name }
        let titles = [title("SF Symbols", symbolMatches.count), title("Lucide", lucideMatches.count), localized("Images")] // Not localized: names
        if pages.titles != titles { pages.titles = titles }
        refreshPage()
    }

    private func lucideIcons(matching query: String, in group: MenuItemIconGroup?) -> [LucideLibrary.Entry] {
        let offered = group == .common ? commonLucide : lucide.filter { group == nil || $0.group == group?.rawValue }
        return MenuItemIconQuery(query).matches(in: offered, name: \.icon.name, words: \.words)
    }

    private func glyphsAreReady() {
        glyphs = SymbolGlyphs.Store.shared.glyphs {}
        if page == .symbols { grid.replacePictures(sections()) }
    }

    private func picture(of symbol: String) -> MenuItemIconChoice.Picture {
        switch glyphs {
        case let .ready(glyphs): return glyphs[symbol].map { .glyph($0) } ?? .symbol
        case .drawing: return .pending
        case .unavailable: return .symbol
        }
    }

    private func refreshPage() {
        hint.hide()
        let showsImages = page == .images
        let count = page == .symbols ? symbolMatches.count : lucideMatches.count
        let other = page == .symbols ? lucideMatches.count : symbolMatches.count
        groups.isEnabled = !showsImages
        images.isHidden = !showsImages
        colours.isHidden = showsImages
        lines[0].isHidden = showsImages
        grid.isHidden = showsImages || count == 0
        empty.isHidden = showsImages || count > 0
        if !empty.isHidden {
            empty.show(other: other == 0 ? nil : page == .symbols ? localized("Show \(other) in Lucide")
                : localized("Show \(other) in SF Symbols"))
        }
        images.show(state, matching: query)
        // Only the page on view holds its icons.
        grid.show(showsImages ? [] : sections(), selected: state.icon, color: state.color)
        reset.isEnabled = !state.isDefault
        reset.content.alphaValue = reset.isEnabled ? 1 : 0.4
        needsLayout = true
    }

    private func sections() -> [MenuItemIconSection] {
        let choices: [(group: String, choice: MenuItemIconChoice)] = page == .symbols
            ? symbolMatches.map { ($0.group.rawValue, MenuItemIconChoice(name: $0.name, icon: .symbol($0.name), picture: picture(of: $0.name))) }
            : lucideMatches.map { ($0.group, MenuItemIconChoice(name: $0.icon.name, icon: .lucide($0.icon.name), picture: .lucide($0.icon))) }
        guard !choices.isEmpty else { return [] }
        guard !isSearching else {
            let title = query.trimmingCharacters(in: .whitespacesAndNewlines)
            return [MenuItemIconSection(title: localized("Matches for “\(title)”"), choices: choices.map(\.choice))]
        }
        if let group, group == .common { return [MenuItemIconSection(title: group.title, choices: choices.map(\.choice))] }
        let grouped = Dictionary(grouping: choices, by: \.group)
        let common: [MenuItemIconSection] = group == nil ? [common(of: choices.map(\.choice))] : []
        return common + MenuItemIconGroup.allCases.compactMap { group in
            grouped[group.rawValue].map { MenuItemIconSection(title: group.title, choices: $0.map(\.choice)) }
        }
    }

    private func common(of choices: [MenuItemIconChoice]) -> MenuItemIconSection {
        let byName = Dictionary(choices.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let names = page == .symbols ? MenuItemIconPicker.commonSymbols : MenuItemIconPicker.commonLucideIcons
        return MenuItemIconSection(title: MenuItemIconGroup.common.title, choices: names.compactMap { byName[$0] })
    }

    // MARK: Choosing

    private func choose(_ icon: MenuItemOwnIcon) { change(icon: icon, color: state.color) }

    /// The icon a Menu Item already has by default needs no copy; another one
    /// becomes one of the user's pictures.
    private func choose(_ offer: MenuItemIcon.Offer) {
        if offer.icon == state.defaultIcon { return change(icon: nil, color: state.color) }
        guard let picture = offer.icon.picture, let image = PackagePictures.image(of: picture, isDark: false),
              let data = image.tiffRepresentation,
              let name = try? MenuItemIconPictures.current?.add(data, titled: offer.title) else { return NSSound.beep() }
        choose(.picture(name))
    }

    private func change(icon: MenuItemOwnIcon?, color: MenuItemIconColor?) {
        state.icon = icon
        state.color = color
        images.problem = nil
        grid.mark(selected: icon, color: color)
        images.show(state, matching: query)
        colours.selected = color
        reset.isEnabled = !state.isDefault
        reset.content.alphaValue = reset.isEnabled ? 1 : 0.4
        onChange(icon, color)
    }

    // MARK: Search field

    func controlTextDidChange(_ notification: Notification) { show(query: search.field.stringValue) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(moveDown(_:)), !grid.isHidden else { return false }
        return window?.makeFirstResponder(grid.focusTarget) ?? false
    }

    private final class EmptyResult: HostView {
        private let label = HostLabel(localized("No matching icons"), style: HostStyle.Settings.Font.bodyRegular,
                                      color: HostStyle.Chrome.secondary)
        private let button = PluginSheetButton("") {}
        var onShowOther: () -> Void = {} { didSet { button.run = onShowOther } }

        override init() {
            super.init()
            addSubview(label)
            addSubview(button)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        func show(other title: String?) {
            button.isHidden = title == nil
            if let title { button.title = title; button.nameForAccessibility(title) }
            needsLayout = true
        }

        override func layout() {
            super.layout()
            let text = label.intrinsicContentSize, size = button.intrinsicContentSize
            label.frame = NSRect(x: pixelRounded(bounds.midX - text.width / 2), y: 96, width: text.width, height: text.height)
            button.frame = NSRect(x: pixelRounded(bounds.midX - size.width / 2), y: label.frame.maxY + Space.s3,
                                  width: size.width, height: size.height)
        }
    }
}

private final class HostLineView: HostView {
    override func updateLayerColors() { layer?.backgroundColor = HostStyle.Chrome.line(0.1).cgColor }
}

private final class SettingsGlyphLabel: HostView {
    private let glyph: HostIconView
    private let label: HostLabel

    init(_ icon: LucideIcon, _ title: String) {
        glyph = HostIconView(icon, size: 14, color: HostStyle.Chrome.label)
        label = HostLabel(title, style: HostStyle.Settings.Font.bodyStrong)
        super.init()
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        addSubview(glyph)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let size = label.intrinsicContentSize, gap = HostStyle.Settings.glyphGap
        let left = pixelRounded(bounds.midX - (size.width + glyph.size + gap) / 2)
        glyph.frame = NSRect(x: left, y: pixelRounded(bounds.midY - glyph.size / 2), width: glyph.size, height: glyph.size)
        label.frame = NSRect(x: glyph.frame.maxX + gap, y: pixelRounded(bounds.midY - size.height / 2),
                             width: size.width, height: size.height)
    }
}

final class MenuItemIconColourRow: HostView {
    var selected: MenuItemIconColor? { didSet { mark() } }
    var onSelect: (MenuItemIconColor?) -> Void = { _ in }
    private let swatches: [Swatch]

    init(selected: MenuItemIconColor?) {
        self.selected = selected
        swatches = [Swatch(nil)] + MenuItemIconColor.allCases.map(Swatch.init)
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(localized("Icon Color"))
        for swatch in swatches {
            swatch.run = { [weak self] in self?.onSelect($0) }
            addSubview(swatch)
        }
        mark()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func mark() { for swatch in swatches { swatch.isChosen = swatch.color == selected } }

    override func layout() {
        super.layout()
        let step = (bounds.width - Swatch.circle) / CGFloat(swatches.count - 1)
        for (index, swatch) in swatches.enumerated() {
            swatch.frame = NSRect(x: pixelRounded(CGFloat(index) * step - (Swatch.side - Swatch.circle) / 2),
                                  y: pixelRounded((bounds.height - Swatch.side) / 2), width: Swatch.side, height: Swatch.side)
        }
    }

    static func title(_ color: MenuItemIconColor?) -> String {
        switch color {
        case nil: return localized("Default Color")
        case .gray?: return localized("Gray")
        case .red?: return localized("Red")
        case .orange?: return localized("Orange")
        case .ochre?: return localized("Ochre")
        case .green?: return localized("Green")
        case .teal?: return localized("Teal")
        case .blue?: return localized("Blue")
        case .purple?: return localized("Purple")
        case .pink?: return localized("Pink")
        }
    }

    private final class Swatch: MenuItemIconNamedButton {
        static let circle: CGFloat = 22
        static let side: CGFloat = 32
        let color: MenuItemIconColor?
        var run: (MenuItemIconColor?) -> Void = { _ in }
        var isChosen = false {
            didSet {
                setAccessibilityValue(NSNumber(value: isChosen))
                needsDisplay = true
            }
        }

        init(_ color: MenuItemIconColor?) {
            self.color = color
            super.init(frame: .zero)
            let title = MenuItemIconColourRow.title(color)
            install(name: title, action: #selector(choose), feedback: .init(tint: .round, shape: .pill, motion: .round))
            setAccessibilityRole(.radioButton)
            setAccessibilityLabel(title)
            cell?.setAccessibilityLabel(title)
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        @objc private func choose() { run(color) }

        override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            let inset = (Self.side - Self.circle) / 2
            let circle = bounds.insetBy(dx: inset, dy: inset)
            if let color {
                HostStyle.color(color).setFill()
                NSBezierPath(ovalIn: circle).fill()
            } else {
                let edge = NSBezierPath(ovalIn: circle.insetBy(dx: 0.5, dy: 0.5))
                HostStyle.Chrome.line(0.15).setStroke()
                edge.stroke()
                let slash = NSBezierPath()
                let reach = Self.circle * 0.26, down: CGFloat = isFlipped ? 1 : -1
                slash.move(to: NSPoint(x: bounds.midX - reach, y: bounds.midY + reach * down))
                slash.line(to: NSPoint(x: bounds.midX + reach, y: bounds.midY - reach * down))
                slash.lineWidth = 1.5
                slash.lineCapStyle = .round
                HostStyle.Chrome.secondary.setStroke()
                slash.stroke()
            }
            guard isChosen else { return }
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: -2.75, dy: -2.75))
            ring.lineWidth = 1.5
            HostStyle.Chrome.label.setStroke()
            ring.stroke()
        }
    }
}

/// The pictures the Menu Item brings with it and those the user chose.
final class MenuItemIconImagesView: HostScrollView {
    var problem: String?
    var onSelect: (MenuItemOwnIcon) -> Void = { _ in }
    var onOffer: (MenuItemIcon.Offer) -> Void = { _ in }
    var onChooseFile: () -> Void = {}
    private let content = Content()

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        installHostScroller()
        documentView = content
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var fadeLength: CGFloat { 28 }

    override func layout() {
        super.layout()
        content.setFrameSize(NSSize(width: contentSize.width, height: content.arrange(width: contentSize.width)))
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        iconHint?.hide()
    }

    func show(_ state: MenuItemIconState, matching query: String) {
        guard !isHidden else { return content.show([], problem: nil) }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ title: String) -> Bool { query.isEmpty || title.localizedCaseInsensitiveContains(query) }
        let offers = state.offers.filter { matches($0.title) }.map { offer in
            Tile(title: offer.title, icon: offer.icon, isChosen: state.icon == nil && offer.icon == state.defaultIcon) { [weak self] in
                self?.onOffer(offer)
            }
        }
        let pictures = MenuItemIconPictures.current
        let own = (pictures?.names ?? []).compactMap { name -> Tile? in
            let title = pictures?.title(of: name) ?? localized("Image")
            guard matches(title), let icon = MenuItemIcon(ownIcon: .picture(name)) else { return nil }
            return Tile(title: title, icon: icon, isChosen: state.icon == .picture(name)) { [weak self] in
                self?.onSelect(.picture(name))
            }
        }
        let add = Tile(title: localized("Choose"), icon: nil, isChosen: false) { [weak self] in self?.onChooseFile() }
        add.setAccessibilityLabel(localized("Choose Image"))
        add.cell?.setAccessibilityLabel(localized("Choose Image"))
        content.show([(localized("From This Item"), offers), (localized("Your Images"), own + [add])].filter { !$0.1.isEmpty },
                     problem: problem)
        needsLayout = true
    }

    private final class Content: HostView {
        private static let columns = 4
        private static let gap = HostStyle.Settings.Space.s2
        private var sections: [(title: HostLabel, tiles: [Tile])] = []
        private var problem: PluginSheetRow?

        func show(_ sections: [(String, [Tile])], problem: String?) {
            for view in subviews { view.removeFromSuperview() }
            self.sections = sections.map { title, tiles in
                let label = HostLabel(title, style: HostStyle.Settings.Font.bodySmStrong, color: HostStyle.Chrome.secondary)
                label.accessibilityKind = .heading
                addSubview(label)
                tiles.forEach(addSubview)
                return (label, tiles)
            }
            self.problem = problem.map { problem in
                let row = PluginSheetRow([
                    (HostStatusDotView(color: HostStyle.Status.failed), .fixed(6)),
                    (HostLabel(problem, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.refused), .remaining),
                ], spacing: HostStyle.Settings.glyphGap)
                addSubview(row)
                return row
            }
        }

        func arrange(width: CGFloat) -> CGFloat {
            typealias Space = HostStyle.Settings.Space
            var y: CGFloat = 0
            let side = (width - CGFloat(Self.columns - 1) * Self.gap) / CGFloat(Self.columns)
            if let problem {
                let inner = width - 2 * Space.s1
                problem.frame = NSRect(x: Space.s1, y: Space.s2, width: inner, height: problem.size(forWidth: inner).height)
                y = problem.frame.maxY
            }
            for (title, tiles) in sections {
                let height = title.intrinsicContentSize.height
                title.frame = NSRect(x: Space.s1, y: y + Space.s2, width: width - 2 * Space.s1, height: height)
                y = title.frame.maxY + Space.s1
                let tileHeight = tiles.map(\.height).max() ?? 0
                for (index, tile) in tiles.enumerated() {
                    let (row, column) = index.quotientAndRemainder(dividingBy: Self.columns)
                    tile.frame = NSRect(x: pixelRounded(CGFloat(column) * (side + Self.gap)), y: y + CGFloat(row) * (tileHeight + Self.gap),
                                        width: pixelRounded(side), height: tileHeight)
                }
                y += CGFloat((tiles.count + Self.columns - 1) / Self.columns) * (tileHeight + Self.gap)
            }
            return y
        }
    }

    final class Tile: MenuItemIconNamedButton, HostEnvironmentReading {
        private static let picture: CGFloat = 40
        private let icon: MenuItemIconImageView?
        private let plus: HostIconView?
        private let label: HostLabel
        private let isChosen: Bool
        private let run: () -> Void

        fileprivate init(title: String, icon: MenuItemIcon?, isChosen: Bool, run: @escaping () -> Void) {
            self.icon = icon.map { MenuItemIconImageView(icon: $0, side: Self.picture, symbolPointSize: 24) }
            plus = icon == nil ? HostIconView(.plus, size: 16, color: HostStyle.Chrome.label) : nil
            label = HostLabel(title, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
            self.isChosen = isChosen
            self.run = run
            super.init(frame: .zero)
            install(name: title, action: #selector(choose), feedback: .row(radius: HostStyle.Settings.Radius.sm))
            setAccessibilityLabel(title)
            cell?.setAccessibilityLabel(title)
            label.accessibilityKind = .hidden
            label.lineLimit = 1
            label.truncationMode = .middle
            label.alignment = .center
            for view in [self.icon, plus, label].compactMap({ $0 }) { addSubview(view) }
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        @objc private func choose() { run() }
        override func isAccessibilitySelected() -> Bool { isChosen }
        override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
        func hostEnvironmentDidChange() { needsLayout = true }

        private typealias Space = HostStyle.Settings.Space
        private static let top = Space.s2_5
        var height: CGFloat { Self.top + Self.picture + Space.s1 + label.intrinsicContentSize.height + Space.s2 }

        private var pictureFrame: NSRect {
            NSRect(x: pixelRounded(bounds.midX - Self.picture / 2), y: Self.top, width: Self.picture, height: Self.picture)
        }

        override func layout() {
            super.layout()
            icon?.frame = pictureFrame
            plus?.frame = pictureFrame
            label.frame = NSRect(x: Space.s1, y: pictureFrame.maxY + Space.s1, width: bounds.width - 2 * Space.s1,
                                 height: label.intrinsicContentSize.height)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            if isChosen { MenuItemIconMark.draw(in: bounds) }
            guard plus != nil else { return }
            HostStyle.Settings.fill.setFill()
            NSBezierPath(roundedRect: pictureFrame, xRadius: HostStyle.Settings.Radius.sm, yRadius: HostStyle.Settings.Radius.sm).fill()
        }
    }
}

/// Shows its name while the pointer is over it or the keyboard brought the
/// focus to it.
class MenuItemIconNamedButton: HostFeedbackButton {
    private var name = ""

    fileprivate func install(name: String, action: Selector, feedback: HostFeedbackStyle) {
        self.name = name
        installSettingsCell(title: name, action: action, feedback: feedback) { [weak self] state in
            guard let self else { return }
            if state == .rest { iconHint?.hide(over: self) } else { iconHint?.show(name, over: self) }
        }
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if NSApp.currentEvent?.type == .keyDown {
            // Scrolling hides the name, so it comes first.
            (enclosingScrollView as? HostScrollView)?.reveal(bounds, of: self)
            iconHint?.show(name, over: self)
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        iconHint?.hide(over: self)
        return super.resignFirstResponder()
    }
}

/// The name of the icon, colour or picture under the pointer or the keyboard
/// cursor, at once, where a tool tip would wait. It lies above what it names,
/// clear of the pointer and inside the panel.
final class MenuItemIconHint: HostView {
    private let label = HostLabel(style: HostStyle.Settings.Font.bodySmMedium)
    private weak var anchor: NSView?

    override init() {
        super.init()
        isHidden = true
        setAccessibilityElement(false)
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        label.truncationMode = .middle
        layer?.cornerRadius = HostStyle.Settings.Radius.xs
        layer?.cornerCurve = .continuous
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ text: String, over view: NSView) {
        guard let superview else { return }
        typealias Space = HostStyle.Settings.Space
        anchor = view
        label.text = text
        var visible = superview.convert(view.bounds, from: view)
        if let scroll = view.enclosingScrollView { visible = visible.intersection(scroll.frame) }
        guard !visible.isEmpty else { return hide() }
        let size = label.intrinsicContentSize
        let width = min(size.width.rounded(.up) + 2 * Space.s2, superview.bounds.width - 2 * Space.s2)
        let height = size.height.rounded(.up) + 2 * Space.s1
        frame = NSRect(x: pixelRounded(min(max(Space.s2, visible.midX - width / 2), superview.bounds.width - Space.s2 - width)),
                       y: pixelRounded(max(Space.s1, visible.minY - Space.s1 - height)), width: width, height: height)
        label.frame = bounds.insetForFrame(dx: Space.s2, dy: Space.s1)
        isHidden = false
    }

    func isShown(over view: NSView) -> Bool { !isHidden && anchor === view }
    func hide(over view: NSView) { if anchor === view { hide() } }

    func hide() {
        anchor = nil
        isHidden = true
    }

    override func updateLayerColors() {
        layer?.backgroundColor = HostToastChip.fill(dark: effectiveAppearance.isDark).cgColor
        label.textColor = HostToastChip.ink(dark: effectiveAppearance.isDark)
    }
}

extension NSView {
    var iconHint: MenuItemIconHint? {
        var view = superview
        while let next = view, !(next is MenuItemIconPanel) { view = next.superview }
        return (view as? MenuItemIconPanel)?.hint
    }
}
