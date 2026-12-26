import AppKit
import QuartzCore

/// An inverse chip: a toast's one line with an optional SF Symbol, or an
/// Action's feedback (a spinner or status glyph, the Menu Item title, an
/// optional reason line under it and one small action at the right edge).
/// VoiceOver reads the text as one static text; the action is its button.
final class HostToastChip: HostView {
    var text: String { didSet { label.text = text; updateAccessibility(); invalidateSize() } }
    var symbolName: String? { didSet { updateSymbol(); refreshLayerColors() } }
    /// A second, quieter line saying why, in Host words.
    var reason: String? {
        didSet {
            reasonLabel.text = reason ?? ""
            reasonLabel.isHidden = reason == nil
            // A failure's title is semibold over its reason line.
            label.style = HostTextStyle(size: 13, weight: reason == nil ? .medium : .semibold)
            layer?.cornerRadius = reason == nil ? HostStyle.Radius.chip : Self.reasonRadius
            updateAccessibility()
            invalidateSize()
        }
    }
    /// A spinner in place of the glyph, while an Action runs.
    var showsSpinner = false {
        didSet { spinner.isHidden = !showsSpinner; spinner.isAnimating = showsSpinner; invalidateSize() }
    }
    /// Action feedback spaces its glyph 10 from the title; a toast, 8.
    var isActionFeedback = false { didSet { invalidateSize() } }
    /// Off where the chip fills a window of its own: a layer's shadow ends at
    /// the window's edges, so there `HostToastShadow` casts it.
    var castsShadow = true { didSet { refreshLayerColors() } }
    /// The one action at the right edge (Cancel, Retry), or none.
    private(set) var actionTitle: String?

    /// DESIGN.md, Action feedback chip: one line is 32 high with radius 12,
    /// its action 4 from the edge; with a reason line, 52 high with radius
    /// 14 and the action 6 from the edge. Text sits 12 in.
    static let height: CGFloat = 32
    static let reasonHeight: CGFloat = 52
    static let reasonRadius: CGFloat = 14
    static let actionHeight: CGFloat = 24
    static let textInset: CGFloat = 12
    private var actionInset: CGFloat { reason == nil ? 4 : 6 }

    private let label = HostLabel(style: HostTextStyle(size: 13, weight: .medium))
    private let reasonLabel = HostLabel(style: HostTextStyle(size: 12, weight: .regular))
    private let symbol = NSImageView()
    private let spinner = HostToastSpinner()
    private let actionButton = HostToastActionButton()
    private var symbolSize = NSSize.zero

    static func symbol(for text: String) -> String? {
        switch text {
        case localized("Copied"), localized("Copied to the clipboard"):
            return "checkmark.circle.fill"
        case localized("No target was shown"), localized("The clipboard could not be updated"):
            return "exclamationmark.triangle"
        default:
            return nil
        }
    }

    private var isWarning: Bool { symbolName?.hasPrefix("exclamationmark.") == true }

    init(text: String, symbolName: String? = "checkmark.circle.fill") {
        self.text = text
        self.symbolName = symbolName
        super.init()
        label.text = text
        label.lineLimit = 1
        label.accessibilityKind = .hidden
        reasonLabel.lineLimit = 1
        reasonLabel.accessibilityKind = .hidden
        reasonLabel.isHidden = true
        symbol.setAccessibilityElement(false)
        symbol.imageScaling = .scaleNone
        spinner.isHidden = true
        actionButton.isHidden = true
        layer?.cornerRadius = HostStyle.Radius.chip
        addSubview(label)
        addSubview(reasonLabel)
        addSubview(symbol)
        addSubview(spinner)
        addSubview(actionButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        updateAccessibility()
        updateSymbol()
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Shows one action at the right edge, or removes it with `nil`.
    func setAction(_ title: String?, accessibilityLabel: String? = nil, perform: (() -> Void)? = nil) {
        actionTitle = title
        actionButton.text = title ?? ""
        actionButton.accessibleName = accessibilityLabel ?? title
        actionButton.handler = perform
        actionButton.isHidden = title == nil
        updateAccessibility()
        invalidateSize()
    }

    /// The action, for tests and VoiceOver.
    var actionControl: NSButton? { actionTitle == nil ? nil : actionButton }

    override var intrinsicContentSize: NSSize {
        let titleSize = label.intrinsicContentSize
        let reasonSize = reason == nil ? .zero : reasonLabel.intrinsicContentSize
        let textWidth = max(titleSize.width, reasonSize.width)
        let trailing = actionTitle == nil ? Self.textInset : actionInset + actionButton.intrinsicContentSize.width
            + Self.actionGap
        let height: CGFloat
        if reason != nil {
            height = Self.reasonHeight
        } else {
            height = max(Self.height, max(titleSize.height, symbolSize.height) + 2 * HostStyle.Settings.Space.s1)
        }
        return NSSize(width: ceil(Self.textInset + leadingWidth + textWidth + trailing), height: height)
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        reasonLabel.hostEnvironmentDidChange()
        updateSymbol()
    }

    override func layout() {
        super.layout()
        let titleSize = label.intrinsicContentSize
        let glyph = showsSpinner ? HostToastSpinner.side : symbolSize.width
        let glyphHeight = showsSpinner ? HostToastSpinner.side : symbolSize.height
        symbol.frame = NSRect(x: Self.textInset, y: (bounds.height - symbolSize.height) / 2,
                              width: symbolSize.width, height: symbolSize.height)
        spinner.frame = NSRect(x: Self.textInset, y: (bounds.height - glyphHeight) / 2, width: glyph, height: glyphHeight)
        var actionWidth: CGFloat = 0
        if actionTitle != nil {
            let size = actionButton.intrinsicContentSize
            actionWidth = size.width + Self.actionGap
            actionButton.frame = NSRect(x: bounds.width - actionInset - size.width,
                                        y: (bounds.height - Self.actionHeight) / 2,
                                        width: size.width, height: Self.actionHeight)
        }
        let textX = Self.textInset + leadingWidth
        let textWidth = max(0, bounds.width - textX - (actionTitle == nil ? Self.textInset : actionInset + actionWidth))
        if reason != nil {
            let reasonSize = reasonLabel.intrinsicContentSize
            let top = (bounds.height - Self.titleLine - Self.reasonLine) / 2
            label.frame = NSRect(x: textX, y: top + (Self.titleLine - titleSize.height) / 2,
                                 width: textWidth, height: titleSize.height)
            reasonLabel.frame = NSRect(x: textX, y: top + Self.titleLine + (Self.reasonLine - reasonSize.height) / 2,
                                       width: textWidth, height: reasonSize.height)
        } else {
            label.frame = NSRect(x: textX, y: (bounds.height - titleSize.height) / 2,
                                 width: textWidth, height: titleSize.height)
        }
    }

    /// The soft shadow under every chip: 8 lower, blurred over 20.
    static func shadow(dark: Bool) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = HostStyle.rgb(dark ? 0x00000A : 0x142450, alpha: dark ? 0.4 : 0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadow.shadowBlurRadius = 10
        return shadow
    }

    override func updateLayerColors() {
        let dark = effectiveAppearance.isDark
        layer?.backgroundColor = HostStyle.rgb(dark ? 0xF5F7FC : 0x1E2232, alpha: dark ? 0.90 : 0.84).cgColor
        shadow = castsShadow ? Self.shadow(dark: dark) : nil
        label.textColor = dark ? HostStyle.rgb(0x10131F) : .white
        reasonLabel.textColor = dark ? HostStyle.rgb(0x10131F, alpha: 0.62) : NSColor.white.withAlphaComponent(0.7)
        symbol.contentTintColor = isWarning
            ? HostStyle.rgb(dark ? 0x9A4A00 : 0xFFB454)
            : HostStyle.rgb(dark ? 0x12733A : 0x7EE2A0)
        spinner.isOnLightChip = dark
        actionButton.isOnLightChip = dark
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return accessibilityChildren() ?? []
        case .value: return accessibilityValue()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    /// The symbol's size follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateSymbol()
    }

    private static let titleLine: CGFloat = 20
    private static let reasonLine: CGFloat = 16

    /// DESIGN.md, the grid: a glyph or spinner sits 4 from its own label;
    /// the action keeps 8 from the title (a 4 gap and its 4 leading margin).
    static let glyphGap = HostStyle.Settings.Space.s1
    static let actionGap = HostStyle.Settings.Space.s2
    private var glyphGap: CGFloat { Self.glyphGap }

    private var leadingWidth: CGFloat {
        if showsSpinner { return HostToastSpinner.side + glyphGap }
        return symbol.image == nil ? 0 : symbolSize.width + glyphGap
    }

    private func updateAccessibility() {
        let value = [text, reason].compactMap { $0 }.joined(separator: "\n")
        setAccessibilityValue(value)
        setAccessibilityChildren(actionTitle == nil ? [] : [actionButton])
    }

    private func updateSymbol() {
        let pointSize = 15 * hostEnvironment.textScale
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        symbol.image = symbolName.flatMap { name in
            switch name {
            case "checkmark.circle.fill": LucideIcon.circleCheck.solid.image(size: pointSize)
            // The mark a Slot carries for the same reason.
            case "exclamationmark.circle": LucideIcon.circleAlert.solid.image(size: pointSize)
            case "exclamationmark.triangle": LucideIcon.triangleAlert.solid.image(size: pointSize)
            default: NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
            }
        }
        let size = symbol.image?.size ?? .zero
        symbolSize = NSSize(width: pixelRounded(size.width, .up), height: pixelRounded(size.height, .up))
        invalidateSize()
    }

    private func invalidateSize() {
        symbol.isHidden = showsSpinner
        invalidateIntrinsicContentSize()
        needsLayout = true
        refreshLayerColors()
    }
}

/// A 14 pt ring with a bright head turning once a second. The whole ring
/// turns; its even track looks still.
final class HostToastSpinner: HostTurningView {
    static let side: CGFloat = 14
    var isOnLightChip = false { didSet { updateColors() } }
    var isAnimating = false { didSet { updateAnimation() } }
    private let track = CAShapeLayer()
    private let head = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for ring in [track, head] {
            ring.fillColor = nil
            ring.lineWidth = 2
            layer?.addSublayer(ring)
        }
        head.lineCap = .butt
        setAccessibilityElement(false)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        let rect = bounds.insetBy(dx: 1, dy: 1)
        track.frame = bounds
        head.frame = bounds
        track.path = CGPath(ellipseIn: rect, transform: nil)
        // The top quarter, as the board's border-top: from 45° to 135°.
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: rect.width / 2,
                    startAngle: .pi / 4, endAngle: 3 * .pi / 4, clockwise: false)
        head.path = path
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateAnimation()
    }

    private func updateColors() {
        track.strokeColor = (isOnLightChip ? HostStyle.rgb(0x10131F, alpha: 0.18) : NSColor.white.withAlphaComponent(0.28)).cgColor
        head.strokeColor = (isOnLightChip ? HostStyle.rgb(0x10131F) : NSColor.white).cgColor
    }

    private func updateAnimation() {
        if isAnimating {
            spin(clockwise: true, period: 1, forKey: "spin")
        } else {
            stopTurning(forKey: "spin")
        }
    }
}

/// The chip's one action: 24 high, radius 8, a translucent fill of the
/// chip's text colour. It never takes focus, so the chip takes none either.
final class HostToastActionButton: NSButton {
    var handler: (() -> Void)?
    var accessibleName: String? { didSet { updateLook() } }
    var isOnLightChip = false { didSet { updateLook() } }
    var text = "" { didSet { updateLook() } }

    init() {
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        focusRingType = .none
        refusesFirstResponder = true
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        target = self
        action = #selector(performAction)
        setAccessibilityRole(.button)
        updateLook()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityLabel() -> String? { accessibleName ?? text }

    override var intrinsicContentSize: NSSize {
        let width = attributedTitle.size().width
        return NSSize(width: ceil(width) + 20, height: HostToastChip.actionHeight)
    }

    @objc private func performAction() { handler?() }

    private func updateLook() {
        let color: NSColor = isOnLightChip ? HostStyle.rgb(0x10131F) : .white
        layer?.backgroundColor = (isOnLightChip ? NSColor.black.withAlphaComponent(0.07)
                                                : NSColor.white.withAlphaComponent(0.16)).cgColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
        // VoiceOver reads the cell, not the button around it.
        cell?.setAccessibilityLabel(accessibilityLabel())
        invalidateIntrinsicContentSize()
    }
}
