import AppKit

/// The text field shared by Plugin Settings and Configuration Sheets, drawn
/// as the Fields boards draw it: a 28-high quiet fill of radius 10 with its
/// text 10 in and no border (ConfigurationFieldBox).
class ConfigurationTextFieldView: NSTextField, NSTextFieldDelegate, PluginSheetMeasuring, HostEnvironmentReading {
    var onChange: (String) -> Void
    private let hint: String
    var spokenHelp: String?
    /// The typing ended: Return, Tab or a click elsewhere.
    var onCommit: () -> Void = {}
    /// A 1-point edge that says something about what the field holds.
    var edgeColor: NSColor? {
        didSet {
            (cell as? ConfigurationFieldBoxCell)?.edgeColor = edgeColor
            needsDisplay = true
        }
    }

    init(text: String, placeholder: String, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        hint = placeholder
        super.init(frame: .zero)
        configure(text: text)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func makeCell(text: String) -> ConfigurationFieldBoxCell { ConfigurationFieldBoxCell(textCell: text) }

    private func configure(text: String) {
        cell = makeCell(text: text)
        isEditable = true
        isSelectable = true
        isBezeled = false
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 13)
        lineBreakMode = .byClipping
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        placeholderString = hint
        stringValue = text
        delegate = self
    }

    /// Whether the field may have a ring. One set as plain text has no box to ring.
    var hasBox: Bool { true }

    override func becomeFirstResponder() -> Bool {
        // Set each time: the ring belongs to the cell, which a subclass replaces.
        if hasBox { ringAmongSeveralFields() } else { focusRingType = .none }
        return super.becomeFirstResponder()
    }

    func updateText(_ text: String) {
        let editor = currentEditor() as? NSTextView
        guard editor?.hasMarkedText() != true, (editor?.string ?? stringValue) != text else { return }
        updateConfigurationFieldText(self, editor: editor, text: text)
    }

    func controlTextDidChange(_ notification: Notification) { onChange(stringValue) }
    func controlTextDidEndEditing(_ notification: Notification) { onCommit() }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if let font {
            size.height = ConfigurationFieldBox.height(for: font)
        }
        return size
    }

    func size(forWidth width: CGFloat) -> NSSize {
        let size = intrinsicContentSize
        return NSSize(width: !width.isFinite ? size.width : width, height: size.height)
    }

    func firstBaseline(forWidth width: CGFloat) -> CGFloat {
        firstBaselineOffsetFromTop - (super.intrinsicContentSize.height - size(forWidth: width).height) / 2
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        font = HostStyle.TextStyle.body.nsFont(scale: hostEnvironment.textScale)
        invalidateIntrinsicContentSize()
    }

    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityHelp() -> String? { spokenHelp ?? toolTip }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .help { return accessibilityHelp() }
        return super.accessibilityAttributeValue(attribute)
    }
}


extension NSTextField {
    /// A ring says which of a sheet's fields is in use. In the only one the
    /// caret is enough (DESIGN.md, "Fields").
    func ringAmongSeveralFields() {
        func fields(in view: NSView) -> Int {
            guard !view.isHidden else { return 0 }
            return view.subviews.reduce((view as? NSTextField)?.isEditable == true ? 1 : 0) { $0 + fields(in: $1) }
        }
        focusRingType = fields(in: window?.contentView ?? self) > 1 ? .exterior : .none
    }
}

/// Keep a model update visible while AppKit has a field editor installed.
func updateConfigurationFieldText(_ field: NSTextField, editor: NSTextView?, text: String) {
    let selection = editor?.selectedRange()
    field.stringValue = text
    guard let editor, editor.string != text else { return }
    editor.string = text
    if let selection {
        let length = (text as NSString).length
        let start = min(length, selection.location)
        editor.setSelectedRange(NSRange(location: start, length: min(selection.length, length - start)))
    }
}


/// The Fields boards' text field: a quiet fill of radius 10 (the field
/// radius), at least 28 high, its text 10 in and centred; under Increase
/// Contrast a 1-point border of the label colour at 40%. The focus ring
/// follows the box's rounded shape.
enum ConfigurationFieldBox {
    static let textInset: CGFloat = 10

    static func height(for font: NSFont) -> CGFloat {
        max(PluginUIStyle.fieldHeight, PluginSheetTypography.textLayout.defaultLineHeight(for: font) + 8)
    }

    static func path(in rect: NSRect) -> NSBezierPath {
        let radius = min(PluginUIStyle.fieldRadius, rect.height / 2)
        return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    static func drawBox(in rect: NSRect, of view: NSView, edge: NSColor? = nil) {
        PluginUIStyle.quietFill(dark: view.effectiveAppearance.isDark).setFill()
        path(in: rect).fill()
        guard let color = edge ?? (HostStyle.increaseContrast ? HostStyle.quietFill(0.4) : nil) else { return }
        color.setStroke()
        let border = path(in: rect.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()
    }

    /// The text's rect inside `rect`: 10 in at each side (plus the trailing
    /// room a control inside the box takes), centred on the box's line.
    static func textRect(in rect: NSRect, font: NSFont?, trailing: CGFloat) -> NSRect {
        let line = font.map { PluginSheetTypography.textLayout.defaultLineHeight(for: $0) } ?? rect.height
        // The cell sets its glyphs 2 inside the rect it draws in.
        let inset = textInset - 2
        return NSRect(x: rect.minX + inset, y: rect.minY + ((rect.height - line) / 2).rounded(.down),
                      width: max(0, rect.width - 2 * inset - trailing), height: min(line, rect.height))
    }
}

class ConfigurationFieldBoxCell: NSTextFieldCell {
    /// Room kept at the trailing edge for a control inside the box.
    var trailingInset: CGFloat = 0
    var edgeColor: NSColor?

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        ConfigurationFieldBox.drawBox(in: cellFrame, of: controlView, edge: edgeColor)
        drawInterior(withFrame: cellFrame, in: controlView)
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: ConfigurationFieldBox.textRect(in: rect, font: font, trailing: trailingInset))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect { drawingRect(forBounds: rect) }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                     delegate: delegate, start: selStart, length: selLength)
    }

    override func focusRingMaskBounds(forFrame cellFrame: NSRect, in controlView: NSView) -> NSRect { cellFrame }

    override func drawFocusRingMask(withFrame cellFrame: NSRect, in controlView: NSView) {
        ConfigurationFieldBox.path(in: cellFrame).fill()
    }
}

/// ConfigurationFieldBoxCell for a secure field.
final class ConfigurationSecureFieldBoxCell: NSSecureTextFieldCell {
    var trailingInset: CGFloat = 0
    var edgeColor: NSColor?

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        ConfigurationFieldBox.drawBox(in: cellFrame, of: controlView, edge: edgeColor)
        drawInterior(withFrame: cellFrame, in: controlView)
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: ConfigurationFieldBox.textRect(in: rect, font: font, trailing: trailingInset))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect { drawingRect(forBounds: rect) }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj,
                     delegate: delegate, start: selStart, length: selLength)
    }

    override func focusRingMaskBounds(forFrame cellFrame: NSRect, in controlView: NSView) -> NSRect { cellFrame }

    override func drawFocusRingMask(withFrame cellFrame: NSRect, in controlView: NSView) {
        ConfigurationFieldBox.path(in: cellFrame).fill()
    }
}
