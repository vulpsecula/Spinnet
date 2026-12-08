import AppKit
import QuartzCore

/// The inset sidebar card and its keyboard navigation.
final class SettingsNavigationView: HostView {
    let buttons: [SettingsNavigationButton]
    let statusBar: SettingsTriggerStatusBarView
    private let title = HostLabel("Spinnet", style: HostTextStyle(size: 17, weight: .bold), color: HostStyle.Chrome.label)
    private let chrome = SettingsRoundedChrome(radius: 14, highlightEnd: 0.02)
    private let content = HostView()

    init(statusBar: SettingsTriggerStatusBarView, onSelect: @escaping (SettingsPage) -> Void) {
        buttons = SettingsPage.allCases.map { page in
            SettingsNavigationButton(page: page) { onSelect(page) }
        }
        self.statusBar = statusBar
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Settings Navigation"))
        setAccessibilityChildren([title] + buttons.map { $0 as NSView } + [statusBar])
        layer?.addSublayer(chrome)
        content.layer?.cornerRadius = 14
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        addSubview(content)
        title.tracking = -0.25
        title.accessibilityKind = .heading
        content.addSubview(title)
        buttons.forEach(content.addSubview)
        content.addSubview(statusBar)
        for (button, next) in zip(buttons, buttons.dropFirst()) { button.nextKeyView = next }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsDidChange),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        withoutLayerActions { chrome.resize(to: bounds) }
        content.frame = bounds
        let size = title.intrinsicContentSize
        title.frame = NSRect(x: 20, y: pixelRounded(46 + (26 - size.height) / 2), width: size.width, height: size.height)
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: 10, y: 84 + 34 * index, width: 184, height: 32)
        }
        statusBar.frame = NSRect(x: 0, y: bounds.height - 42, width: bounds.width, height: 42)
    }

    override func updateLayerColors() {
        withoutLayerActions {
            chrome.setFill(HostStyle.Chrome.sidebarTop, HostStyle.Chrome.sidebarBottom)
            chrome.setHighlight(HostStyle.Chrome.highlight)
            chrome.setBorder(HostStyle.increaseContrast ? HostStyle.quietFill(0.4) : HostStyle.Chrome.line(0.10))
            chrome.setShadow(HostStyle.Chrome.shadow, opacity: 0.08, radius: 9, down: 6)
        }
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role { return NSAccessibility.Role.group.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }

    @objc private func displayOptionsDidChange() { refreshLayerColors() }
}

final class SettingsNavigationButton: NSButton, HostEnvironmentReading {
    let page: SettingsPage
    private let onSelect: () -> Void
    private let label: HostLabel
    private let icon: HostIconView
    private let artwork = HostView()
    private let chrome = SettingsRoundedChrome(radius: 9, highlightEnd: 0.12)
    private let selection = SettingsRoundedChrome(radius: 9, highlightEnd: 0.12)
    private var hover = false
    private var tracking: NSTrackingArea?
    private var selected: Bool

    init(page: SettingsPage, isSelected: Bool = false, onSelect: @escaping () -> Void) {
        self.page = page
        self.onSelect = onSelect
        selected = isSelected
        label = HostLabel(page.title, style: HostTextStyle(size: 13, weight: isSelected ? .semibold : .medium))
        icon = HostIconView(page.phosphorIcon, size: 17)
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(activate)) { [weak self] in self?.refreshColors() }
        focusRingType = .none
        setAccessibilityLabel(page.title)
        setAccessibilityIdentifier(page.accessibilityIdentifier.rawValue)
        setAccessibilityHelp(localized("Show \(page.title) settings."))
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        label.minimumScaleFactor = 0.75
        label.fontSizingIncrement = 0.25
        artwork.layer?.addSublayer(chrome)
        artwork.layer?.addSublayer(selection)
        addSubview(artwork)
        artwork.addSubview(icon)
        artwork.addSubview(label)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor && isEnabled }
    override var intrinsicContentSize: NSSize { NSSize(width: 184, height: 32) }

    func setSelected(_ selected: Bool, animated: Bool) {
        guard self.selected != selected else { return }
        let opacity = selection.presentation()?.opacity ?? selection.opacity
        self.selected = selected
        refreshColors()
        needsLayout = true
        if animated, let animation = HostMotion.settle.animation(keyPath: "opacity") as? CABasicAnimation {
            animation.fromValue = opacity
            selection.add(animation, forKey: "selection")
        } else {
            selection.removeAnimation(forKey: "selection")
        }
    }

    override func layout() {
        super.layout()
        artwork.frame = bounds
        withoutLayerActions {
            chrome.resize(to: artwork.bounds)
            selection.resize(to: artwork.bounds)
        }
        icon.frame = NSRect(x: 10, y: pixelRounded((bounds.height - 17) / 2), width: 17, height: 17)
        let width = max(0, min(label.intrinsicContentSize.width, bounds.width - 47))
        let height = settingsLabelHeight(label, width: width)
        label.frame = NSRect(x: 37, y: pixelRounded((bounds.height - height) / 2), width: width, height: height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        hostEnvironmentDidChange()
    }
    func hostEnvironmentDidChange() { needsLayout = true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
    }
    // SwiftUI's onHover follows the pointer whichever window is key.
    override func mouseEntered(with event: NSEvent) { hover = true; refreshColors() }
    override func mouseExited(with event: NSEvent) { hover = false; refreshColors() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.button.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { selected ? localized("Selected") : localized("Not selected") }

    override func accessibilityFrame() -> NSRect {
        guard !selected, let window else { return settingsAccessibilityFrame }
        let height = max(icon.frame.height, label.frame.height)
        let rect = NSRect(x: 10, y: min(icon.frame.minY, label.frame.minY),
                          width: max(0, bounds.width - 20), height: height)
        return window.convertToScreen(artwork.convert(rect, to: nil))
    }

    @objc private func activate() {
        window?.makeFirstResponder(self)
        onSelect()
    }

    private func refreshColors() {
        label.style.weight = selected ? .semibold : .medium
        label.textColor = selected ? .white : HostStyle.Chrome.label
        icon.color = selected ? .white : HostStyle.accent
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                let colors = HostStyle.accentGradient
                selection.setFill(colors.top, colors.bottom)
                selection.setHighlight(NSColor(white: 1, alpha: 0.22))
                selection.setShadow(HostStyle.accentShadow, opacity: 0.26, radius: 3, down: 2)
                // The artwork is flipped inside an unflipped button.
                selection.shadowOffset.height = 2
                selection.opacity = selected ? 1 : 0
                chrome.setFill(HostStyle.Chrome.well(isHighlighted ? 0.10 : hover ? 0.05 : 0))
            }
        }
    }
}

/// A continuous rounded fill, with an inset top highlight and inner hairline.
final class SettingsRoundedChrome: CALayer {
    private let radius: CGFloat
    private let fill = CAGradientLayer()
    private let highlight = CAGradientLayer()
    private let highlightMask = CAShapeLayer()
    private let border = CAShapeLayer()

    init(radius: CGFloat, highlightEnd: CGFloat = 0) {
        self.radius = radius
        super.init()
        for gradient in [fill, highlight] {
            gradient.startPoint = CGPoint(x: 0.5, y: 0)
            gradient.endPoint = CGPoint(x: 0.5, y: 1)
        }
        fill.cornerRadius = radius
        fill.cornerCurve = .continuous
        fill.masksToBounds = true
        addSublayer(fill)
        highlight.endPoint.y = highlightEnd
        highlightMask.fillRule = .evenOdd
        highlight.mask = highlightMask
        addSublayer(highlight)
        border.fillColor = nil
        border.lineWidth = 0.5
        addSublayer(border)
    }

    override init(layer: Any) {
        radius = (layer as? SettingsRoundedChrome)?.radius ?? 0
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func resize(to rect: NSRect) {
        frame = rect
        fill.frame = bounds
        highlight.frame = bounds
        highlightMask.frame = bounds
        let outer = StageGlassView.outline(in: bounds, radius: radius)
        let ring = CGMutablePath()
        ring.addPath(outer)
        ring.addPath(StageGlassView.outline(in: bounds.insetBy(dx: 1, dy: 1), radius: radius - 1))
        highlightMask.path = ring
        border.frame = bounds
        border.path = StageGlassView.outline(in: bounds.insetBy(dx: 0.25, dy: 0.25), radius: radius - 0.25)
        shadowPath = outer
    }

    func setFill(_ top: NSColor, _ bottom: NSColor? = nil) {
        fill.colors = [top.cgColor, (bottom ?? top).cgColor]
    }

    func setHighlight(_ color: NSColor) {
        let top = color.cgColor
        highlight.colors = [top, top.copy(alpha: 0) ?? NSColor.clear.cgColor]
    }

    func setBorder(_ color: NSColor) { border.strokeColor = color.cgColor }

    func setShadow(_ color: NSColor, opacity: Float, radius: CGFloat, down: CGFloat) {
        shadowColor = color.cgColor
        shadowOpacity = opacity
        shadowRadius = radius
        shadowOffset = CGSize(width: 0, height: -down)
    }
}
