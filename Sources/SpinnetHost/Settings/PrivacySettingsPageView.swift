import AppKit
import SpinnetCore

final class PrivacySettingsPageView: HostView {
    private let privacy: PrivacyPermissionsModel
    private let clipboardHistory: ClipboardHistorySettingsModel
    private let pluginData: PluginDataManagementModel
    private let scroll: SettingsPageScrollView
    private let permissions: [PluginSystemPermission: PermissionRowView]
    private let backgroundOperations: BackgroundOperationsPermissionRowView
    private let clipboardCard: ClipboardHistorySettingsCardView
    private var exclusionsFocus: UUID?

    convenience init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) {
        self.init(model: model, privacy: model.privacy, clipboardHistory: model.clipboardHistory, openURL: openURL)
    }

    init(model: SettingsWindowModel, privacy: PrivacyPermissionsModel, clipboardHistory: ClipboardHistorySettingsModel,
         openURL: @escaping (URL) -> Bool) {
        self.privacy = privacy
        self.clipboardHistory = clipboardHistory
        pluginData = model.pluginData
        let column = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
        let opening = HostLabel(localized("Three separate layers of authority: what macOS lets Spinnet do, what Spinnet itself collects, and what each Plugin may use."),
                                style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        opening.lineSpacing = 2.5
        let introduction = PrivacyVerticalLayout(inset: 4, width: HostStyle.Settings.columnWidth)
        introduction.append(opening)
        column.append(introduction, bottom: 20)
        column.append(Self.heading(localized("macOS grants Spinnet"), title: localized("System Permissions"),
                                   detail: localized("Authority macOS gives Spinnet itself. Plugins never ask macOS directly.")),
                      bottom: 8)
        let systemRows = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s4, width: HostStyle.Settings.columnWidth, top: 2, bottom: 2)
        var permissions: [PluginSystemPermission: PermissionRowView] = [:]
        for permission in PluginSystemPermission.allCases {
            let row = PermissionRowView(tile: PermissionTile(permission: permission), title: permission.localizedTitle,
                                        detail: permission.localizedExplanation) {
                privacy.performAction(for: permission, openURL: openURL)
            }
            permissions[permission] = row
            systemRows.append(row)
            systemRows.append(SettingsRowDividerView())
        }
        self.permissions = permissions
        backgroundOperations = BackgroundOperationsPermissionRowView(manage: privacy.manageBackgroundOperations)
        systemRows.append(backgroundOperations)
        systemRows.append(SettingsRowDividerView())
        systemRows.append(HostLabel(localized("Input Monitoring is not requested. Screen Recording and app-specific Automation are requested only for an explicit feature action."),
                                    style: HostTextStyle(size: 11), color: HostStyle.Chrome.tertiary), top: 10, bottom: 12)
        column.append(PrivacyCardLayout(content: systemRows), bottom: 24)

        column.append(Self.heading(localized("Spinnet collects"), title: localized("Sensitive Data Collection"),
                                   detail: localized("Host-owned data such as Clipboard History always needs its own opt-in.")),
                      bottom: 8)
        clipboardCard = ClipboardHistorySettingsCardView(model: clipboardHistory)
        column.append(clipboardCard, bottom: 24)

        column.append(Self.heading(localized("Plugins use"), title: localized("Plugin Access & Data"),
                                   detail: localized("Each Plugin gets only the Capabilities you grant it, Plugin-wide.")),
                      bottom: 8)
        column.append(PluginDataManagementCardView(model: pluginData, privacy: privacy))
        scroll = SettingsPageScrollView(page: .privacyAndPermissions, column: column, width: HostStyle.Settings.columnWidth,
                                        top: HostStyle.Settings.Space.s5, bottom: HostStyle.Settings.Space.s8)
        super.init()
        setAccessibilityElement(false)
        pinGeneralContent(scroll)

        observe(model)
        observe(privacy)
        observe(clipboardHistory)
        observe(pluginData)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
        privacy.refreshBackgroundOperationsStatusAsynchronously()
        pluginData.refresh()
        if clipboardHistory.exclusionsFocus != nil { scrollToExclusions() }
    }

    override func applyModelState() {
        for (permission, row) in permissions {
            let granted = privacy.isGranted(permission)
            let status = privacy.statusTitle(for: permission)
            row.update(status: granted ? localized("Granted") : localized("Not granted"),
                       tone: granted ? .good : .neutral,
                       note: !granted && status != localized("\(permission.localizedTitle) required") ? status : nil,
                       actionTitle: privacy.actionTitle(for: permission),
                       restart: privacy.offersRestart(for: permission) ? privacy.restart : nil)
        }
        backgroundOperations.update(status: privacy.backgroundOperationsStatus,
                                    error: privacy.backgroundOperationsError, working: privacy.backgroundOperationsEnabling)
        if exclusionsFocus != clipboardHistory.exclusionsFocus {
            exclusionsFocus = clipboardHistory.exclusionsFocus
            scrollToExclusions()
        }
    }

    private func scrollToExclusions() {
        guard window != nil else { return }
        // Let the column settle before converting the exclusion heading's frame.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else { return }
            self.scroll.scroll(toTop: self.clipboardCard.exclusionsHeading)
        }
    }

    private static func heading(_ section: String, title: String, detail: String) -> NSView {
        let heading = PrivacyVerticalLayout(inset: 4, width: HostStyle.Settings.columnWidth)
        heading.append(HostLabel(section, style: HostStyle.Settings.Font.caption, color: HostStyle.Chrome.tertiary), bottom: 2)
        let titleLabel = HostLabel(title, style: HostStyle.Settings.Font.cta, color: HostStyle.Chrome.label)
        titleLabel.accessibilityKind = .heading
        heading.append(titleLabel)
        heading.append(HostLabel(detail, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary), top: 2)
        return heading
    }
}

/// Rows in these cards can wrap, and the half-point dividers contribute to
/// the positions of all the rows below them.
class PrivacyLayoutView: HostView {
    var spokenRole: NSAccessibility.Role? {
        didSet { setAccessibilityElement(spokenRole != nil) }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { spokenRole ?? super.accessibilityRole() }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role, let spokenRole { return spokenRole.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }

    func contentHeight(forWidth width: CGFloat) -> CGFloat { arrange(width: width, placing: false) }
    func arrange(width: CGFloat, placing: Bool) -> CGFloat { 0 }

    override func layout() {
        super.layout()
        _ = arrange(width: bounds.width, placing: true)
    }

    var alignsLabelsToPixels: Bool { true }

    func place(_ view: NSView, x: CGFloat = 0, y: CGFloat, width: CGFloat, height: CGFloat, placing: Bool) {
        guard placing else { return }
        let originY: CGFloat
        if alignsLabelsToPixels, view is HostLabel, let root = window?.contentView {
            let top = root.bounds.height - convert(NSPoint(x: x, y: y), to: nil).y
            originY = y + pixelRounded(top) - top
        } else {
            originY = y
        }
        view.frame = NSRect(x: x, y: originY, width: max(0, width), height: max(0, height))
    }

    func contentHeight(of view: NSView, width: CGFloat) -> CGFloat {
        if let row = view as? PrivacyLayoutView { return row.contentHeight(forWidth: width) }
        if let label = view as? HostLabel { return label.size(forWidth: width).height }
        return view.intrinsicContentSize.height
    }

    func invalidatePrivacyLayout() {
        invalidateIntrinsicContentSize()
        needsLayout = true
        var ancestor = superview
        while let view = ancestor {
            if let layout = view as? PrivacyLayoutView {
                layout.invalidatePrivacyLayout()
                break
            }
            ancestor = view.superview
        }
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        invalidatePrivacyLayout()
    }
}

class PrivacyVerticalLayout: PrivacyLayoutView {
    struct Row {
        let view: NSView
        var top: CGFloat = 0
        var bottom: CGFloat = 0
        var fillsWidth = true
    }

    private let inset: CGFloat
    private let width: CGFloat?
    private let top: CGFloat
    private let bottom: CGFloat
    private var rows: [Row] = []

    init(inset: CGFloat = 0, width: CGFloat? = nil, top: CGFloat = 0, bottom: CGFloat = 0) {
        self.inset = inset
        self.width = width
        self.top = top
        self.bottom = bottom
        super.init()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func append(_ view: NSView, top: CGFloat = 0, bottom: CGFloat = 0, fillsWidth: Bool = true) {
        rows.append(Row(view: view, top: top, bottom: bottom, fillsWidth: fillsWidth))
        addSubview(view)
        invalidatePrivacyLayout()
    }

    func setRows(_ rows: [Row]) {
        let retained = Set(rows.map { ObjectIdentifier($0.view) })
        for row in self.rows where !retained.contains(ObjectIdentifier(row.view)) {
            row.view.removeFromSuperview()
        }
        for row in rows where row.view.superview !== self { addSubview(row.view) }
        self.rows = rows
        invalidatePrivacyLayout()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: contentHeight(forWidth: width ?? bounds.width))
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let available = max(0, width - 2 * inset)
        var y = top
        for row in rows where !row.view.isHidden {
            y += row.top
            let width = row.fillsWidth ? available : min(available, row.view.intrinsicContentSize.width)
            let height = contentHeight(of: row.view, width: width)
            place(row.view, x: inset, y: y, width: width, height: height, placing: placing)
            y += height + row.bottom
        }
        return y + bottom
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: rows.filter { !$0.view.isHidden }.map(\.view))
    }
}

/// Makes the card's outer height follow the same unrounded content geometry
/// as the column, including its half-point dividers.
class PrivacyCardLayout: PrivacyLayoutView {
    private let content: PrivacyVerticalLayout

    init(content: PrivacyVerticalLayout) {
        self.content = content
        super.init()
        setAccessibilityElement(false)
        let card = SettingsCardView()
        pinGeneralContent(card)
        card.contentView.pinGeneralContent(content)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { content.intrinsicContentSize }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        content.contentHeight(forWidth: width)
    }
}

/// Plain AppKit buttons in the Privacy cards use the same Host labels and
/// Phosphor glyphs as the surrounding rows.
class PrivacyPlainButton: NSButton, HostEnvironmentReading {
    let label: HostLabel
    var onPress: () -> Void = {}
    var spokenName: String?
    var spokenValue: String?
    var spokenHint: String?
    private let icon: HostIconView?
    private let side: CGFloat?

    init(title: String = "", style: HostTextStyle = HostStyle.TextStyle.body, color: NSColor = .labelColor,
         accessibilityLabel: String? = nil, icon: HostIconView? = nil, side: CGFloat? = nil) {
        label = HostLabel(title, style: style, color: color)
        spokenName = accessibilityLabel ?? title
        self.icon = icon
        self.side = side
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(press)) { [weak self] in
            guard let self else { return }
            self.alphaValue = self.isHighlighted ? 0.65 : 1
        }
        label.accessibilityKind = .hidden
        addSubview(label)
        if let icon { addSubview(icon) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        if let side { return NSSize(width: side, height: side) }
        return label.intrinsicContentSize
    }

    override func layout() {
        super.layout()
        label.frame = bounds
        if let icon {
            let side = icon.size
            icon.frame = NSRect(x: pixelRounded(bounds.midX - side / 2), y: pixelRounded(bounds.midY - side / 2),
                                width: side, height: side)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard super.hitTest(point) != nil else { return nil }
        if side != nil, !settingsCapsule(bounds).contains(convert(point, from: superview)) { return nil }
        return self
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        hostEnvironmentDidChange()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { spokenName }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { spokenValue }
    override func accessibilityHelp() -> String? { spokenHint }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .description: return accessibilityLabel()
        case .title: return nil
        case .value: return accessibilityValue()
        case .help: return accessibilityHelp()
        case .enabled: return NSNumber(value: isEnabled)
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func press() { if isEnabled { onPress() } }
}
