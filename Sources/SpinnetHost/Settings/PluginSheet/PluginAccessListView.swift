import AppKit
import SpinnetCore

/// What a Plugin can access, or asks for, as one card with the most serious
/// first. It has nothing to set: the sheets that ask before a Plugin is
/// installed or updated and its details in the Library show the same rows.
final class PluginAccessListView: PrivacyVerticalLayout {
    /// Where a row's badge starts, after its caret.
    static let leading = HostStyle.Settings.Space.s4 + PluginAccessCaretButton.side + HostStyle.Settings.Space.s3

    let access: [PluginAccess]
    let rows: [PluginAccessRowView]
    /// A row opened or closed.
    var onResize: () -> Void = {}

    /// `before` joins the card above the access, as what is missing on this
    /// Mac. The websites are on view at once in a sheet that asks.
    init(_ access: [PluginAccess], before: [NSView] = [], showsHosts: Bool = false) {
        self.access = access
        rows = access.map(PluginAccessRowView.init)
        super.init()
        for row in rows {
            if showsHosts, row.access.capability == .contactHTTPS { row.setExpanded(true, animated: false) }
            row.onToggle = { [weak self, weak row] in
                guard let row else { return }
                row.setExpanded(!row.isExpanded, animated: true)
                self?.onResize()
            }
        }
        append(Self.card(before + rows))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// Without websites to list, the narrow sheet has the room.
    static func fitsCompactSheet(_ access: [PluginAccess]) -> Bool {
        !access.contains { $0.capability == .contactHTTPS }
    }

    static func card(_ rows: [NSView]) -> PrivacyCardLayout {
        let content = PrivacyVerticalLayout()
        for (index, row) in rows.enumerated() {
            if index > 0 { content.append(SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)) }
            content.append(row)
        }
        return PrivacyCardLayout(content: content)
    }
}

/// One Capability: what it is and what the Plugin needs it for, with a mark
/// on those that can change the user's content without asking each time. It
/// opens to exactly what it reaches.
final class PluginAccessRowView: PrivacyLayoutView {
    let access: PluginAccess
    private(set) var isExpanded = false
    var onToggle: () -> Void = {}
    private let title: HostLabel
    private let purpose: HostLabel
    private let badge: SettingsGlyphBadgeView
    private let mark: PluginHighRiskMarkView?
    private let opener: PluginAccessCaretButton
    private let details: PluginAccessDetailsView

    init(_ access: PluginAccess) {
        self.access = access
        title = HostLabel(access.title, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label)
        purpose = HostLabel(access.purpose, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        badge = SettingsGlyphBadgeView(access.capability.glyph)
        mark = access.capability.isHighRisk ? PluginHighRiskMarkView() : nil
        opener = PluginAccessCaretButton(access.title)
        details = PluginAccessDetailsView(access.details)
        super.init()
        spokenRole = .group
        setAccessibilityLabel(mark == nil ? access.title : localized("\(access.title), High Risk"))
        for view in [title, purpose, badge, mark, opener, details].compactMap({ $0 }) as [NSView] { addSubview(view) }
        details.isHidden = true
        if mark != nil { opener.toolTip = localized("It can change your content without asking you each time.") }
        opener.onPress = { [weak self] in self?.onToggle() }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        details.isHidden = !expanded
        opener.setExpanded(expanded, animated: animated)
        invalidatePrivacyLayout()
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s3
        let side = badge.intrinsicContentSize
        let x = PluginAccessListView.leading + side.width + gap
        let textWidth = max(1, width - x - inset)
        let markSize = mark?.intrinsicContentSize ?? .zero
        let titleWidth = max(1, textWidth - (mark == nil ? 0 : markSize.width + gap))
        let titleHeight = title.size(forWidth: titleWidth).height
        let purposeHeight = purpose.size(forWidth: textWidth).height
        let textHeight = titleHeight + HostStyle.Settings.subtitleGap + purposeHeight
        let height = max(HostStyle.Settings.Control.lg, textHeight + 2 * HostStyle.Settings.Space.s2)
        let y = (height - textHeight) / 2
        place(badge, x: PluginAccessListView.leading, y: (height - side.height) / 2, width: side.width, height: side.height, placing: placing)
        place(title, x: x, y: y, width: titleWidth, height: titleHeight, placing: placing)
        place(purpose, x: x, y: y + titleHeight + HostStyle.Settings.subtitleGap, width: textWidth, height: purposeHeight, placing: placing)
        if let mark {
            // On the title's first line; the purpose has the full width.
            let line = title.size(forWidth: .infinity).height
            place(mark, x: width - inset - markSize.width, y: y + (line - markSize.height) / 2,
                  width: markSize.width, height: markSize.height, placing: placing)
        }
        // The whole row opens it.
        place(opener, y: 0, width: width, height: height, placing: placing)
        guard isExpanded else { return height }
        let detailsWidth = width - PluginAccessListView.leading - inset
        let detailsHeight = details.contentHeight(forWidth: detailsWidth)
        place(details, x: PluginAccessListView.leading, y: height, width: detailsWidth, height: detailsHeight, placing: placing)
        return height + detailsHeight + HostStyle.Settings.Space.s3
    }
}

/// "High Risk", at the end of a row's title.
final class PluginHighRiskMarkView: PrivacyLayoutView {
    private let glyph = HostIconView(.triangleAlert.solid, size: 12, color: HostStyle.Status.warningGlyph)
    private let label = HostLabel(localized("High Risk"), style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)

    override init() {
        super.init()
        // The row's own name says it.
        label.accessibilityKind = .hidden
        addSubview(glyph)
        addSubview(label)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let text = label.intrinsicContentSize
        return NSSize(width: glyph.size + HostStyle.Settings.glyphGap + text.width, height: max(glyph.size, text.height))
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let text = label.intrinsicContentSize
        let height = max(glyph.size, text.height)
        place(glyph, y: pixelRounded((height - glyph.size) / 2), width: glyph.size, height: glyph.size, placing: placing)
        place(label, x: glyph.size + HostStyle.Settings.glyphGap, y: (height - text.height) / 2,
              width: text.width, height: text.height, placing: placing)
        return height
    }
}

/// The part of a row that opens it, with its caret at the leading edge.
final class PluginAccessCaretButton: PrivacyPlainButton {
    static let side: CGFloat = 12
    private let caret = HostIconView(.chevronRight, size: PluginAccessCaretButton.side, color: HostStyle.Chrome.secondary)
    private(set) var isExpanded = false

    init(_ name: String) {
        super.init()
        spokenName = name
        caret.wantsLayer = true
        addSubview(caret)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        guard expanded != isExpanded else { return }
        isExpanded = expanded
        let from = caret.layer?.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat ?? 0
        caret.icon = expanded ? .chevronDown : .chevronRight
        caret.stopTurning(forKey: "disclosure")
        if animated && !HostStyle.reduceMotion && window != nil {
            caret.turn(from: from + (expanded ? -.pi / 2 : .pi / 2), to: 0, duration: HostStyle.Settings.Disclosure.duration,
                       timing: HostStyle.Settings.Disclosure.timing, forKey: "disclosure")
        }
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    override func layout() {
        super.layout()
        caret.frame = NSRect(x: HostStyle.Settings.Space.s4, y: pixelRounded((bounds.height - Self.side) / 2),
                             width: Self.side, height: Self.side)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .disclosureTriangle }
    override func accessibilityPerformPress() -> Bool { onPress(); return true }
    override func isAccessibilityExpanded() -> Bool { isExpanded }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .expanded { return NSNumber(value: isExpanded) }
        return super.accessibilityAttributeValue(attribute)
    }
}

/// What the access covers, labels in one column, or above their lines where
/// there is no room for one.
final class PluginAccessDetailsView: PrivacyLayoutView {
    static let labelColumn: CGFloat = 104
    /// Narrower than this, a column would leave the lines too little.
    static let columnWidth: CGFloat = 320
    private let rows: [(label: HostLabel, lines: [HostLabel])]

    init(_ details: [PluginAccess.Detail]) {
        rows = details.map { detail in
            (HostLabel(detail.label, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary),
             detail.lines.map { HostLabel($0, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.label) })
        }
        super.init()
        for row in rows { ([row.label] + row.lines).forEach(addSubview) }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let leading = HostStyle.Settings.Space.s1 // Lines of 12/20.
        let isStacked = width < Self.columnWidth
        let labelWidth = isStacked ? width : Self.labelColumn
        let x = isStacked ? 0 : Self.labelColumn + HostStyle.Settings.Space.s3
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            // What it allows and whom it reaches read as two groups.
            if index > 0 { y += HostStyle.Settings.Space.s2 }
            let label = row.label.size(forWidth: labelWidth).height
            place(row.label, y: y + leading / 2, width: labelWidth, height: label, placing: placing)
            var bottom = isStacked ? y + label + leading : y
            for line in row.lines {
                let height = line.size(forWidth: max(1, width - x)).height
                place(line, x: x, y: bottom + leading / 2, width: width - x, height: height, placing: placing)
                bottom += height + leading
            }
            y = max(bottom, y + label + leading)
        }
        return y
    }
}
