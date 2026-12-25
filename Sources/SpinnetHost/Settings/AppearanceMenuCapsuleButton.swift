import AppKit

/// The Menu Font choosers.
final class AppearanceMenuCapsuleButton: NSButton, HostEnvironmentReading {
    var selectedIndex: Int {
        didSet {
            guard oldValue != selectedIndex else { return }
            updateTitle()
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }

    /// How an item of the open menu looks, such as a typeface in itself; its
    /// title otherwise. Asked for only as the menu opens.
    var preview: ((Int) -> NSAttributedString)?

    private let titles: [String]
    private let onSelect: (Int) -> Void
    private let titleLabel = HostLabel(style: HostStyle.Settings.Font.bodyRegular)
    private let caret = HostIconView(.chevronsUpDown, size: 12)

    init(label: String, titles: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void) {
        self.titles = titles
        self.selectedIndex = selectedIndex
        self.onSelect = onSelect
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(openMenu))
        setAccessibilityRole(.popUpButton)
        setAccessibilityLabel(label)
        titleLabel.accessibilityKind = .hidden
        titleLabel.lineLimit = 1
        addSubview(titleLabel)
        addSubview(caret)
        updateTitle()
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: 2 * HostStyle.Settings.popUpPadding + titleLabel.size(forWidth: 0).width + HostStyle.Settings.popUpGap + caret.size,
               height: max(HostStyle.Settings.Control.sm, titleLabel.intrinsicContentSize.height + HostStyle.Settings.Space.s2))
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = HostStyle.Settings.Radius.sm
        let padding = HostStyle.Settings.popUpPadding
        let caretX = bounds.maxX - padding - caret.size
        let available = max(0, caretX - HostStyle.Settings.popUpGap - padding)
        let size = titleLabel.size(forWidth: available)
        titleLabel.frame = NSRect(x: padding, y: pixelRounded(bounds.midY - size.height / 2),
                                  width: min(size.width, available), height: size.height)
        caret.frame = NSRect(x: caretX, y: pixelRounded(bounds.midY - caret.size / 2),
                             width: caret.size, height: caret.size)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        hostEnvironmentDidChange()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    func hostEnvironmentDidChange() {
        titleLabel.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override var isEnabled: Bool { didSet { refreshColors() } }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { settingsCapsule(bounds).fill() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard settingsCapsule(bounds, radius: HostStyle.Settings.Radius.sm).contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) == nil ? nil : self
    }

    override func mouseDown(with event: NSEvent) { _ = presentMenu() }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " {
            if !event.isARepeat { openMenu() }
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool { presentMenu() }
    override func accessibilityPerformShowMenu() -> Bool { presentMenu() }
    override func accessibilityValue() -> Any? { titleLabel.text }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .enabled: return NSNumber(value: isEnabled)
        case .value: return accessibilityValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    private func updateTitle() {
        titleLabel.text = titles.indices.contains(selectedIndex) ? titles[selectedIndex] : ""
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private func refreshColors() {
        let opacity = isEnabled ? 1.0 : 0.5
        titleLabel.textColor = HostStyle.faded(HostStyle.Chrome.label, opacity)
        caret.color = HostStyle.faded(HostStyle.Chrome.secondary, opacity)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                layer?.backgroundColor = HostStyle.Settings.buttonGlass.0.cgColor
                layer?.borderColor = HostStyle.Settings.cardLine.cgColor
                layer?.borderWidth = HostStyle.Settings.hairline
            }
        }
    }

    func selectionMenu() -> NSMenu? {
        guard isEnabled else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, title) in titles.enumerated() {
            let item = HostMenuItem(title) { [weak self] in self?.select(index) }
            item.state = index == selectedIndex ? .on : .off
            if let preview { item.attributedTitle = preview(index) }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func openMenu() { _ = presentMenu() }

    private func presentMenu() -> Bool {
        guard window != nil, let menu = selectionMenu() else { return false }
        return popUpMenuBelow(menu)
    }

    private func select(_ index: Int) {
        guard isEnabled, index != selectedIndex else { return }
        selectedIndex = index
        onSelect(index)
    }
}
