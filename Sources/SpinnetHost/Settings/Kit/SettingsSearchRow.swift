import AppKit

final class SettingsSearchRow: PrivacyLayoutView {
    let field: SettingsSearchField
    private let icon = HostIconView(.search, size: 14, color: HostStyle.Chrome.secondary)

    private var clear: PluginLibraryToolButton?
    /// Shows a button that clears the field while it holds text.
    var onClear: (() -> Void)? {
        didSet {
            guard clear == nil else { return }
            let button = PluginLibraryToolButton(icon: .circleX, label: localized("Clear Search"),
                                                 size: HostStyle.Settings.Control.xs, quiet: true) { [weak self] in
                guard let self else { return }
                field.stringValue = ""
                onClear?()
                window?.makeFirstResponder(field)
            }
            clear = button
            addSubview(button)
            refreshClear()
        }
    }

    func refreshClear() {
        clear?.isHidden = field.stringValue.isEmpty
        needsLayout = true
    }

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
        let textX = inset + iconSize + HostStyle.Settings.glyphGap
        var fieldWidth = max(1, width - textX - inset)
        if let clear, !clear.isHidden {
            let side = HostStyle.Settings.Control.xs, x = width - HostStyle.Settings.Space.s2 - side
            place(clear, x: x, y: (height - side) / 2, width: side, height: side, placing: placing)
            fieldWidth = max(1, x - HostStyle.Settings.glyphGap - textX)
        }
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

    private let prompt: String

    init(prompt: String) {
        self.prompt = prompt
        super.init(frame: .zero)
        cell = SettingsSearchFieldCell(textCell: "")
        isBordered = false
        isBezeled = false
        drawsBackground = false
        isEditable = true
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
        let extra = max(0, ceil(descent) - pixelRounded(descent))
        return displayLabel.size(forWidth: width).height - extra
    }

    override var stringValue: String {
        didSet { refreshLabel() }
    }

    /// The label draws the prompt in every state. A placeholder of the field's
    /// own would be drawn over it by the field editor.
    override func accessibilityPlaceholderValue() -> String? { prompt }

    override func becomeFirstResponder() -> Bool {
        defer { refreshLabel() }
        return super.becomeFirstResponder()
    }

    override func draw(_ dirtyRect: NSRect) {}

    override func layout() {
        super.layout()
        displayLabel.frame = NSRect(x: 0, y: 0, width: bounds.width,
                                    height: displayLabel.size(forWidth: bounds.width).height)
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        refreshLabel()
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        refreshLabel()
    }

    private func refreshLabel() {
        // The editor also holds text that an input method is still composing.
        let editor = currentEditor(), text = editor?.string ?? stringValue
        displayLabel.text = text.isEmpty ? prompt : text
        displayLabel.textColor = text.isEmpty ? promptColor : inputColor
        displayLabel.isHidden = editor != nil && !text.isEmpty
    }

}

private final class SettingsSearchFieldCell: NSTextFieldCell {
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
