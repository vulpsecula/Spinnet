import AppKit
import QuartzCore

/// The open card and the folded icon share a clip and keep their own layouts
/// as the column changes width.
final class OpenMenuColumnView: HostView {
    static var innerWidth: CGFloat { OpenMenuPanel.openWidth - 2 * HostStyle.Settings.Space.s4 }

    let kind: OpenMenuPanel.Column
    let drawing: OpenMenuGestureDrawingView
    private let title: HostLabel
    private let content = HostView()
    private let folded = HostView()
    private let clip = HostView()
    private let well = HostView()
    private let wellNear = HostView()
    private let background = CAShapeLayer()
    private let border = CAShapeLayer()
    private let badge = CAShapeLayer()
    private let dot = CAShapeLayer()
    private let icon: NSView
    private let rows: [OpenMenuRowView]
    private let cardShadows: OpenMenuShapeShadows?
    private var wellShadows: OpenMenuShapeShadows?
    private var warnings: [OpenMenuMessageRowView] = []
    private var warningTexts: [String] = []
    private let onOpen: (OpenMenuPanel.Column) -> Void
    private var isSet = false
    private var isOpen = false
    private var fraction: CGFloat = 0
    private var tracking: NSTrackingArea?
    private var spokenChildren: [NSView] = []

    init(kind: OpenMenuPanel.Column, title: String, icon: PhosphorIcon?, gesture: OpenMenuGesture,
         rows: [OpenMenuRowContent], castsPanelShadows: Bool, onOpen: @escaping (OpenMenuPanel.Column) -> Void) {
        self.kind = kind
        self.title = HostLabel(title, style: HostStyle.Settings.Font.bodyStrong, color: HostStyle.Chrome.label)
        self.icon = icon.map { HostIconView($0, size: 22) } ?? TrackpadFingersGlyphView()
        self.onOpen = onOpen
        cardShadows = castsPanelShadows ? OpenMenuShapeShadows() : nil
        drawing = OpenMenuGestureDrawingView(kind: kind, gesture: gesture, isOpen: false)
        let heights: [CGFloat] = kind == .keyboard ? [44, 44, 0] : [44, 44, 66]
        self.rows = zip(rows, heights).map { OpenMenuRowView($0.0, minimumHeight: $0.1) }
        super.init()
        background.shadowRadius = 12
        background.shadowOffset = CGSize(width: 0, height: -8)
        border.fillColor = nil
        border.lineWidth = 0.5
        layer?.masksToBounds = false
        if let layer, let cardShadows {
            cardShadows.attach(to: layer)
            cardShadows.addArtwork(background)
        } else {
            layer?.addSublayer(background)
        }
        addSubview(clip)
        layer?.addSublayer(border)
        clip.layer?.masksToBounds = true
        clip.addSubview(content)
        clip.addSubview(folded)
        folded.layer?.addSublayer(badge)
        folded.layer?.addSublayer(dot)
        folded.addSubview(self.icon)
        if castsPanelShadows {
            content.addSubview(well)
            well.addSubview(wellNear)
            wellNear.addSubview(drawing)
            if let far = well.layer, let near = wellNear.layer {
                wellShadows = OpenMenuShapeShadows(far: far, near: near)
            }
        } else {
            content.addSubview(drawing)
        }
        for view in [self.title] + self.rows { content.addSubview(view) }

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(title)
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: localized("Set Up")) { [weak self] in
            guard let self else { return false }
            self.onOpen(self.kind)
            return true
        }])
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private let rowTop: CGFloat = 142
    /// The rows' and the heading's left edge in the card: the card's 6
    /// padding and the rows' 10.
    static let rowInset = HostStyle.Settings.Space.s4
    static let headingGap: CGFloat = 2

    var contentHeight: CGFloat {
        let width = Self.innerWidth
        let rowHeight = rows.reduce(CGFloat.zero) { $0 + $1.height(at: width) }
        let warningHeight = warnings.reduce(CGFloat.zero) { $0 + $1.height(at: width) }
        return rowTop + rowHeight + warningHeight + 6
    }

    func update(isOpen: Bool, isSet: Bool, value: String, gesture: OpenMenuGesture, warnings texts: [String]) {
        self.isOpen = isOpen
        self.isSet = isSet
        toolTip = isOpen ? nil : "\(title.text): \(value)"
        setAccessibilityValue(value)
        setAccessibilitySelected(isOpen)
        drawing.gesture = gesture
        drawing.isOpen = isOpen
        if warningTexts != texts {
            warningTexts = texts
            warnings.forEach { $0.removeFromSuperview() }
            warnings = texts.map {
                OpenMenuMessageRowView($0, icon: .warning, size: 13, color: OpenMenuPanelView.orange,
                                       spacing: HostStyle.Settings.Space.s2, padding: HostStyle.Settings.Space.s2, textColor: OpenMenuPanelView.orange)
            }
            warnings.forEach { content.addSubview($0) }
        }
        spokenChildren = isOpen ? [title] + rows.flatMap(\.accessibilityChildrenForOpenMenu)
            + warnings.flatMap(\.accessibilityChildrenForOpenMenu) : []
        refreshLayerColors()
        needsLayout = true
    }

    func display(openFraction: CGFloat) {
        fraction = min(max(openFraction, 0), 1)
        withoutLayerActions {
            content.layer?.opacity = Float(fraction)
            folded.layer?.opacity = Float(1 - fraction)
        }
        refreshLayerColors()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        clip.frame = bounds
        content.frame = NSRect(x: 0, y: 0, width: OpenMenuPanel.openWidth, height: bounds.height)
        folded.frame = bounds
        let width = Self.innerWidth
        well.frame = content.bounds
        wellNear.frame = well.bounds
        drawing.frame = NSRect(x: 6, y: 6, width: OpenMenuPanel.openWidth - 12, height: 108)
        // The heading shares the rows' inset and sits 2 above them (the
        // Triggers board: padding 10 10 2 over rows padded 0 10).
        let size = title.size(forWidth: width)
        title.frame = NSRect(x: Self.rowInset, y: pixelRounded(rowTop - Self.headingGap - size.height),
                             width: size.width, height: size.height)
        var y = rowTop
        for row in rows {
            let height = row.height(at: width)
            row.frame = NSRect(x: Self.rowInset, y: y, width: width, height: height)
            row.needsLayout = true
            y += height
        }
        for warning in warnings {
            let height = warning.height(at: width)
            warning.frame = NSRect(x: Self.rowInset, y: y, width: width, height: height)
            warning.needsLayout = true
            y += height
        }

        let left = (bounds.width - 36) / 2
        let top = (bounds.height - 47) / 2 + 5.5
        icon.frame = NSRect(x: pixelRounded(left + 7), y: pixelRounded(top + 7), width: 22, height: 22)
        withoutLayerActions {
            background.frame = bounds
            background.path = StageGlassView.outline(in: bounds, radius: HostStyle.Settings.Radius.lg)
            background.shadowPath = background.path
            cardShadows?.layout(in: bounds, shape: bounds, radius: HostStyle.Settings.Radius.lg)
            wellShadows?.setPath(for: drawing.frame, radius: HostStyle.Settings.Radius.xs)
            border.frame = bounds
            border.path = StageGlassView.outline(in: bounds.insetBy(dx: 0.25, dy: 0.25), radius: HostStyle.Settings.Radius.lg - 0.25)
            badge.frame = bounds
            badge.path = StageGlassView.outline(in: NSRect(x: left, y: top, width: 36, height: 36), radius: HostStyle.Settings.Radius.sm)
            dot.frame = bounds
            dot.path = CGPath(ellipseIn: NSRect(x: bounds.midX - 2.5, y: top + 42, width: 5, height: 5), transform: nil)
        }
    }

    override func updateLayerColors() {
        let tint = isSet ? HostStyle.accent : HostStyle.Chrome.tertiary
        (icon as? TrackpadFingersGlyphView)?.tint = tint
        (icon as? HostIconView)?.color = tint
        withoutLayerActions {
            let closed = OpenMenuPanel.foldedFill
            let open = HostStyle.Chrome.glass(1)
            background.fillColor = (closed.blended(withFraction: fraction, of: open) ?? open).cgColor
            background.shadowColor = HostStyle.Chrome.shadow.cgColor
            background.shadowOpacity = Float(0.06 * fraction)
            cardShadows?.update(color: HostStyle.Chrome.shadow, alpha: closed.cgColor.alpha * (1 - fraction) + fraction)
            wellShadows?.update(color: HostStyle.Chrome.shadow, alpha: fraction)
            border.strokeColor = HostStyle.Chrome.line(0.08 * fraction).cgColor
            badge.fillColor = (isSet ? HostStyle.faded(HostStyle.accent, 0.12) : HostStyle.Chrome.well(0.06)).cgColor
            dot.fillColor = (isSet ? OpenMenuPanelView.green : HostStyle.faded(HostStyle.Chrome.tertiary, 0.5)).cgColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onOpen(kind) }
    override func mouseDown(with event: NSEvent) { onOpen(kind) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard super.hitTest(point) != nil else { return nil }
        let local = convert(point, from: superview)
        guard StageGlassView.outline(in: bounds, radius: HostStyle.Settings.Radius.lg).contains(local) else { return nil }
        guard isOpen else { return self }
        let target = content.hitTest(clip.convert(local, from: self))
        return target is NSControl || target is ShortcutCaptureView || target is MouseButtonCaptureView ? target : self
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .children: return spokenChildren
        case .role: return NSAccessibility.Role.group.rawValue
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityChildren() -> [Any]? { spokenChildren }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
}

extension NSView {
    /// The AppKit views that speak within a row. The rows themselves are
    /// layout containers, so they don't add accessibility stops.
    var accessibilityChildrenForOpenMenu: [NSView] {
        guard !isHidden else { return [] }
        if isAccessibilityElement() { return [self] }
        return subviews.flatMap(\.accessibilityChildrenForOpenMenu)
    }
}

/// The two panel shadows follow the opaque parts of a painted shape. The
/// drawing's well casts onto its card, while the card casts onto the glass.
private struct OpenMenuShapeShadows {
    private let far: CALayer
    private let near: CALayer

    init(far: CALayer = CALayer(), near: CALayer = CALayer()) {
        self.far = far
        self.near = near
        far.shadowRadius = 25
        near.shadowRadius = 3
        far.shadowOffset = .zero
        near.shadowOffset = .zero
    }

    func attach(to layer: CALayer) {
        layer.addSublayer(far)
        far.addSublayer(near)
    }

    func addArtwork(_ layer: CALayer) { near.addSublayer(layer) }

    func layout(in bounds: NSRect, shape: NSRect, radius: CGFloat) {
        far.frame = bounds
        near.frame = bounds
        setPath(for: shape, radius: radius)
    }

    func setPath(for shape: NSRect, radius: CGFloat) {
        far.shadowPath = StageGlassView.outline(in: shape.offsetBy(dx: 0, dy: 18), radius: radius)
        near.shadowPath = StageGlassView.outline(in: shape.offsetBy(dx: 0, dy: 2), radius: radius)
    }

    func update(color: NSColor, alpha: CGFloat) {
        far.shadowColor = color.cgColor
        near.shadowColor = color.cgColor
        far.shadowOpacity = 0
        near.shadowOpacity = Float(0.06 * alpha)
    }
}
