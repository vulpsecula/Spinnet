import AppKit

/// A search field in its quiet pill, with the magnifying glass 4 from the
/// text (DESIGN.md, the grid).
final class SettingsSearchRow: PrivacyLayoutView {
    let field: SettingsSearchField
    private let icon = HostIconView(.magnifyingGlass, size: 14, color: HostStyle.Chrome.secondary)

    init(prompt: String) {
        field = SettingsSearchField(prompt: prompt)
        super.init()
        addSubview(icon)
        addSubview(field)
        layer?.cornerRadius = HostStyle.Settings.Control.sm / 2
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 200, height: HostStyle.Settings.Control.sm)
    }

    override func updateLayerColors() { layer?.backgroundColor = HostStyle.Settings.fill.cgColor }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let height = HostStyle.Settings.Control.sm
        let inset = HostStyle.Settings.Space.s3
        let iconSize = icon.size
        place(icon, x: inset, y: (height - iconSize) / 2, width: iconSize, height: iconSize, placing: placing)
        // The search glyph sits 4 from the placeholder (DESIGN.md, the grid).
        let textX = inset + iconSize + HostStyle.Settings.glyphGap
        let fieldWidth = max(1, width - textX - inset)
        let textHeight = field.textHeight(width: fieldWidth)
        place(field, x: textX, y: pixelRounded((height - textHeight) / 2), width: fieldWidth,
              height: textHeight, placing: placing)
        return height
    }
}

final class SettingsSearchField: HostPlainTextField, HostEnvironmentReading {
    private let displayLabel = HostLabel(style: HostTextStyle(size: 13))
    private let inputColor = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.98, darkAlpha: 0.98)
    private let promptColor = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.8)

    init(prompt: String) {
        super.init(frame: .zero)
        cell = SettingsSearchFieldCell(textCell: "")
        isBordered = false
        isBezeled = false
        drawsBackground = false
        isEditable = true
        placeholderString = prompt
        cell?.isScrollable = true
        cell?.wraps = false
        setAccessibilityElement(true)
        displayLabel.accessibilityKind = .hidden
        displayLabel.lineLimit = 1
        addSubview(displayLabel)
        textColor = inputColor
        refreshLabel()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.textField.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        font = HostTextStyle(size: 13).nsFont(scale: hostEnvironment.textScale)
        displayLabel.hostEnvironmentDidChange()
        superview?.needsLayout = true
    }

    func textHeight(width: CGFloat) -> CGFloat {
        let descent = -(font?.descender ?? 0)
        // A plain text field rounds its descender to the pixel grid. A
        // HostLabel reserves the full descender for wrapping text.
        let extra = max(0, ceil(descent) - pixelRounded(descent))
        return displayLabel.size(forWidth: width).height - extra
    }

    override var stringValue: String {
        didSet { refreshLabel() }
    }

    override func draw(_ dirtyRect: NSRect) {}

    override func layout() {
        super.layout()
        displayLabel.frame = NSRect(x: 0, y: 0, width: bounds.width,
                                    height: displayLabel.size(forWidth: bounds.width).height)
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        displayLabel.isHidden = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        refreshLabel()
        displayLabel.isHidden = false
    }

    private func refreshLabel() {
        displayLabel.text = stringValue.isEmpty ? placeholderString ?? "" : stringValue
        displayLabel.textColor = stringValue.isEmpty ? promptColor : inputColor
    }

}

private final class SettingsSearchFieldCell: NSTextFieldCell {
    // SwiftUI's plain field draws its text from its leading edge.
    private func textFrame(_ frame: NSRect) -> NSRect {
        NSRect(x: frame.minX - 2, y: frame.minY, width: frame.width + 4, height: frame.height)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: textFrame(rect), in: controlView, editor: textObj, delegate: delegate,
                     start: selStart, length: selLength)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: textFrame(rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }
}
