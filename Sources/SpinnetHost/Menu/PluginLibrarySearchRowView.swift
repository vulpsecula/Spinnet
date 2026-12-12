import AppKit

final class PluginLibrarySearchRowView: PluginLibraryLayout, NSTextFieldDelegate {
    let field = PluginLibrarySearchField()
    let options = PluginLibraryToolButton(icon: .faders, label: "", size: HostStyle.Settings.Control.sm, tracksHover: false)
    private let search = HostView()
    private var repository: NSView?
    private var sort: NSView?
    private let magnifier = PluginLibraryGlyphView(.magnifyingGlass, size: 14, color: HostStyle.Chrome.secondary)
    private(set) var refresh: PluginLibraryToolButton?
    var onSearch: (String) -> Void = { _ in }
    private var pendingReset = false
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
        field.textColor = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF)
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.delegate = self
        field.setAccessibilityElement(true)
        field.setAccessibilityRole(.textField)
        search.layer?.cornerRadius = HostStyle.Settings.Radius.lg
        search.layer?.backgroundColor = HostStyle.Settings.fill.cgColor
        for view in [search, magnifier, field, options] as [NSView] { addSubview(view) }
        update(tab: .library)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(tab: PluginLibraryPresentation.Tab) {
        let library = tab == .library
        placeholder = library ? localized("Search Plugins, Presets and Commands…") : localized("Search published Plugins…")
        updatePlaceholder()
        field.spokenLabel = library ? localized("Search Library") : localized("Search Marketplace")
        let optionsTitle = library ? localized("Install Plugins and update settings") : localized("Repositories")
        options.title = optionsTitle
        options.toolTip = optionsTitle
        options.setAccessibilityHelp(optionsTitle)
    }

    func setRefresh(_ button: PluginLibraryToolButton?) {
        guard refresh !== button else { return }
        refresh?.removeFromSuperview()
        refresh = button
        if let button { addSubview(button, positioned: .below, relativeTo: options) }
        needsLayout = true
    }

    func reset() {
        guard let editor = field.currentEditor() as? NSTextView else {
            field.stringValue = ""
            return
        }
        if !editor.hasMarkedText(), window?.makeFirstResponder(nil) == true {
            field.stringValue = ""
            _ = focus()
        } else {
            pendingReset = true
        }
    }

    func focus() -> Bool { window?.makeFirstResponder(field) ?? false }

    func controlTextDidChange(_ notification: Notification) {
        if (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            pendingReset = false
            onSearch(field.stringValue)
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard pendingReset else { return }
        pendingReset = false
        field.stringValue = ""
    }

    private func updatePlaceholder() {
        let tint = HostStyle.Chrome.tertiary
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder, attributes: [.foregroundColor: tint, .font: field.font ?? NSFont.systemFont(ofSize: 13)])
    }

    func setMarketplaceControls(repository: NSView?, sort: NSView?) {
        guard self.repository !== repository || self.sort !== sort else { return }
        self.repository?.removeFromSuperview()
        self.sort?.removeFromSuperview()
        self.repository = repository
        self.sort = sort
        if let repository { addSubview(repository) }
        if let sort { addSubview(sort) }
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

    override func placeContent() {
        let font = HostStyle.Settings.Font.body.nsFont(scale: hostEnvironment.textScale)
        if field.font != font, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.font = font
            updatePlaceholder()
        }
        let control = HostStyle.Settings.Control.sm
        let gap = HostStyle.Settings.Space.s2
        let toolsWidth = (control + gap) * (refresh == nil ? 1 : 2)
        let leadingWidth = bounds.width - toolsWidth
        var searchWidth = leadingWidth
        var y: CGFloat = 0
        if let repository {
            place(repository, x: 0, y: 0, width: leadingWidth, height: control)
            y = control + HostStyle.Settings.Space.s3
            let sortWidth = max(100, sort?.librarySize().width ?? 0)
            searchWidth = bounds.width - sortWidth - gap
            if let sort { place(sort, x: searchWidth + gap, y: y, width: sortWidth, height: control) }
        }
        place(search, x: 0, y: y, width: searchWidth, height: control)
        place(magnifier, x: HostStyle.Settings.Space.s3, y: y + (control - 14) / 2, width: 14, height: 14)
        let height = textLayout.defaultLineHeight(for: field.font ?? font)
        place(field, x: 33, y: y + (control - height) / 2, width: searchWidth - 45, height: height)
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


final class PluginLibrarySearchField: NSTextField {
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
