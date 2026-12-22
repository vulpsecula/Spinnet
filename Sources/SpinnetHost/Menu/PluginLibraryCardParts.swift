import AppKit
import CoreText

/// The Slot locator (DESIGN.md, Plugin card): the Menu drawn at `side`
/// points with one wedge per Slot, Slot 1 at the top and the rest
/// clockwise, around the Hub. The Plugin's Slots are lit in the accent,
/// the others and the Hub are Label at 14%. Hidden from VoiceOver; the
/// card's text names the Slots.
final class PluginSlotLocatorView: HostView {
    let slotCount: Int
    let litSlots: Set<Int>
    private let side: CGFloat
    private var wedges: [CAShapeLayer] = []
    private let hub = CAShapeLayer()

    /// `litSlots` are 1-based Slot numbers.
    init(slotCount: Int, litSlots: [Int], side: CGFloat = 12) {
        self.slotCount = max(1, slotCount)
        self.litSlots = Set(litSlots)
        self.side = side
        super.init()
        setAccessibilityElement(false)
        wedges = (0..<self.slotCount).map { _ in CAShapeLayer() }
        for wedge in wedges { layer?.addSublayer(wedge) }
        layer?.addSublayer(hub)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: side, height: side) }

    override func layout() {
        super.layout()
        let radius = min(bounds.width, bounds.height) / 2
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let inner = radius * 0.31
        let span = 2 * CGFloat.pi / CGFloat(slotCount)
        let gap = CGFloat.pi / 180 * (slotCount > 1 ? 3.5 : 0)
        // Clockwise from the top in a flipped view: angles grow clockwise.
        let direction: CGFloat = isFlipped ? 1 : -1
        withoutLayerActions {
            for (index, wedge) in wedges.enumerated() {
                let middle = -CGFloat.pi / 2 + span * CGFloat(index)
                let start = middle - span / 2 + gap
                let end = middle + span / 2 - gap
                let path = CGMutablePath()
                func point(_ r: CGFloat, _ angle: CGFloat) -> CGPoint {
                    CGPoint(x: centre.x + r * cos(angle), y: centre.y + direction * r * sin(angle))
                }
                path.move(to: point(radius, start))
                path.addArc(center: centre, radius: radius, startAngle: direction * start, endAngle: direction * end,
                            clockwise: direction < 0)
                path.addLine(to: point(inner, end))
                path.addArc(center: centre, radius: inner, startAngle: direction * end, endAngle: direction * start,
                            clockwise: direction > 0)
                path.closeSubpath()
                wedge.frame = bounds
                wedge.path = path
            }
            let hubRadius = radius * 0.21
            hub.frame = bounds
            hub.path = CGPath(ellipseIn: NSRect(x: centre.x - hubRadius, y: centre.y - hubRadius,
                                                width: 2 * hubRadius, height: 2 * hubRadius), transform: nil)
        }
    }

    override func updateLayerColors() {
        let rest = HostStyle.Chrome.line(0.14).cgColor
        withoutLayerActions {
            for (index, wedge) in wedges.enumerated() {
                wedge.fillColor = litSlots.contains(index + 1) ? NSColor.controlAccentColor.cgColor : rest
            }
            hub.fillColor = rest
        }
    }
}

/// Plugin cards two to a row, 8 apart (DESIGN.md, Plugin card). The cards
/// share the width; each row is as tall as its tallest card.
final class PluginLibraryCardGrid: PluginLibraryLayout {
    static let spacing = HostStyle.Settings.Space.s2
    let cards: [NSView]

    init(_ cards: [NSView]) {
        self.cards = cards
        super.init()
        cards.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private func cardWidth(_ width: CGFloat) -> CGFloat {
        width.isFinite ? max(1, (width - Self.spacing) / 2) : HostStyle.Settings.pluginCard.width
    }

    private func rowHeights(_ width: CGFloat) -> [CGFloat] {
        let side = cardWidth(width)
        return stride(from: 0, to: cards.count, by: 2).map { start in
            cards[start..<min(start + 2, cards.count)].map { $0.librarySize(width: side).height }.max() ?? 0
        }
    }

    override func measure(width: CGFloat) -> NSSize {
        let heights = rowHeights(width)
        let height = heights.reduce(0, +) + Self.spacing * CGFloat(max(0, heights.count - 1))
        return NSSize(width: width.isFinite ? width : 2 * cardWidth(width) + Self.spacing, height: height)
    }

    override func placeContent() {
        let side = cardWidth(bounds.width)
        var y: CGFloat = 0
        for (row, height) in rowHeights(bounds.width).enumerated() {
            for column in 0..<2 {
                let index = row * 2 + column
                guard cards.indices.contains(index) else { break }
                place(cards[index], x: CGFloat(column) * (side + Self.spacing), y: y, width: side, height: height)
            }
            y += height + Self.spacing
        }
    }
}

/// A Library section (DESIGN.md, Layout): a 28-point header with the title
/// in 13 semibold and a count in Secondary beside it, 4 in, then its
/// content 6 below.
final class PluginLibrarySectionView: PluginLibraryLayout {
    private let title: HostLabel
    private let count: HostLabel?
    let content: NSView
    private let action: NSView?
    private var headerHeight: CGFloat { max(HostStyle.Settings.Control.sm, title.intrinsicContentSize.height, action?.librarySize().height ?? 0) }
    /// A section title sits 8 above its content.
    private static let gap = HostStyle.Settings.Space.s2

    init(title: String, count: Int?, color: NSColor = HostStyle.Chrome.label, action: NSView? = nil, content: NSView) {
        self.title = HostLabel(title, style: HostStyle.Settings.Font.bodyStrong, color: color)
        self.title.lineLimit = 1
        self.title.accessibilityKind = .heading
        self.count = count.map { HostLabel(String($0), style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary) }
        self.count?.accessibilityKind = .hidden
        self.content = content
        self.action = action
        super.init()
        addSubview(self.title)
        if let label = self.count { addSubview(label) }
        addSubview(content)
        if let action { addSubview(action) }
        group(count.map { "\(title), \($0)" } ?? title)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize {
        let body = content.librarySize(width: width)
        return NSSize(width: width.isFinite ? width : body.width, height: headerHeight + Self.gap + body.height)
    }

    override func placeContent() {
        let inset = HostStyle.Settings.Space.s1
        let actionSize = action?.librarySize() ?? .zero
        let size = title.librarySize(width: max(0, bounds.width - 3 * inset - actionSize.width - (count?.librarySize().width ?? 0)))
        if let action {
            place(action, x: bounds.width - inset - actionSize.width, y: (headerHeight - actionSize.height) / 2,
                  width: actionSize.width, height: actionSize.height)
        }
        place(title, x: inset, y: (headerHeight - size.height) / 2, width: size.width, height: size.height)
        if let count {
            let countSize = count.librarySize()
            place(count, x: inset + size.width + HostStyle.Settings.Space.s2, y: (headerHeight - countSize.height) / 2,
                  width: countSize.width, height: countSize.height)
        }
        let body = content.librarySize(width: bounds.width)
        place(content, x: 0, y: headerHeight + Self.gap, width: bounds.width, height: body.height)
    }
}

/// A secondary entry as underlined text (DESIGN.md, Footer strip and the
/// Library's "Discover More Plugins"): 11.5 pt medium in the accent, read
/// by VoiceOver as a link. It shows the pointing-hand cursor.
final class SettingsTextLinkButton: NSButton, HostEnvironmentReading {
    var actionHandler: () -> Void
    init(title: String, action: @escaping () -> Void) {
        actionHandler = action
        super.init(frame: .zero)
        installSettingsCell(title: title, action: #selector(activate)) { [weak self] in self?.needsDisplay = true }
        setAccessibilityRole(.link)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func hostEnvironmentDidChange() { invalidateIntrinsicContentSize(); needsDisplay = true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hostEnvironmentDidChange() }
    override var intrinsicContentSize: NSSize { textLine().size }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let (line, size, baseline) = textLine()
        context.saveGState()
        if isFlipped {
            context.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            context.scaleBy(x: 1, y: -1)
        }
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: 0, y: bounds.maxY - pixelRounded((bounds.height - size.height) / 2) - baseline)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.link.rawValue
        case .children: return []
        case .value: return nil
        case .title: return nil
        case .description: return accessibilityLabel()
        case .enabled: return NSNumber(value: isEnabled)
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    private func textLine() -> (line: CTLine, size: NSSize, baseline: CGFloat) {
        let scale = hostEnvironment.textScale
        let font = HostStyle.Settings.Font.footerLink.nsFont(scale: scale)
        let color = HostStyle.faded(.controlAccentColor, isEnabled ? (isHighlighted ? 0.7 : 1) : 0.45)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color,
                                                         .underlineStyle: NSUnderlineStyle.single.rawValue]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: attributes))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let baseline = ascent.rounded()
        return (line, NSSize(width: pixelRounded(width, .up), height: baseline + ceil(descent) + 1), baseline)
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}

/// The Plugin Icon keeps its own colours when the package supplies a picture.
final class PluginCardIconWell: PluginLibraryLayout {
    private let icon: MenuItemIconImageView

    init(_ icon: MenuItemIconImageView) {
        self.icon = icon
        super.init()
        addSubview(icon)
        layer?.cornerRadius = HostStyle.Settings.Radius.iconWell
        layer?.cornerCurve = .continuous
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: HostStyle.Settings.Control.sm, height: HostStyle.Settings.Control.sm)
    }

    override func placeContent() { icon.frame = bounds }

    override func updateLayerColors() {
        layer?.backgroundColor = icon.icon.picture?.isTemplate == false ? nil : HostStyle.Settings.fill.cgColor
    }
}

final class PluginCardBody: PluginLibraryLayout {
    private let icon: PluginCardIconWell
    private let trailing: NSView?
    private let more: PluginLibraryMoreButton
    private let name: HostLabel
    private let locator: PluginSlotLocatorView
    private let placeLabel: HostLabel
    private let version: HostLabel
    var showsMore = false {
        didSet {
            guard showsMore != oldValue else { return }
            more.content.alphaValue = showsMore ? 1 : 0
            needsLayout = true
        }
    }

    init(icon: PluginCardIconWell, trailing: NSView?, more: PluginLibraryMoreButton, name: HostLabel,
         locator: PluginSlotLocatorView, place: HostLabel, version: HostLabel) {
        self.icon = icon
        self.trailing = trailing
        self.more = more
        self.name = name
        self.locator = locator
        placeLabel = place
        self.version = version
        super.init()
        for view in [icon, name, locator, place, version] as [NSView] { addSubview(view) }
        if let trailing { addSubview(trailing) }
        addSubview(more)
        more.content.alphaValue = 0
        locator.isHidden = locator.litSlots.isEmpty
        version.alignment = .right
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var titleHeight: CGFloat { max(18, name.intrinsicContentSize.height) }
    private var metadataHeight: CGFloat {
        max(placeLabel.intrinsicContentSize.height, version.intrinsicContentSize.height, locator.intrinsicContentSize.height)
    }

    override func measure(width: CGFloat) -> NSSize {
        let card = HostStyle.Settings.pluginCard
        let height = 2 * HostStyle.Settings.Space.s3 + HostStyle.Settings.Control.sm + HostStyle.Settings.Space.s2
            + titleHeight + 2 + metadataHeight
        return NSSize(width: width.isFinite ? width : card.width, height: max(card.height, height))
    }

    override func placeContent() {
        let padding = HostStyle.Settings.Space.s3
        let right = bounds.width - padding
        let side = HostStyle.Settings.Control.sm
        place(icon, x: padding, y: padding, width: side, height: side)
        place(more, x: right - side, y: padding, width: side, height: side)
        if let trailing {
            // The header row (icon tile, badges, More) keeps 8 between its parts.
            let end = right - (showsMore ? side + HostStyle.Settings.cardHeaderGap : 0)
            let size = trailing.librarySize()
            let left = max(padding + side + HostStyle.Settings.cardHeaderGap, end - size.width)
            place(trailing, x: left, y: padding + (side - size.height) / 2, width: end - left, height: size.height)
        }
        let titleTop = padding + side + HostStyle.Settings.Space.s2
        place(name, x: padding, y: titleTop, width: right - padding, height: titleHeight)
        let lineTop = titleTop + titleHeight + 2
        let locatorSize = locator.intrinsicContentSize.width
        let placeX = locator.isHidden ? padding : padding + locatorSize + HostStyle.Settings.glyphGap
        let gap = HostStyle.Settings.Space.s1
        let versionWidth = min(version.intrinsicContentSize.width, max(0, right - placeX - gap))
        place(locator, x: padding, y: lineTop + (metadataHeight - locatorSize) / 2, width: locatorSize, height: locatorSize)
        place(placeLabel, x: placeX, y: lineTop, width: right - placeX - versionWidth - gap, height: metadataHeight)
        place(version, x: right - versionWidth, y: lineTop, width: versionWidth, height: metadataHeight)
    }
}

/// Keep the action available to VoiceOver and keyboard users while its
/// artwork is hidden. The hidden artwork does not take pointer events.
final class PluginLibraryMoreButton: PluginLibraryToolButton {
    override func hitTest(_ point: NSPoint) -> NSView? {
        content.alphaValue > 0 ? super.hitTest(point) : nil
    }
}
