import AppKit
import QuartzCore

/// Settings Navigation: the page list on the window's native sidebar
/// (system Liquid Glass on macOS 26 and later, the sidebar material
/// before), under the 52-point header that holds the window buttons, with
/// the trigger summary card at its foot.
final class SettingsNavigationView: HostView {
    let buttons: [SettingsNavigationButton]
    let statusBar: SettingsTriggerStatusBarView
    private let title = HostLabel("Spinnet", style: HostStyle.Settings.Font.cta, color: HostStyle.Chrome.label)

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
        title.tracking = -0.2
        title.accessibilityKind = .heading
        addSubview(title)
        buttons.forEach(addSubview)
        addSubview(statusBar)
        for (button, next) in zip(buttons, buttons.dropFirst()) { button.nextKeyView = next }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s2_5
        let header = HostStyle.Settings.headerHeight
        let size = title.intrinsicContentSize
        title.frame = NSRect(x: inset + 10, y: header + 4, width: size.width, height: size.height)
        let rowHeight = HostStyle.Settings.Control.sm
        let top = pixelRounded(title.frame.maxY + HostStyle.Settings.Space.s3)
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: inset, y: top + (rowHeight + HostStyle.Settings.Space.s1) * CGFloat(index),
                                  width: max(0, bounds.width - 2 * inset), height: rowHeight)
        }
        let foot = statusBar.intrinsicContentSize.height
        statusBar.frame = NSRect(x: inset, y: bounds.height - inset - foot, width: max(0, bounds.width - 2 * inset), height: foot)
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role { return NSAccessibility.Role.group.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }
}

final class SettingsNavigationButton: NSButton, HostEnvironmentReading {
    let page: SettingsPage
    private let onSelect: () -> Void
    private let label: HostLabel
    private let icon: HostIconView
    private let artwork = HostView()
    private let chrome = SettingsRoundedChrome(radius: HostStyle.Settings.Radius.xs)
    private let selection = SettingsRoundedChrome(radius: HostStyle.Settings.Radius.xs)
    private var hover = false
    private var tracking: NSTrackingArea?
    private var selected: Bool

    init(page: SettingsPage, isSelected: Bool = false, onSelect: @escaping () -> Void) {
        self.page = page
        self.onSelect = onSelect
        selected = isSelected
        label = HostLabel(page.title, style: isSelected ? HostStyle.Settings.Font.bodyStrong : HostStyle.Settings.Font.body)
        icon = HostIconView(page.phosphorIcon, size: 17)
        if page.showsSpinnetMark { icon.templateImage = SpinnetMark.templateImage(side: 17) }
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(activate)) { [weak self] in self?.refreshColors() }
        focusRingType = .none
        setAccessibilityLabel(page.title)
        setAccessibilityIdentifier(page.accessibilityIdentifier.rawValue)
        setAccessibilityHelp(localized("Show \(page.title) settings."))
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        label.minimumScaleFactor = 0.8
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
    override var intrinsicContentSize: NSSize { NSSize(width: 180, height: HostStyle.Settings.Control.sm) }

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
                selection.setFill(HostStyle.accent)
                selection.opacity = selected ? 1 : 0
                chrome.setFill(HostStyle.Chrome.well(isHighlighted ? 0.10 : hover ? 0.06 : 0))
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
        resizeBorder()
        shadowPath = outer
    }

    func setFill(_ top: NSColor, _ bottom: NSColor? = nil) {
        fill.colors = [top.cgColor, (bottom ?? top).cgColor]
    }

    func setHighlight(_ color: NSColor) {
        let top = color.cgColor
        highlight.colors = [top, top.copy(alpha: 0) ?? NSColor.clear.cgColor]
    }

    func setBorder(_ color: NSColor, width: CGFloat = HostStyle.Settings.hairline) {
        border.strokeColor = color.cgColor
        if border.lineWidth != width {
            border.lineWidth = width
            resizeBorder()
        }
    }

    private func resizeBorder() {
        let inset = border.lineWidth / 2
        border.path = StageGlassView.outline(in: bounds.insetBy(dx: inset, dy: inset), radius: radius - inset)
    }

    func setShadow(_ color: NSColor, opacity: Float, radius: CGFloat, down: CGFloat) {
        shadowColor = color.cgColor
        shadowOpacity = opacity
        shadowRadius = radius
        shadowOffset = CGSize(width: 0, height: -down)
    }
}
