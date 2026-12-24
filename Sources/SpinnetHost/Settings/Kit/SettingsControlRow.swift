import AppKit

/// The round badge before a Settings row's title: a functional glyph in the
/// accent on a tinted disc.
final class SettingsGlyphBadgeView: HostView {
    private let icon: HostIconView

    init(_ glyph: PhosphorIcon) {
        icon = HostIconView(glyph, size: 12, color: HostStyle.accent)
        super.init()
        setAccessibilityElement(false)
        layer?.cornerRadius = HostStyle.Settings.badgeSize / 2
        addSubview(icon)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: HostStyle.Settings.badgeSize, height: HostStyle.Settings.badgeSize) }

    override func updateLayerColors() {
        layer?.backgroundColor = HostStyle.faded(HostStyle.accent, HostStyle.Settings.badgeTint).cgColor
    }

    override func layout() {
        super.layout()
        let side = icon.size
        icon.frame = NSRect(x: pixelRounded(bounds.midX - side / 2), y: pixelRounded(bounds.midY - side / 2),
                            width: side, height: side)
    }
}

/// A row's title with who or how much under it. A status dot before that
/// line says something waits for the user; a warning says what does not work.
final class SettingsRowLines: PrivacyLayoutView {
    let title: HostLabel
    private let detailLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let dot = HostStatusDotView(color: HostStyle.Status.needsAttention)
    private let warning = HostIconView(.warningCircle, size: 12, color: HostStyle.Status.warningGlyph)

    init(_ title: String, lineLimit: Int? = nil) {
        self.title = HostLabel(title, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label)
        super.init()
        if let lineLimit {
            self.title.lineLimit = lineLimit
            detailLabel.lineLimit = lineLimit
        }
        for view in [dot, warning, detailLabel] { view.isHidden = true }
        for view in [self.title, detailLabel, dot, warning] { addSubview(view) }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    var detail: String { detailLabel.text }
    var isWarning: Bool { !warning.isHidden }

    func update(detail: String?, dot color: NSColor? = nil) {
        show(detail, color: HostStyle.Chrome.secondary)
        dot.isHidden = color == nil || detailLabel.isHidden
        if let color { dot.color = color }
        warning.isHidden = true
        invalidatePrivacyLayout()
    }

    func update(warning text: String) {
        show(text, color: HostStyle.Status.warningText)
        dot.isHidden = true
        warning.isHidden = false
        invalidatePrivacyLayout()
    }

    private func show(_ text: String?, color: NSColor) {
        detailLabel.text = text ?? ""
        detailLabel.textColor = color
        detailLabel.isHidden = detailLabel.text.isEmpty
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let titleHeight = title.size(forWidth: width).height
        place(title, y: 0, width: width, height: titleHeight, placing: placing)
        guard !detailLabel.isHidden else { return titleHeight }
        let y = titleHeight + HostStyle.Settings.subtitleGap
        let line = detailLabel.size(forWidth: .infinity).height
        let mark = [dot, warning].first { !$0.isHidden }
        let side = mark?.intrinsicContentSize.width ?? 0
        let x = mark == nil ? 0 : side + HostStyle.Settings.glyphGap
        let height = detailLabel.size(forWidth: max(1, width - x)).height
        if let mark { place(mark, y: y + pixelRounded((line - side) / 2), width: side, height: side, placing: placing) }
        place(detailLabel, x: x, y: y, width: width - x, height: height, placing: placing)
        return y + height
    }
}

/// One row of a Settings card: what it is, who or how much, and its control.
class SettingsControlRow: PrivacyLayoutView {
    /// The trailing pop-ups and buttons of a card share one column.
    static let controlColumn = PermissionActionColumn.minimumWidth
    /// Where the text of a badged row starts, and a row under it indents to.
    static let textIndent = HostStyle.Settings.Space.s4 + HostStyle.Settings.badgeSize + HostStyle.Settings.Space.s3

    let text: SettingsRowLines
    private let badge: NSView?
    private let leading: CGFloat
    private let controls: [NSView]
    /// The least width of the last control; a switch keeps its own.
    private let controlWidth: CGFloat

    init(badge: NSView? = nil, title: String, detail: String? = nil, leading: CGFloat = HostStyle.Settings.Space.s4,
         controls: [NSView] = [], controlWidth: CGFloat = 0) {
        text = SettingsRowLines(title)
        self.badge = badge
        self.leading = leading
        self.controls = controls
        self.controlWidth = controlWidth
        super.init()
        spokenRole = .group
        setAccessibilityLabel(title)
        if let badge { addSubview(badge) }
        addSubview(text)
        controls.forEach(addSubview)
        update(detail: detail)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    var detail: String { text.detail }

    func update(detail: String?, dot: NSColor? = nil) { text.update(detail: detail, dot: dot) }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let gap = HostStyle.Settings.Space.s3
        let inset = HostStyle.Settings.Space.s4
        let shown = controls.filter { !$0.isHidden }
        let sizes = shown.enumerated().map { index, view in
            let size = view.intrinsicContentSize
            return NSSize(width: index == shown.count - 1 ? max(size.width, controlWidth) : size.width, height: size.height)
        }
        let badgeSize = badge?.intrinsicContentSize ?? .zero
        let textX = badge == nil ? leading : leading + badgeSize.width + gap
        let tail = sizes.reduce(0) { $0 + $1.width + gap }
        let textWidth = max(1, width - textX - inset - tail)
        let textHeight = text.contentHeight(forWidth: textWidth)
        let height = max(HostStyle.Settings.Control.lg, textHeight + 2 * HostStyle.Settings.Space.s2)
        if let badge {
            place(badge, x: leading, y: (height - badgeSize.height) / 2, width: badgeSize.width, height: badgeSize.height, placing: placing)
        }
        place(text, x: textX, y: (height - textHeight) / 2, width: textWidth, height: textHeight, placing: placing)
        var x = width - inset
        for (view, size) in zip(shown, sizes).reversed() {
            x -= size.width
            place(view, x: x, y: (height - size.height) / 2, width: size.width, height: size.height, placing: placing)
            x -= gap
        }
        return height
    }
}

/// A card row that opens the rows under it, its caret turning as it does.
final class SettingsDisclosureRowButton: PrivacyPlainButton {
    private let badge: NSView?
    private let text: SettingsRowLines
    private let caret = HostIconView(.caretDown, size: 12, color: HostStyle.Chrome.secondary)
    private(set) var isExpanded = false
    /// False where the row is always open, as in a search.
    var isCollapsible = true { didSet { isEnabled = isCollapsible } }

    init(badge: NSView? = nil, title: String) {
        self.badge = badge
        text = SettingsRowLines(title, lineLimit: 1)
        super.init()
        spokenName = title
        caret.wantsLayer = true
        if let badge { addSubview(badge) }
        addSubview(text)
        addSubview(caret)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(detail: String?, dot: NSColor? = nil) {
        text.update(detail: detail, dot: dot)
        spokenValue = detail
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    var detail: String { text.detail }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        let previousRotation = caret.layer?.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat ?? 0
        caret.icon = expanded ? .caretUp : .caretDown
        caret.stopTurning(forKey: "disclosure")
        if animated && !HostStyle.reduceMotion && window != nil {
            caret.turn(from: previousRotation + (expanded ? -.pi : .pi), to: 0,
                       duration: HostStyle.Settings.Disclosure.duration,
                       timing: HostStyle.Settings.Disclosure.timing, forKey: "disclosure")
        }
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    override var intrinsicContentSize: NSSize {
        let height = text.contentHeight(forWidth: .greatestFiniteMagnitude) + 2 * HostStyle.Settings.Space.s2
        return NSSize(width: NSView.noIntrinsicMetric, height: max(HostStyle.Settings.Control.lg, height))
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s3
        var x = inset
        if let badge {
            let size = badge.intrinsicContentSize
            badge.frame = NSRect(x: x, y: pixelRounded((bounds.height - size.height) / 2), width: size.width, height: size.height)
            x = badge.frame.maxX + gap
        }
        caret.frame = NSRect(x: bounds.width - inset - caret.size, y: pixelRounded((bounds.height - caret.size) / 2),
                             width: caret.size, height: caret.size)
        let width = max(1, caret.frame.minX - gap - x)
        let height = text.contentHeight(forWidth: width)
        text.frame = NSRect(x: x, y: pixelRounded((bounds.height - height) / 2), width: width, height: height)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .disclosureTriangle }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onPress()
        return true
    }
    override func isAccessibilityExpanded() -> Bool { isExpanded }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .expanded { return NSNumber(value: isExpanded) }
        return super.accessibilityAttributeValue(attribute)
    }
}
