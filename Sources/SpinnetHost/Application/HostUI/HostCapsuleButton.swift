import AppKit
import QuartzCore

/// A Host button with a neutral fill, or a filled primary action.
class HostCapsuleButton: NSButton, HostEnvironmentReading {
    /// `destructiveLink` is red text alone, with no fill and no inset (a
    /// window foot's Clear History…).
    enum Role { case quiet, accent, destructive, destructiveText, destructiveLink }
    /// Return or Esc presses the button while its window is key.
    enum Shortcut { case defaultAction, cancelAction }

    var role: Role { didSet { updateTitle(); refreshColors() } }
    /// Stretches to the width it is given; otherwise it hugs its title.
    var fillsWidth: Bool { didSet { updateHugging() } }
    var shortcut: Shortcut? {
        didSet {
            switch shortcut {
            case .defaultAction: keyEquivalent = "\r"
            case .cancelAction: keyEquivalent = "\u{1B}"
            case nil: keyEquivalent = ""
            }
        }
    }
    var actionHandler: () -> Void
    var textStyle = HostStyle.Settings.Font.bodyStrong { didSet { updateTitle() } }
    /// 10, or concentric with the surface the button sits in.
    var cornerRadius = HostStyle.Settings.Radius.sm {
        didSet { surface.layer?.cornerRadius = cornerRadius; needsDisplay = true }
    }
    var accessibleName: String?
    override func accessibilityLabel() -> String? { accessibleName ?? super.accessibilityLabel() }

    private let height: CGFloat
    private let surface = HostView()
    private var hoverArea: NSTrackingArea?
    private(set) var isHovered = false
    private let titleLabel = HostLabel()

    init(title: String, role: Role = .quiet, height: CGFloat = HostStyle.buttonHeight,
         fillsWidth: Bool = false, action: @escaping () -> Void) {
        self.role = role
        self.height = height
        self.fillsWidth = fillsWidth
        actionHandler = action
        super.init(frame: .zero)
        cell = CapsuleCell(textCell: title)
        self.title = title
        isBordered = false
        focusRingType = .none
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        setButtonType(.momentaryChange)
        target = self
        self.action = #selector(performHostAction)
        keyEquivalentModifierMask = []
        wantsLayer = true
        surface.layer?.cornerRadius = cornerRadius
        // SwiftUI's opacity fades each layer on its own (no compositingGroup).
        surface.layer?.allowsGroupOpacity = false
        titleLabel.accessibilityKind = .hidden
        titleLabel.lineLimit = 1
        surface.addSubview(titleLabel)
        addSubview(surface)
        updateTitle()
        updateHugging()
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var title: String { didSet { updateTitle() } }

    override var intrinsicContentSize: NSSize {
        NSSize(width: titleLabel.intrinsicContentSize.width + 2 * inset, height: height)
    }

    override var isEnabled: Bool { didSet { refreshColors(); updatePress(animated: false) } }

    override func layout() {
        super.layout()
        surface.frame = bounds
        let size = titleLabel.intrinsicContentSize
        let width = min(size.width, max(0, bounds.width - 2 * inset))
        titleLabel.frame = NSRect(x: pixelRounded((bounds.width - width) / 2), y: (bounds.height - size.height) / 2,
                                 width: width, height: size.height)
    }

    /// Its layout follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {}
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { capsulePath.fill() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard capsulePath.contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) == nil ? nil : self
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        notifyHostEnvironmentReaders()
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

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? .zero
    }

    private var inset: CGFloat { role == .destructiveLink ? 0 : HostStyle.Settings.Space.s3 }

    private var capsulePath: NSBezierPath {
        let radius = min(cornerRadius, min(bounds.width, bounds.height) / 2)
        return NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
    }

    private func updateTitle() {
        titleLabel.text = title
        titleLabel.style = textStyle
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private func updateHugging() {
        setContentHuggingPriority(fillsWidth ? .defaultLow : .defaultHigh, for: .horizontal)
    }

    private func refreshColors() {
        // Disabled fades the colours rather than a layer: an offscreen
        // drawing (cacheDisplay) composites a faded layer as a group.
        let opacity = isEnabled ? 1 : 0.45
        let textColor: NSColor = switch role {
        case .quiet: .labelColor
        case .accent, .destructive: .white
        case .destructiveText, .destructiveLink: HostStyle.Chrome.refusedText
        }
        titleLabel.textColor = HostStyle.faded(textColor, opacity)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fill: NSColor
            switch role {
            case .quiet, .destructiveText: fill = HostStyle.Settings.fill
            case .destructiveLink: fill = .clear
            case .accent: fill = .controlAccentColor
            case .destructive: fill = HostStyle.Chrome.refused
            }
            surface.layer?.backgroundColor = HostStyle.faded(fill, opacity).cgColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = isEnabled
        updatePress(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updatePress(animated: true)
    }

    /// Hover and press scale the button (the Glass layers board); a press
    /// also dims it to 80%.
    fileprivate func updatePress(animated: Bool) {
        guard let layer = surface.layer else { return }
        let pressed = isEnabled && isHighlighted
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = pressed ? 0.8 : 1
        CATransaction.commit()
        HostPointerMotion.apply(to: layer, hovered: isEnabled && isHovered, pressed: pressed, round: false,
                                animated: animated && window != nil)
    }

    @objc private func performHostAction() {
        if isEnabled { actionHandler() }
    }
}

private final class CapsuleCell: NSButtonCell {
    // Mouse tracking sets isHighlighted; performClick(_:) and highlight(_:)
    // change it only inside highlight(_:withFrame:in:).
    override var isHighlighted: Bool {
        didSet { if oldValue != isHighlighted { pressChanged() } }
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        let wasHighlighted = isHighlighted
        super.highlight(flag, withFrame: cellFrame, in: controlView)
        if wasHighlighted != isHighlighted { pressChanged() }
    }

    private func pressChanged() { (controlView as? HostCapsuleButton)?.updatePress(animated: true) }
}
