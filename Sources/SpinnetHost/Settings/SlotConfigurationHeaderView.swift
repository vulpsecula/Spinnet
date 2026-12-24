import AppKit

final class SlotConfigurationHeaderView: PluginSheetRow {
    private let alias: AliasField

    init(draft: MenuItemConfigurationDraft, iconPicker: MenuItemIconPickerView) {
        alias = AliasField(text: draft.alias, placeholder: "", onChange: { draft.alias = $0 })
        let plugin = draft.manifest?.name ?? localized("Plugin unavailable")
        let subtitle = HostLabel(localized("Slot \(draft.slotIndex + 1) · \(plugin)"),
                                 style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        super.init([(iconPicker, .fixed(HostStyle.Settings.Control.lg)),
                    (PluginSheetStack([alias, subtitle], spacing: HostStyle.Settings.subtitleGap, fillsWidth: true), .remaining)],
                   spacing: HostStyle.Settings.Space.s3)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Configure Slot \(draft.slotIndex + 1)"))
        update(draft)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ draft: MenuItemConfigurationDraft) {
        alias.placeholderString = draft.selectedCommands.first?.title ?? localized("Follow Primary Action")
        if alias.currentEditor() == nil { alias.updateText(draft.alias) }
    }

    private final class AliasField: ConfigurationTextFieldView {
        private let spokenLabel = localized("Menu Item Alias")

        override init(text: String, placeholder: String, onChange: @escaping (String) -> Void) {
            super.init(text: text, placeholder: placeholder, onChange: onChange)
            let plainCell = AliasFieldCell(textCell: text)
            plainCell.isEditable = true
            plainCell.isSelectable = true
            plainCell.isBordered = false
            plainCell.isBezeled = false
            plainCell.drawsBackground = false
            plainCell.usesSingleLineMode = true
            plainCell.isScrollable = true
            plainCell.lineBreakMode = .byClipping
            plainCell.placeholderString = placeholder
            plainCell.setAccessibilityLabel(spokenLabel)
            cell = plainCell
            isBezeled = false
            drawsBackground = false
            setAccessibilityLabel(spokenLabel)
            spokenHelp = localized("Leave blank to follow the Primary Action automatically.")
            toolTip = spokenHelp
            hostEnvironmentDidChange()
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var hasBox: Bool { false }

        override var intrinsicContentSize: NSSize {
            let font = font ?? HostStyle.Settings.Font.pageTitle.nsFont(scale: hostEnvironment.textScale)
            return NSSize(width: super.intrinsicContentSize.width,
                          height: PluginSheetTypography.textLayout.defaultLineHeight(for: font))
        }

        override func hostEnvironmentDidChange() {
            font = HostStyle.Settings.Font.pageTitle.nsFont(scale: hostEnvironment.textScale)
            invalidateIntrinsicContentSize()
        }

        override func accessibilityLabel() -> String? { spokenLabel }

        @available(macOS, deprecated: 10.10)
        override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
            if attribute == .description { return spokenLabel }
            return super.accessibilityAttributeValue(attribute)
        }
    }

    private final class AliasFieldCell: NSTextFieldCell {
        override func drawingRect(forBounds rect: NSRect) -> NSRect {
            super.drawingRect(forBounds: rect.insetBy(dx: -2, dy: 0))
        }

        override func titleRect(forBounds rect: NSRect) -> NSRect {
            super.titleRect(forBounds: rect.insetBy(dx: -2, dy: 0))
        }

        override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                           delegate: Any?, event: NSEvent?) {
            super.edit(withFrame: rect.insetBy(dx: -2, dy: 0), in: controlView, editor: textObj,
                       delegate: delegate, event: event)
        }

        override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                             delegate: Any?, start selStart: Int, length selLength: Int) {
            super.select(withFrame: rect.insetBy(dx: -2, dy: 0), in: controlView, editor: textObj,
                         delegate: delegate, start: selStart, length: selLength)
        }
    }
}

final class SlotIconWell: HostView {
    private let image: MenuItemIconImageView
    private let wellSize: CGFloat
    private let radius: CGFloat
    private let fill: NSColor
    private let symbolSize: CGFloat

    var icon: MenuItemIcon {
        get { image.icon }
        set { if image.icon != newValue { image.icon = newValue } }
    }

    init(icon: MenuItemIcon, wellSize: CGFloat = 52, radius: CGFloat = 12,
         side: CGFloat = 30, symbolSize: CGFloat = 13,
         fill: NSColor = HostStyle.faded(.labelColor, 0.07), tint: NSColor = .controlAccentColor) {
        self.wellSize = wellSize
        self.radius = radius
        self.fill = fill
        self.symbolSize = symbolSize
        image = MenuItemIconImageView(icon: icon, side: side, symbolPointSize: symbolSize, tint: tint)
        super.init()
        addSubview(image)
        setAccessibilityElement(false)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: wellSize, height: wellSize) }

    override func layout() {
        super.layout()
        if icon.picture != nil {
            image.frame = bounds
        } else {
            let size = image.intrinsicContentSize
            // Round the trailing edge to center a symbol whose frame can
            // protrude past the well at larger Text Sizes.
            image.frame = NSRect(x: pixelRounded(bounds.midX + size.width / 2) - size.width,
                                 y: pixelRounded(bounds.midY + size.height / 2) - size.height,
                                 width: size.width, height: size.height)
        }
    }

    override func hostEnvironmentDidChange() {
        image.symbolPointSize = symbolSize * hostEnvironment.textScale
    }

    override func updateLayerColors() {
        layer?.backgroundColor = fill.cgColor
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
    }
}
