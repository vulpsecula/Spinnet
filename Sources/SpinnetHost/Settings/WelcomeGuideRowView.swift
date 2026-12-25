import AppKit

/// One line of the Welcome Guide's cards: a round badge, a title with a line
/// under it, and an optional picture at the end.
final class WelcomeGuideRowView: PrivacyLayoutView {
    enum Badge: Equatable {
        case icon(LucideIcon)
        case number(Int)
        case done
        case attention
    }

    private let badgeView = WelcomeGuideBadgeView()
    private let titleLabel = HostLabel(style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label)
    private let detailLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private var trailing: NSView?
    private var button: PluginLibraryButton?
    /// Makes the whole line a button.
    var onPress: (() -> Void)? {
        didSet {
            button?.removeFromSuperview()
            button = nil
            guard onPress != nil else { return }
            let fill = WelcomeGuideRowFill()
            let button = PluginLibraryButton(title: spokenText, content: fill) { [weak self] in self?.onPress?() }
            button.highlightChanged = { [weak fill] in fill?.isPressed = $0 }
            addSubview(button, positioned: .below, relativeTo: badgeView)
            self.button = button
            spokenRole = nil
            setAccessibilityElement(false)
            invalidatePrivacyLayout()
        }
    }
    private var spokenText = ""

    init(_ badge: Badge, title: String, detail: String = "", isCurrent: Bool = true) {
        super.init()
        spokenRole = .staticText
        setAccessibilityChildren([])
        for label in [titleLabel, detailLabel] { label.accessibilityKind = .hidden }
        for view in [badgeView, titleLabel, detailLabel] { addSubview(view) }
        update(badge, title: title, detail: detail, isCurrent: isCurrent)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// `isCurrent` colours the badge: the line the user, or the stage, is on.
    func update(_ badge: Badge, title: String, detail: String = "", isCurrent: Bool = true) {
        badgeView.update(badge, isCurrent: isCurrent)
        let spoken = badge == .done ? localized("\(title), done") : title
        spokenText = detail.isEmpty ? spoken : "\(spoken). \(detail)"
        setAccessibilityValue(spokenText)
        button?.title = spokenText
        guard titleLabel.text != title || detailLabel.text != detail else { return }
        titleLabel.text = title
        detailLabel.text = detail
        detailLabel.isHidden = detail.isEmpty
        invalidatePrivacyLayout()
    }

    func setTrailing(_ view: NSView?) {
        trailing?.removeFromSuperview()
        trailing = view
        if let view { addSubview(view) }
        invalidatePrivacyLayout()
    }

    override func accessibilityChildren() -> [Any]? { button.map { [$0] } ?? [] }

    /// The texts and the badge lie over the button, so they pass it their clicks.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        guard let button, !button.isHidden, trailing.map({ !hit.isDescendant(of: $0) }) ?? true else { return hit }
        return button
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let badge = HostStyle.Settings.badgeSize
        let leading = inset + badge + HostStyle.Settings.Space.s3
        let end = trailing?.intrinsicContentSize ?? .zero
        let textWidth = max(1, width - leading - inset - (end.width > 0 ? end.width + HostStyle.Settings.Space.s3 : 0))
        let title = titleLabel.size(forWidth: textWidth)
        let detail = detailLabel.isHidden ? .zero : detailLabel.size(forWidth: textWidth)
        let gap = detailLabel.isHidden ? 0 : HostStyle.Settings.subtitleGap
        let text = title.height + gap + detail.height
        let height = max(HostStyle.Settings.Control.lg, text + 2 * HostStyle.Settings.Space.s3)
        let top = (height - text) / 2
        place(badgeView, x: inset, y: (height - badge) / 2, width: badge, height: badge, placing: placing)
        place(titleLabel, x: leading, y: top, width: textWidth, height: title.height, placing: placing)
        place(detailLabel, x: leading, y: top + title.height + gap, width: textWidth, height: detail.height, placing: placing)
        if let button { place(button, x: 0, y: 0, width: width, height: height, placing: placing) }
        if let trailing {
            place(trailing, x: width - inset - end.width, y: (height - end.height) / 2, width: end.width, height: end.height,
                  placing: placing)
        }
        return height
    }
}

/// What a line that is a button shows under the pointer and while pressed.
private final class WelcomeGuideRowFill: HostView {
    private let shape = CALayer()
    private var isHovered = false { didSet { refreshLayerColors() } }
    var isPressed = false { didSet { refreshLayerColors() } }

    override init() {
        super.init()
        setAccessibilityElement(false)
        shape.cornerRadius = HostStyle.Settings.Radius.md
        shape.cornerCurve = .continuous
        layer?.addSublayer(shape)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        trackPointer()
        if window == nil { isHovered = false }
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func updateLayerColors() {
        withoutLayerActions {
            shape.backgroundColor = isPressed || isHovered ? HostStyle.Chrome.well(isPressed ? 0.09 : 0.05).cgColor : nil
        }
    }

    override func layout() {
        super.layout()
        withoutLayerActions { shape.frame = bounds.insetBy(dx: HostStyle.Settings.Space.s1, dy: HostStyle.Settings.Space.s1) }
    }
}

private final class WelcomeGuideBadgeView: HostView {
    private let number = HostLabel(style: HostStyle.Settings.Font.caption)
    private let icon = HostIconView(.check, size: 12)
    private var badge = WelcomeGuideRowView.Badge.number(1)
    private var isCurrent = true

    override init() {
        super.init()
        setAccessibilityElement(false)
        layer?.cornerRadius = HostStyle.Settings.badgeSize / 2
        number.accessibilityKind = .hidden
        for view in [number, icon] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ badge: WelcomeGuideRowView.Badge, isCurrent: Bool) {
        self.badge = badge
        self.isCurrent = isCurrent
        number.isHidden = true
        icon.isHidden = true
        icon.size = 12
        switch badge {
        case .number(let value):
            number.isHidden = false
            number.text = String(value)
        case .icon(let glyph):
            icon.isHidden = false
            icon.icon = glyph
        case .done:
            icon.isHidden = false
            icon.icon = .circleCheck.solid
            icon.size = HostStyle.Settings.badgeSize
        case .attention:
            icon.isHidden = false
            icon.icon = .triangleAlert
        }
        refreshLayerColors()
        needsLayout = true
    }

    override func updateLayerColors() {
        let tint: NSColor = switch badge {
        case .done: HostStyle.Status.done
        case .attention: HostStyle.Status.needsAttention
        default: isCurrent ? HostStyle.accent : HostStyle.Chrome.secondary
        }
        number.textColor = tint
        icon.color = tint
        let fill: NSColor? = switch badge {
        case .done: nil
        case .attention: HostStyle.faded(tint, HostStyle.Settings.badgeTint)
        default: isCurrent ? HostStyle.faded(tint, HostStyle.Settings.badgeTint) : HostStyle.Chrome.well(0.06)
        }
        withoutLayerActions { layer?.backgroundColor = fill?.cgColor }
    }

    override func layout() {
        super.layout()
        for view in [number, icon] as [NSView] {
            let size = view === icon ? NSSize(width: icon.size, height: icon.size) : view.intrinsicContentSize
            view.frame = NSRect(x: pixelRounded(bounds.midX - size.width / 2), y: pixelRounded(bounds.midY - size.height / 2),
                                width: size.width, height: size.height)
        }
    }
}

/// A step's content: rows laid out downwards, scrolling when they are taller
/// than the column.
class WelcomeGuideColumnView: PrivacyVerticalLayout {
    var onHeightChange: (() -> Void)?

    init() { super.init() }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func invalidatePrivacyLayout() {
        super.invalidatePrivacyLayout()
        onHeightChange?()
    }

    /// A paragraph, level with the rows' own insets.
    func appendText(_ text: String, color: NSColor = HostStyle.Chrome.label, bottom: CGFloat = HostStyle.Settings.Space.s4) {
        let paragraph = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s1)
        paragraph.append(HostLabel(text, style: HostStyle.Settings.Font.bodyRegular, color: color))
        append(paragraph, bottom: bottom)
    }

    @discardableResult
    func appendCard(_ rows: [NSView], bottom: CGFloat = 0) -> PrivacyCardLayout {
        let content = PrivacyVerticalLayout()
        Self.fill(content, with: rows)
        let card = PrivacyCardLayout(content: content)
        append(card, bottom: bottom)
        return card
    }

    static func fill(_ content: PrivacyVerticalLayout, with rows: [NSView]) {
        var parts: [PrivacyVerticalLayout.Row] = []
        for (index, row) in rows.enumerated() {
            if index > 0 { parts.append(.init(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s4))) }
            parts.append(.init(view: row))
        }
        content.setRows(parts)
    }
}
