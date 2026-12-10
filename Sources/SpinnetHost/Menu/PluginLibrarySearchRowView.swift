import AppKit

final class PluginLibrarySearchRowView: PluginLibraryLayout, NSTextFieldDelegate {
    let field = PluginLibrarySearchField()
    let options = PluginLibraryToolButton(icon: .faders, label: "", tracksHover: false)
    private let search = PluginLibraryCapsule([], padding: 0, height: 32)
    private let magnifier = PluginLibraryGlyphView(.magnifyingGlass, size: 15, color: HostStyle.Chrome.secondary)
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
        search.shadowTint = { HostStyle.faded(HostStyle.Chrome.shadow, 0.08) }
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
        let tint = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.80)
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder, attributes: [.foregroundColor: tint, .font: field.font ?? NSFont.systemFont(ofSize: 13)])
    }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: width.isFinite ? width : 420, height: 32)
    }

    override func placeContent() {
        let font = NSFont.systemFont(ofSize: 13 * hostEnvironment.textScale)
        if field.font != font, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.font = font
            updatePlaceholder()
        }
        let width = bounds.width - (refresh == nil ? 40 : 80)
        search.frame = NSRect(x: 0, y: 0, width: width, height: 32)
        place(magnifier, x: 12, y: 8.5, width: 15, height: 15)
        // SwiftUI centres the text system's line height, which can be
        // smaller than the cell's intrinsic height.
        let height = textLayout.defaultLineHeight(for: field.font ?? font)
        place(field, x: 35, y: (32 - height) / 2, width: width - 47, height: height)
        refresh?.frame = NSRect(x: width + 8, y: 0, width: 32, height: 32)
        options.frame = NSRect(x: bounds.width - 32, y: 0, width: 32, height: 32)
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
