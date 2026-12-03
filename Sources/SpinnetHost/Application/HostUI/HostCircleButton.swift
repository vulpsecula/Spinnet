import AppKit
import QuartzCore

/// A 28-point circle on a quiet fill (the label colour at 0.07, 0.12
/// under the pointer) with a 15-point secondary glyph, or on the accent
/// with a white glyph when on. A change of isOn animates with HostMotion.settle.
final class HostCircleButton: NSButton {
    var icon: PhosphorIcon { didSet { glyph.icon = icon } }
    /// What VoiceOver calls it.
    var label: String { didSet { toolTip = help ?? label } }
    /// The tooltip and VoiceOver help; the label when nil.
    var help: String? { didSet { toolTip = help ?? label } }
    /// Reported to VoiceOver as selected.
    var isOn = false {
        didSet {
            guard oldValue != isOn else { return }
            refreshColors(animated: window != nil)
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
    var actionHandler: () -> Void

    private let glyph: HostIconView
    private var hoverArea: NSTrackingArea?
    private var isHovered = false

    init(icon: PhosphorIcon, label: String, help: String? = nil, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.help = help
        actionHandler = action
        glyph = HostIconView(icon, size: 15, color: .secondaryLabelColor)
        super.init(frame: .zero)
        title = ""
        isBordered = false
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        setButtonType(.momentaryChange)
        target = self
        self.action = #selector(performHostAction)
        toolTip = help ?? label
        wantsLayer = true
        layer?.cornerRadius = HostStyle.titleBarButton / 2
        addSubview(glyph)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: HostStyle.titleBarButton, height: HostStyle.titleBarButton)
    }

    override var isEnabled: Bool {
        didSet {
            if !isEnabled { isHovered = false }
            alphaValue = isEnabled ? 1 : 0.45
            refreshColors()
        }
    }

    override func layout() {
        super.layout()
        let size = glyph.intrinsicContentSize
        glyph.frame = NSRect(x: pixelRounded(bounds.midX - size.width / 2), y: pixelRounded(bounds.midY - size.height / 2),
                             width: size.width, height: size.height)
    }

    /// Its layout follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {}
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: bounds).fill() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard NSBezierPath(ovalIn: bounds).contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) == nil ? nil : self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        // As SwiftUI's onHover: under the pointer whichever window is key.
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        isHovered = true
        refreshColors()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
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

    override func accessibilityLabel() -> String? { label }
    override func accessibilityHelp() -> String? { help ?? label }
    override func accessibilityValue() -> Any? { nil }
    override func isAccessibilitySelected() -> Bool { isOn }
    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? .zero
    }

    private func refreshColors(animated: Bool = false) {
        glyph.color = isOn ? .white : .secondaryLabelColor
        // The borderless SwiftUI button applies its secondary tint at
        // half strength over the secondary label colour.
        glyph.alphaValue = isOn ? 1 : 0.5
        effectiveAppearance.performAsCurrentDrawingAppearance {
            guard let layer else { return }
            let previous = layer.presentation()?.backgroundColor ?? layer.backgroundColor
            let fill = isOn ? NSColor.controlAccentColor : HostStyle.quietFill(isHovered ? 0.12 : 0.07)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.backgroundColor = fill.cgColor
            if animated, let animation = HostMotion.settle.animation(keyPath: "backgroundColor") as? CABasicAnimation {
                animation.fromValue = previous
                layer.add(animation, forKey: animation.keyPath)
            }
            CATransaction.commit()
        }
    }

    @objc private func performHostAction() {
        if isEnabled { actionHandler() }
    }
}
