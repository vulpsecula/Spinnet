import AppKit

/// A Settings pop-up: the chosen title (13 pt, the label colour) and an
/// 11-point up-down caret (secondary), 8 apart, on a size.control.sm (28)
/// rounded rectangle of radius.sm in system Liquid Glass (macOS 26 and
/// later; a quiet fill before), 12 in at the leading end and 8 at the
/// trailing end. A click opens a menu of the titles with a tick on the
/// chosen one. VoiceOver reads a pop-up button named `label` with the shown
/// title as its value.
final class SettingsCapsulePopUpButton: NSButton, HostEnvironmentReading {
    var titles: [String] { didSet { updateTitle() } }
    var selectedIndex: Int { didSet { updateTitle() } }
    /// What the closed button shows for an index, when it says more than
    /// the menu item (SwiftUI's selectedTitle); the menu title otherwise.
    var shownTitle: ((Int) -> String)? { didSet { updateTitle() } }
    var onSelect: (Int) -> Void

    private let titleLabel = HostLabel(color: HostStyle.Chrome.label)
    private var glass: NSView?
    private let caret = HostIconView(.caretUpDown, size: 11, color: HostStyle.Chrome.secondary)

    init(label: String, titles: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void) {
        self.titles = titles
        self.selectedIndex = selectedIndex
        self.onSelect = onSelect
        super.init(frame: .zero)
        title = ""
        isBordered = false
        focusRingType = .exterior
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
        addSubview(titleLabel)
        addSubview(caret)
        updateTitle()
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }
    override var isEnabled: Bool { didSet { refreshColors() } }
    override var intrinsicContentSize: NSSize {
        NSSize(width: 12 + titleLabel.intrinsicContentSize.width + 8 + caret.size + 8, height: HostStyle.Settings.Control.sm)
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
        let width = min(size.width, max(0, bounds.width - 39))
        titleLabel.frame = NSRect(x: 12, y: (bounds.height - size.height) / 2, width: width, height: size.height)
        caret.frame = NSRect(x: 12 + width + 8, y: (bounds.height - caret.size) / 2, width: caret.size, height: caret.size)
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

    /// The menu opens as the button is pressed, as SwiftUI's menu does, so
    /// one press, drag and release chooses an item.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        _ = presentMenu()
    }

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
        // The disabled SwiftUI menu fades each part to half strength.
        let opacity = isEnabled ? 1.0 : 0.5
        titleLabel.textColor = HostStyle.faded(HostStyle.Chrome.label, opacity)
        caret.color = HostStyle.faded(HostStyle.Chrome.secondary, opacity)
        glass?.alphaValue = opacity
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = glass == nil ? HostStyle.faded(HostStyle.Chrome.well(0.07), opacity).cgColor : nil
        }
    }

    /// Builds the menu fresh so its titles and selection match the button.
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
        guard window != nil, let menu = selectionMenu() else { return false }
        return menu.popUp(positioning: nil, at: NSPoint(x: bounds.minX, y: bounds.maxY + 2), in: self)
    }

    private func select(_ index: Int) {
        guard isEnabled, titles.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
        NSAccessibility.post(element: self, notification: .valueChanged)
        onSelect(index)
    }
}
