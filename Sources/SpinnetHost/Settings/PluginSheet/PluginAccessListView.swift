import AppKit
import SpinnetCore

/// The access a Plugin asks for as rows with a switch each, what it needs
/// apart from what is optional. Its own sheet and the ones that install or
/// update it show the same rows.
final class PluginAccessListView: PrivacyVerticalLayout {
    struct State: Equatable {
        var on: Set<PluginCapability>
        /// What an update asked for and the user has not decided on, with the
        /// version that asked.
        var fresh: [PluginCapability: String] = [:]
    }

    private let pluginName: String
    private let beforeInstall: Bool
    /// A sheet with nothing but these rows says in each what it reaches.
    private let isCompact: Bool
    private let showsBadges: Bool
    /// One Plugin's part of a sheet about several: a single card with every
    /// row open, which says nothing more about a switch that is off.
    private let isGrouped: Bool
    private let leadingRows: (CGFloat) -> [NSView]
    private let trailingRows: (CGFloat) -> [NSView]
    private let onChange: (PluginCapability, Bool) -> Void
    private var opened: Set<PluginCapability>
    private(set) var access: [PluginAccess] = []
    private(set) var state = State(on: [])
    private(set) var rows: [PluginAccessRowView] = []
    private weak var needed: PrivacySectionHeading?

    /// `leadingRows` and `trailingRows` join the first card, as the App a
    /// Plugin connects to; they start where its rows do.
    init(pluginName: String, access: [PluginAccess], state: State, beforeInstall: Bool = false, isCompact: Bool = false,
         showsBadges: Bool = false, isGrouped: Bool = false, leadingRows: @escaping (CGFloat) -> [NSView] = { _ in [] },
         trailingRows: @escaping (CGFloat) -> [NSView] = { _ in [] }, onChange: @escaping (PluginCapability, Bool) -> Void) {
        self.pluginName = pluginName
        self.beforeInstall = beforeInstall
        self.isCompact = isCompact
        self.showsBadges = showsBadges
        self.isGrouped = isGrouped
        self.leadingRows = leadingRows
        self.trailingRows = trailingRows
        self.onChange = onChange
        opened = isGrouped ? Set(access.map(\.capability)) : isCompact ? [] : [.contactHTTPS]
        super.init()
        update(access: access, state: state)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// A sheet that lists little is narrow and says it all in the rows.
    static func fitsCompactSheet(_ access: [PluginAccess]) -> Bool {
        !access.contains { $0.capability == .contactHTTPS } && Set(access.map(\.isOptional)).count < 2
    }

    func update(access: [PluginAccess], state: State) {
        let changed = self.access != access || self.state.fresh != state.fresh || rows.isEmpty
        self.access = access
        self.state = state
        if changed { build() }
        for (row, item) in zip(rows, sorted) { update(row, item) }
        let needs = access.filter { !$0.isOptional }
        needed?.count = localized("\(needs.filter { state.on.contains($0.capability) }.count) of \(needs.count) on")
    }

    /// What an update just asked for comes first.
    private var sorted: [PluginAccess] {
        let sections = [access.filter { !$0.isOptional }, access.filter(\.isOptional)]
        return sections.flatMap { section in
            section.filter { state.fresh[$0.capability] != nil } + section.filter { state.fresh[$0.capability] == nil }
        }
    }

    private func build() {
        let isExpandable = { (item: PluginAccess) in self.isCompact ? item.hasMoreToSay : !item.details.isEmpty }
        let keepsCaretColumn = access.contains(where: isExpandable)
        rows = sorted.map { item in
            let row = PluginAccessRowView(item, isExpandable: isExpandable(item), keepsCaretColumn: keepsCaretColumn,
                                          badge: showsBadges ? SettingsGlyphBadgeView(PluginReachGroup(item.capability).icon) : nil) { [weak self] on in
                self?.onChange(item.capability, on)
            }
            row.setExpanded(opened.contains(item.capability) && isExpandable(item), animated: false)
            row.onToggle = { [weak self, weak row] in
                guard let self, let row else { return }
                if self.opened.remove(item.capability) == nil { self.opened.insert(item.capability) }
                row.setExpanded(self.opened.contains(item.capability), animated: true)
            }
            return row
        }
        let leading = HostStyle.Settings.Space.s4 + (keepsCaretColumn ? PluginAccessCaretButton.side + HostStyle.Settings.Space.s3 : 0)
        let before = leadingRows(leading)
        let after = trailingRows(leading)
        if isGrouped {
            setRows([Row(view: Self.card(before + rows + after))])
            return
        }
        let needs = rows.filter { !$0.access.isOptional }
        let optional = rows.filter(\.access.isOptional)
        var sections: [Row] = []
        func add(_ title: String?, _ rows: [NSView]) {
            guard !rows.isEmpty else { return }
            var top = sections.isEmpty ? 0 : HostStyle.Settings.Space.s5
            if let title {
                let heading = PrivacySectionHeading(title)
                if title == localized("Needed") { needed = heading }
                sections.append(Row(view: heading, top: top, bottom: HostStyle.Settings.Space.s2))
                top = 0
            }
            sections.append(Row(view: Self.card(rows), top: top))
        }
        add(needs.isEmpty || isCompact && optional.isEmpty ? nil : localized("Needed"), before + needs + after)
        // An update that only adds optional access has nothing to tell it from.
        let isAllNew = needs.isEmpty && access.allSatisfy { state.fresh[$0.capability] != nil }
        add(isAllNew ? nil : localized("Optional"), optional)
        setRows(sections)
    }

    static func card(_ rows: [NSView]) -> PrivacyCardLayout {
        let content = PrivacyVerticalLayout()
        for (index, row) in rows.enumerated() {
            row.removeFromSuperview()
            if index > 0 { content.append(SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)) }
            content.append(row)
        }
        return PrivacyCardLayout(content: content)
    }

    private func update(_ row: PluginAccessRowView, _ item: PluginAccess) {
        let isOn = state.on.contains(item.capability)
        row.toggle.isOn = isOn
        if let version = state.fresh[item.capability], !isOn {
            row.text.update(detail: localized("New in \(version)"), dot: HostStyle.Status.needsAttention)
        } else if !isOn, !isGrouped, let consequence = item.consequence(pluginName: pluginName, beforeInstall: beforeInstall) {
            row.text.update(warning: consequence)
        } else {
            row.text.update(detail: isCompact ? item.scope : nil)
        }
    }
}

/// One access row: a caret that opens what it reaches, its title and what
/// is wrong with it, and its switch.
final class PluginAccessRowView: PrivacyLayoutView {
    let access: PluginAccess
    let text: SettingsRowLines
    let toggle: GeneralSettingsToggle
    var onToggle: () -> Void = {}
    private(set) var isExpanded = false
    private let opener: PluginAccessCaretButton?
    private let keepsCaretColumn: Bool
    private let badge: NSView?
    private let details: PluginAccessDetailsView

    init(_ access: PluginAccess, isExpandable: Bool, keepsCaretColumn: Bool, badge: NSView? = nil,
         onChange: @escaping (Bool) -> Void) {
        self.access = access
        self.keepsCaretColumn = keepsCaretColumn
        self.badge = badge
        text = SettingsRowLines(access.title)
        toggle = GeneralSettingsToggle(label: access.title, onChange: onChange)
        opener = isExpandable ? PluginAccessCaretButton(access.title) : nil
        details = PluginAccessDetailsView(access.details)
        super.init()
        spokenRole = .group
        setAccessibilityLabel(access.title)
        for view in [text, badge, opener, toggle, details].compactMap({ $0 }) as [NSView] { addSubview(view) }
        details.isHidden = true
        opener?.onPress = { [weak self] in self?.onToggle() }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        guard let opener, expanded != isExpanded else { return }
        isExpanded = expanded
        details.isHidden = !expanded
        opener.setExpanded(expanded, animated: animated)
        invalidatePrivacyLayout()
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s3
        let caret = PluginAccessCaretButton.side
        var x = inset + (keepsCaretColumn ? caret + gap : 0)
        let badgeSize = badge?.intrinsicContentSize ?? .zero
        let badgeX = x
        if badge != nil { x += badgeSize.width + gap }
        let switchSize = toggle.intrinsicContentSize
        let textWidth = max(1, width - x - gap - switchSize.width - inset)
        let textHeight = text.contentHeight(forWidth: textWidth)
        let height = max(HostStyle.Settings.Control.lg, textHeight + 2 * HostStyle.Settings.Space.s2)
        if let badge {
            place(badge, x: badgeX, y: (height - badgeSize.height) / 2, width: badgeSize.width, height: badgeSize.height, placing: placing)
        }
        place(text, x: x, y: (height - textHeight) / 2, width: textWidth, height: textHeight, placing: placing)
        // The whole row up to the switch opens it.
        if let opener { place(opener, y: 0, width: width - inset - switchSize.width - gap, height: height, placing: placing) }
        place(toggle, x: width - inset - switchSize.width, y: (height - switchSize.height) / 2,
              width: switchSize.width, height: switchSize.height, placing: placing)
        guard isExpanded else { return height }
        let detailsX = inset + caret + gap
        let detailsWidth = width - detailsX - inset
        let detailsHeight = details.contentHeight(forWidth: detailsWidth)
        place(details, x: detailsX, y: height, width: detailsWidth, height: detailsHeight, placing: placing)
        return height + detailsHeight + HostStyle.Settings.Space.s3
    }
}

/// The part of a row that opens it, with its caret at the leading edge.
final class PluginAccessCaretButton: PrivacyPlainButton {
    static let side: CGFloat = 12
    private let caret = HostIconView(.caretRight, size: PluginAccessCaretButton.side, color: HostStyle.Chrome.secondary)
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
        caret.icon = expanded ? .caretDown : .caretRight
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

/// "Used by" and what else the access says, labels in one column.
final class PluginAccessDetailsView: PrivacyLayoutView {
    static let labelColumn: CGFloat = 104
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
        let gap = HostStyle.Settings.Space.s3
        let leading = HostStyle.Settings.Space.s1 // Lines of 12/20.
        var y: CGFloat = 0
        for row in rows {
            let label = row.label.size(forWidth: Self.labelColumn).height
            place(row.label, y: y + leading / 2, width: Self.labelColumn, height: label, placing: placing)
            var bottom = y
            let x = Self.labelColumn + gap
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
