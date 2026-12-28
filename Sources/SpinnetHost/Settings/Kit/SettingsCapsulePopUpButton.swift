import AppKit

final class SettingsCapsulePopUpButton: NSButton, HostEnvironmentReading {
    var titles: [String] { didSet { updateTitle() } }
    var selectedIndex: Int { didSet { updateTitle() } }
    var shownTitle: ((Int) -> String)? { didSet { updateTitle() } }
    var onSelect: (Int) -> Void
    /// As wide as its widest title, for a place where the others must not move.
    var keepsWidth = false { didSet { invalidateIntrinsicContentSize() } }
    var presents: ((NSView) -> Void)?
    var icon: NSImage? {
        didSet {
            iconView.image = icon
            iconView.isHidden = icon == nil
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }
    var glyph: LucideIcon? {
        didSet {
            warning?.removeFromSuperview()
            warning = glyph.map { HostIconView($0, size: 14, color: HostStyle.Status.needsAttention) }
            warning.map(addSubview)
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    private let iconView = NSImageView()
    private var warning: HostIconView?
    private static let iconSide: CGFloat = 18
    private let titleLabel = HostLabel(color: HostStyle.Chrome.label)
    private var glass: NSView?
    private let caret = HostIconView(.chevronsUpDown, size: 12, color: HostStyle.Chrome.secondary)

    init(label: String, titles: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void) {
        self.titles = titles
        self.selectedIndex = selectedIndex
        self.onSelect = onSelect
        super.init(frame: .zero)
        title = ""
        isBordered = false
        focusRingType = .none
        setButtonType(.momentaryChange)
        target = self
        action = #selector(openMenu)
        wantsLayer = true
        layer?.cornerRadius = HostStyle.Settings.Radius.sm
        layer?.cornerCurve = .continuous
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = HostStyle.Settings.Radius.sm
            if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
            addSubview(glass)
            self.glass = glass
        }
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setAccessibilityElement(true)
        setAccessibilityRole(.popUpButton)
        setAccessibilityLabel(label)
        setAccessibilityChildren([])
        titleLabel.accessibilityKind = .hidden
        titleLabel.lineLimit = 1
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.setAccessibilityElement(false)
        iconView.isHidden = true
        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(caret)
        answerPointer(.quiet(), above: glass)
        updateTitle()
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }
    override var isEnabled: Bool { didSet { refreshColors(); pointerFeedback?.refresh() } }
    override var intrinsicContentSize: NSSize {
        let title = keepsWidth ? widestTitle : titleLabel.intrinsicContentSize.width
        return NSSize(width: textX + title + 8 + caret.size + 8, height: HostStyle.Settings.Control.sm)
    }

    private var widestTitle: CGFloat {
        let font = titleLabel.style.nsFont(scale: hostEnvironment.textScale)
        return titles.indices.map { NSAttributedString(string: shownTitle?($0) ?? titles[$0], attributes: [.font: font]).size().width }
            .max()?.rounded(.up) ?? 0
    }

    private var textX: CGFloat {
        if icon != nil { return 8 + Self.iconSide + 8 }
        return warning.map { 8 + $0.size + HostStyle.Settings.glyphGap } ?? 12
    }

    override func draw(_ dirtyRect: NSRect) {}
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { capsulePath.fill() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard capsulePath.contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) == nil ? nil : self
    }

    override func layout() {
        super.layout()
        glass?.frame = bounds
        let size = titleLabel.intrinsicContentSize
        let caretX = bounds.width - 8 - caret.size
        iconView.frame = NSRect(x: 8, y: (bounds.height - Self.iconSide) / 2, width: Self.iconSide, height: Self.iconSide)
        if let warning {
            warning.frame = NSRect(x: 8, y: (bounds.height - warning.size) / 2, width: warning.size, height: warning.size)
        }
        titleLabel.frame = NSRect(x: textX, y: (bounds.height - size.height) / 2,
                                  width: min(size.width, max(0, caretX - 8 - textX)), height: size.height)
        caret.frame = NSRect(x: caretX, y: (bounds.height - caret.size) / 2, width: caret.size, height: caret.size)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        hostEnvironmentDidChange()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { hostEnvironmentDidChange() }
    }

    func hostEnvironmentDidChange() {
        titleLabel.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pointerFeedback?.follow(event)
        _ = presentMenu()
    }

    override func mouseUp(with event: NSEvent) { pointerFeedback?.follow(event) }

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
    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    private var capsulePath: NSBezierPath {
        let radius = HostStyle.Settings.Radius.sm
        return NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
    }

    private func updateTitle() {
        titleLabel.text = titles.indices.contains(selectedIndex) ? shownTitle?(selectedIndex) ?? titles[selectedIndex] : ""
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private func refreshColors() {
        let opacity = isEnabled ? 1.0 : 0.45
        titleLabel.textColor = HostStyle.faded(HostStyle.Chrome.label, opacity)
        caret.color = HostStyle.faded(HostStyle.Chrome.secondary, opacity)
        glass?.alphaValue = opacity
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = glass == nil ? HostStyle.faded(HostStyle.Chrome.well(0.07), opacity).cgColor : nil
        }
    }

    func selectionMenu() -> NSMenu? {
        guard isEnabled, !titles.isEmpty else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, title) in titles.enumerated() {
            let item = HostMenuItem(title) { [weak self] in self?.select(index) }
            item.state = index == selectedIndex ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    @objc private func openMenu() { _ = presentMenu() }

    private func presentMenu() -> Bool {
        if let presents {
            guard window != nil, isEnabled else { return false }
            presents(self)
            return true
        }
        guard window != nil, let menu = selectionMenu() else { return false }
        return popUpMenuBelow(menu)
    }

    private func select(_ index: Int) {
        guard isEnabled, titles.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
        NSAccessibility.post(element: self, notification: .valueChanged)
        onSelect(index)
    }
}
