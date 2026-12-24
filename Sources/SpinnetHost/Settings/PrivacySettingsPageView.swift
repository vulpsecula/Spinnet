import AppKit
import SpinnetCore

final class PrivacySettingsPageView: HostView {
    private let privacy: PrivacyPermissionsModel
    private let clipboardHistory: ClipboardHistorySettingsModel
    private let pluginData: PluginDataManagementModel
    private let menuEditor: MenuEditorModel
    private var pluginRefreshToken: Int
    private let scroll: SettingsPageScrollView
    private let systemHeading = PrivacySectionHeading(localized("System Permissions"))
    private let permissions: [PluginSystemPermission: PermissionRowView]
    private let backgroundOperations: BackgroundOperationsPermissionRowView
    private let clipboardCard: ClipboardHistoryCardView
    private var exclusionsFocus: UUID?

    convenience init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) {
        self.init(model: model, privacy: model.privacy, clipboardHistory: model.clipboardHistory, openURL: openURL)
    }

    init(model: SettingsWindowModel, privacy: PrivacyPermissionsModel, clipboardHistory: ClipboardHistorySettingsModel,
         openURL: @escaping (URL) -> Bool) {
        self.privacy = privacy
        self.clipboardHistory = clipboardHistory
        pluginData = model.pluginData
        menuEditor = model.menuEditor
        pluginRefreshToken = menuEditor.refreshToken
        let column = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
        column.append(systemHeading, bottom: HostStyle.Settings.sectionHeadingGap)
        let systemRows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
        var permissions: [PluginSystemPermission: PermissionRowView] = [:]
        let actionColumn = PermissionActionColumn()
        for permission in PluginSystemPermission.allCases {
            let row = PermissionRowView(tile: PermissionTile(permission: permission), title: permission.localizedTitle) {
                privacy.performAction(for: permission, openURL: openURL)
            }
            row.actionColumn = actionColumn
            permissions[permission] = row
            systemRows.append(row)
            systemRows.append(SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))
        }
        self.permissions = permissions
        backgroundOperations = BackgroundOperationsPermissionRowView(manage: privacy.manageBackgroundOperations)
        backgroundOperations.actionColumn = actionColumn
        systemRows.append(backgroundOperations)
        column.append(PrivacyCardLayout(content: systemRows), bottom: HostStyle.Settings.Space.s5)

        clipboardCard = ClipboardHistoryCardView(model: clipboardHistory)
        column.append(clipboardCard, bottom: HostStyle.Settings.Space.s5)
        column.append(PluginReachCardView(model: pluginData, privacy: privacy) { [weak menuEditor] in
            menuEditor?.requestPluginRemoval($0)
        }, bottom: HostStyle.Settings.Space.s5)
        column.append(PluginDataCardView(model: pluginData))
        scroll = SettingsPageScrollView(page: .privacyAndPermissions, column: column, width: HostStyle.Settings.columnWidth,
                                        top: HostStyle.Settings.Space.s5, bottom: HostStyle.Settings.Space.s8)
        super.init()
        setAccessibilityElement(false)
        pinGeneralContent(scroll)

        observe(model)
        observe(privacy)
        observe(clipboardHistory)
        observe(menuEditor)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
        privacy.refreshBackgroundOperationsStatusAsynchronously()
        pluginRefreshToken = menuEditor.refreshToken
        pluginData.refresh()
        clipboardHistory.refreshEntryCount()
        if exclusionsFocus != clipboardHistory.exclusionsFocus {
            exclusionsFocus = clipboardHistory.exclusionsFocus
            showNeverCollect()
        }
    }

    override func applyModelState() {
        if window != nil, pluginRefreshToken != menuEditor.refreshToken {
            pluginRefreshToken = menuEditor.refreshToken
            pluginData.refresh()
        }
        let grantedCount = permissions.keys.filter { privacy.isGranted($0) }.count
            + (privacy.backgroundOperationsStatus == .enabled ? 1 : 0)
        let total = permissions.count + 1
        systemHeading.count = localized("\(grantedCount) of \(total) granted")
        for (permission, row) in permissions {
            let granted = privacy.isGranted(permission)
            let status = privacy.statusTitle(for: permission)
            row.update(status: granted ? localized("Granted") : localized("Not granted"),
                       tone: granted ? .good : .attention,
                       note: !granted && status != localized("\(permission.localizedTitle) required") ? status : nil,
                       actionTitle: privacy.actionTitle(for: permission),
                       buttonTitle: granted ? localized("Open Settings") : localized("Enable"),
                       prominent: !granted,
                       restart: privacy.offersRestart(for: permission) ? privacy.restart : nil)
        }
        backgroundOperations.update(status: privacy.backgroundOperationsStatus,
                                    error: privacy.backgroundOperationsError, working: privacy.backgroundOperationsEnabling)
        if window != nil, exclusionsFocus != clipboardHistory.exclusionsFocus {
            exclusionsFocus = clipboardHistory.exclusionsFocus
            showNeverCollect()
        }
    }

    /// The Clipboard History window's Never Collect From comes here: the
    /// App list opens under its row.
    private func showNeverCollect() {
        // Let the column settle before converting the row's frame.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else { return }
            self.scroll.scroll(toTop: self.clipboardCard)
            self.layoutSubtreeIfNeeded()
            let picker = self.clipboardCard.picker
            if self.window?.attachedSheet == nil { picker.list.present(under: picker.popUp) }
        }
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

    /// Pinned by constraints, the height follows the width a layout pass gives.
    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = frame.width != newSize.width
        super.setFrameSize(newSize)
        if widthChanged && !translatesAutoresizingMaskIntoConstraints { invalidateIntrinsicContentSize() }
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

final class PrivacySectionHeading: PrivacyLayoutView {
    let title: HostLabel
    private let countLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let trailing: NSView?

    var count: String {
        get { countLabel.text }
        set {
            guard countLabel.text != newValue else { return }
            countLabel.text = newValue
            invalidatePrivacyLayout()
        }
    }

    init(_ text: String, trailing: NSView? = nil) {
        title = HostLabel(text, style: HostStyle.Settings.Font.bodyStrong)
        self.trailing = trailing
        super.init()
        title.accessibilityKind = .heading
        addSubview(title)
        addSubview(countLabel)
        if let trailing { addSubview(trailing) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: arrange(width: bounds.width > 0 ? bounds.width : HostStyle.Settings.columnWidth,
                                                               placing: false))
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let pad = HostStyle.Settings.Space.s1
        let gap = HostStyle.Settings.Space.s2
        let count = countLabel.intrinsicContentSize
        let tail = trailing?.intrinsicContentSize ?? .zero
        let available = max(1, width - 2 * pad - count.width - tail.width - 2 * gap)
        let size = title.size(forWidth: available)
        let height = max(HostStyle.Settings.Control.sm, size.height, tail.height)
        place(title, x: pad, y: (height - size.height) / 2, width: size.width, height: size.height, placing: placing)
        place(countLabel, x: pad + size.width + gap, y: (height - count.height) / 2,
              width: count.width, height: count.height, placing: placing)
        if let trailing {
            place(trailing, x: width - pad - tail.width, y: (height - tail.height) / 2,
                  width: tail.width, height: tail.height, placing: placing)
        }
        return height
    }
}

class PrivacyFooterLink: PrivacyPlainButton {
    init(_ title: String, accessibilityLabel: String? = nil, destructive: Bool = false, action: @escaping () -> Void) {
        super.init(title: title, style: HostStyle.Settings.Font.footer,
                   color: destructive ? HostStyle.Chrome.refusedText : HostStyle.accent,
                   accessibilityLabel: accessibilityLabel)
        label.attributedText = NSAttributedString(string: title, attributes: [
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ])
        onPress = action
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityRole() -> NSAccessibility.Role? { .link }
}

final class PrivacyFooterStrip: PrivacyLayoutView {
    private let links: [PrivacyFooterLink]
    private let divider = SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)

    init(_ links: [PrivacyFooterLink]) {
        self.links = links
        super.init()
        addSubview(divider)
        links.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s3
        var x = inset
        var y: CGFloat = 0
        var lineHeight = HostStyle.Settings.footerHeight
        place(divider, y: 0, width: width, height: HostStyle.Settings.hairline, placing: placing)
        for link in links {
            let size = link.intrinsicContentSize
            if x > inset && x + size.width > width - inset {
                x = inset
                y += lineHeight
                lineHeight = HostStyle.Settings.footerHeight
            }
            lineHeight = max(lineHeight, size.height)
            place(link, x: x, y: y + (lineHeight - size.height) / 2,
                  width: min(size.width, max(0, width - 2 * inset)), height: size.height, placing: placing)
            x += size.width + gap
        }
        return y + lineHeight
    }
}
