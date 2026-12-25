import AppKit

final class PluginLibrarySearchRowView: PluginLibraryLayout, NSTextFieldDelegate {
    let field = PluginLibrarySearchField()
    /// It opens a menu of actions, so it shows dotsThree; faders would open settings.
    let options = PluginLibraryToolButton(icon: .dotsThree, label: "", size: HostStyle.Settings.Control.sm, tracksHover: false)
    private let search = HostView()
    private var repository: NSView?
    private var filter: NSView?
    private let magnifier = PluginLibraryGlyphView(.magnifyingGlass, size: 14, color: HostStyle.Chrome.secondary)
    private(set) var refresh: PluginLibraryToolButton?
    var onSearch: (String) -> Void = { _ in }
    private lazy var clear: PluginLibraryButton = {
        let button = PluginLibraryButton(title: localized("Clear Search"),
                                         content: PluginLibraryGlyphView(.xCircle.weight(.fill), size: 15, color: HostStyle.Chrome.tertiary)) { [weak self] in
            self?.clearSearch()
        }
        button.toolTip = button.title
        return button
    }()
    private var shownTab: PluginLibraryPresentation.Tab?
    private var placeholder = ""
    private let textLayout = NSLayoutManager()

    override init() {
        super.init()
        field.cell = PluginLibrarySearchCell(textCell: "")
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.textColor = HostStyle.Chrome.label
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.delegate = self
        field.setAccessibilityElement(true)
        field.setAccessibilityRole(.textField)
        search.layer?.cornerRadius = HostStyle.Settings.Radius.lg
        search.layer?.backgroundColor = HostStyle.Settings.fill.cgColor
        for view in [search, magnifier, field, clear, options] as [NSView] { addSubview(view) }
        clear.isHidden = true
        update(tab: .library)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(tab: PluginLibraryPresentation.Tab) {
        guard tab != shownTab else { return }
        shownTab = tab
        let library = tab == .library
        placeholder = library ? localized("Search Library") : localized("Search Marketplace")
        updatePlaceholder()
        field.spokenLabel = library ? localized("Search Library") : localized("Search Marketplace")
        let optionsTitle = library ? localized("Install Plugins and update settings") : localized("Repositories")
        options.title = optionsTitle
        options.toolTip = library ? localized("Library options") : optionsTitle
        options.setAccessibilityHelp(optionsTitle)
    }

    func setRefresh(_ button: PluginLibraryToolButton?) {
        guard refresh !== button else { return }
        refresh?.removeFromSuperview()
        refresh = button
        if let button { addSubview(button, positioned: .below, relativeTo: options) }
        needsLayout = true
    }

    private func clearSearch() {
        field.stringValue = ""
        if field.currentEditor() == nil { _ = focus() }
        clear.isHidden = true
        needsLayout = true
        onSearch("")
    }

    func focus() -> Bool { window?.makeFirstResponder(field) ?? false }

    func controlTextDidChange(_ notification: Notification) {
        clear.isHidden = field.stringValue.isEmpty
        needsLayout = true
        if (field.currentEditor() as? NSTextView)?.hasMarkedText() != true { onSearch(field.stringValue) }
    }

    private func updatePlaceholder() {
        let tint = HostStyle.Chrome.tertiary
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder, attributes: [.foregroundColor: tint, .font: field.font ?? NSFont.systemFont(ofSize: 13)])
    }

    func setControls(repository: NSView?, filter: NSView) {
        guard self.repository !== repository || self.filter !== filter else { return }
        self.repository?.removeFromSuperview()
        self.filter?.removeFromSuperview()
        self.repository = repository
        self.filter = filter
        if let repository { addSubview(repository) }
        addSubview(filter)
        needsLayout = true
    }

    override func updateLayerColors() {
        search.layer?.backgroundColor = HostStyle.Settings.fill.cgColor
    }

    override func measure(width: CGFloat) -> NSSize {
        let control = HostStyle.Settings.Control.sm
        return NSSize(width: width.isFinite ? width : HostStyle.Settings.sideColumnWidth,
                      height: repository == nil ? control : 2 * control + HostStyle.Settings.Space.s3)
    }

    /// Where the text starts: the 12 inset, the 14 glyph and 4 after it.
    static let fieldX = HostStyle.Settings.Space.s3 + 14 + HostStyle.Settings.glyphGap

    override func placeContent() {
        let font = HostStyle.Settings.Font.bodyRegular.nsFont(scale: hostEnvironment.textScale)
        if field.font != font, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.font = font
            updatePlaceholder()
        }
        let control = HostStyle.Settings.Control.sm
        let gap = HostStyle.Settings.Space.s2
        let leadingWidth = bounds.width - 2 * (control + gap)
        let searchWidth = min(repository == nil ? HostStyle.Settings.librarySearchWidth : HostStyle.Settings.marketplaceSearchWidth,
                              max(0, leadingWidth))
        let y = repository == nil ? 0 : control + HostStyle.Settings.Space.s3
        if let repository { place(repository, x: 0, y: 0, width: leadingWidth, height: control) }
        if let filter {
            let right = repository == nil ? leadingWidth : bounds.width
            place(filter, x: searchWidth + gap, y: y, width: right - searchWidth - gap, height: control)
        }
        place(search, x: 0, y: y, width: searchWidth, height: control)
        let inset = HostStyle.Settings.Space.s3
        place(magnifier, x: inset, y: y + (control - 14) / 2, width: 14, height: 14)
        let height = textLayout.defaultLineHeight(for: field.font ?? font)
        // DESIGN.md, the grid: the glyph sits 4 from the placeholder.
        let fieldX = Self.fieldX
        let clearSide: CGFloat = 15, clearX = searchWidth - HostStyle.Settings.Space.s2 - clearSide
        place(field, x: fieldX, y: y + (control - height) / 2,
              width: max(0, (clear.isHidden ? searchWidth - inset : clearX - HostStyle.Settings.Space.s1) - fieldX), height: height)
        place(clear, x: clearX, y: y + (control - clearSide) / 2, width: clearSide, height: clearSide)
        if let refresh { place(refresh, x: leadingWidth + gap, y: 0, width: control, height: control) }
        place(options, x: bounds.width - control, y: 0, width: control, height: control)
    }

}

private final class PluginLibrarySearchCell: NSTextFieldCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        NSGraphicsContext.saveGraphicsState()
        // Keep AppKit's line box for drawing the glyphs. Its top stays
        // aligned with the smaller frame used to lay out the text field.
        var drawingFrame = cellFrame
        drawingFrame.size.height = max(cellFrame.height, cellSize.height)
        super.drawInterior(withFrame: drawingFrame, in: controlView)
        NSGraphicsContext.restoreGraphicsState()
    }

    // The plain SwiftUI field's text begins at its frame's leading edge.
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: rect).insetBy(dx: -2, dy: 0)
    }
}


final class PluginLibrarySearchField: HostPlainTextField {
    var spokenLabel = ""

    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityLabel() -> String? { spokenLabel }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityTitle() -> String? { nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.textField.rawValue
        case .description: return spokenLabel
        case .title: return nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
