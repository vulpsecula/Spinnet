import AppKit
import QuartzCore
import SpinnetCore

final class PluginDataManagementCardView: PrivacyVerticalLayout, NSTextFieldDelegate {
    private let model: PluginDataManagementModel
    private let privacy: PrivacyPermissionsModel
    private let rows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
    private let emptyRow = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s4)
    private let results = PrivacyVerticalLayout()
    private let searchRow = PluginSearchRow()
    private let heading: PrivacySectionHeading
    private let removePlugin: ((PluginDataEntry) -> Void)?
    private let empty = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let presenter = HostAlertPresenter()
    private var presented: HostAlertContent?
    private var pluginRows: [PluginID: PluginDataRow] = [:]
    private var visibleIDs: [PluginID] = []
    private lazy var showMore = PanelPillButton(title: localized("Show More Plugins"), prominent: false, action: model.showMore)

    init(model: PluginDataManagementModel, privacy: PrivacyPermissionsModel,
         removePlugin: ((PluginDataEntry) -> Void)? = nil) {
        self.model = model
        self.privacy = privacy
        self.removePlugin = removePlugin
        heading = PrivacySectionHeading(localized("Plugin Access & Data"), trailing: searchRow)
        super.init(width: HostStyle.Settings.columnWidth)
        append(heading, bottom: HostStyle.Settings.sectionHeadingGap)
        append(PrivacyCardLayout(content: rows))
        rows.spokenRole = .group
        rows.setAccessibilityLabel(localized("Plugin Access & Data"))
        emptyRow.append(empty)
        rows.append(emptyRow, top: HostStyle.Settings.Space.s3, bottom: HostStyle.Settings.Space.s3)
        rows.append(results)
        rows.append(showMore, top: HostStyle.Settings.Space.s2, bottom: HostStyle.Settings.Space.s2, fillsWidth: false)
        searchRow.field.delegate = self
        observe(model)
        observe(privacy)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didEndSheetNotification, object: nil)
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(sheetEnded),
                                               name: NSWindow.didEndSheetNotification, object: window)
        setNeedsModelUpdate()
    }

    func controlTextDidChange(_ notification: Notification) {
        model.search = searchRow.field.stringValue
    }

    override func applyModelState() {
        if searchRow.field.stringValue != model.search { searchRow.field.stringValue = model.search }
        heading.count = model.entries.count.formatted()
        let visible = model.visible
        emptyRow.isHidden = !visible.isEmpty
        empty.text = model.isLoading ? localized("Loading Plugins…") : localized("No matching Plugins.")
        results.isHidden = visible.isEmpty
        showMore.isHidden = !model.canShowMore

        let ids = visible.map(\.id)
        var retained: [PluginID: PluginDataRow] = [:]
        for entry in visible {
            let row = pluginRows[entry.id] ?? PluginDataRow(entry: entry, model: model, privacy: privacy, removePlugin: removePlugin)
            row.update(entry: entry, isOpen: model.expanded.contains(entry.id), storedBytes: model.storageUsage[entry.id])
            retained[entry.id] = row
        }
        if ids != visibleIDs {
            visibleIDs = ids
            var sequence: [PrivacyVerticalLayout.Row] = []
            for id in ids {
                if !sequence.isEmpty { sequence.append(.init(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))) }
                if let row = retained[id] { sequence.append(.init(view: row)) }
            }
            results.setRows(sequence)
        }
        pluginRows = retained
        rows.invalidatePrivacyLayout()
        presentAlert()
    }

    private func presentAlert() {
        guard let window else { return }
        let content: HostAlertContent?
        if let entry = model.pendingClear {
            content = HostAlertContent(
                title: localized("Clear Plugin Data?"),
                message: localized("Clear settings, Plugin Storage, credentials, access decisions and view preferences for \(entry.name)? Its Menu Items and installed package remain."),
                buttons: [.init(title: localized("Cancel"), role: .cancel, id: "cancel"),
                          .init(title: localized("Clear Plugin Data"), role: .destructive, id: "clear")])
        } else if let failure = model.failure {
            content = HostAlertContent(title: localized("Could Not Manage Plugin Data"), message: failure,
                                       buttons: [.init(title: localized("OK"), role: .cancel, id: "ok")])
        } else {
            content = nil
        }
        guard presented != nil || window.attachedSheet == nil else { return }
        presented = content
        presenter.update(content, over: window) { [weak self] id in
            guard let self else { return }
            self.presented = nil
            self.presenter.update(nil, over: self.window) { _ in }
            switch id {
            case "clear":
                self.model.confirmClear()
                if self.model.pendingClear != nil { self.model.cancelClear() }
            case "cancel": self.model.cancelClear()
            case "ok": self.model.failure = nil
            default: break
            }
        }
    }

    @objc private func sheetEnded() {
        // The alert's button completion gets the first opportunity to apply
        // its action. A sheet closed by another route uses its cancel action.
        let ending = presented
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window?.attachedSheet == nil else { return }
            if let ending, self.presented == ending {
                self.presented = nil
                self.presenter.update(nil, over: self.window) { _ in }
                if ending.buttons.contains(where: { $0.id == "cancel" }) {
                    self.model.cancelClear()
                } else {
                    self.model.failure = nil
                }
            }
            self.setNeedsModelUpdate()
        }
    }
}

private final class PluginSearchRow: PrivacyLayoutView {
    let field = PluginSearchField()
    private let icon = HostIconView(.magnifyingGlass, size: 14, color: HostStyle.Chrome.secondary)

    override init() {
        super.init()
        addSubview(icon)
        addSubview(field)
        layer?.cornerRadius = HostStyle.Settings.Control.sm / 2
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 200, height: HostStyle.Settings.Control.sm)
    }

    override func updateLayerColors() { layer?.backgroundColor = HostStyle.Settings.fill.cgColor }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let height = HostStyle.Settings.Control.sm
        let inset = HostStyle.Settings.Space.s3
        let iconSize = icon.size
        place(icon, x: inset, y: (height - iconSize) / 2, width: iconSize, height: iconSize, placing: placing)
        // The search glyph sits 4 from the placeholder (DESIGN.md, the grid).
        let textX = inset + iconSize + HostStyle.Settings.glyphGap
        let fieldWidth = max(1, width - textX - inset)
        let textHeight = field.textHeight(width: fieldWidth)
        place(field, x: textX, y: pixelRounded((height - textHeight) / 2), width: fieldWidth,
              height: textHeight, placing: placing)
        return height
    }
}

private final class PluginSearchField: NSTextField, HostEnvironmentReading {
    private let displayLabel = HostLabel(style: HostTextStyle(size: 13))
    private let inputColor = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.98, darkAlpha: 0.98)
    private let promptColor = HostStyle.dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.8)

    init() {
        super.init(frame: .zero)
        cell = PluginSearchFieldCell(textCell: "")
        isBordered = false
        isBezeled = false
        drawsBackground = false
        isEditable = true
        placeholderString = localized("Search Plugins")
        cell?.isScrollable = true
        cell?.wraps = false
        setAccessibilityElement(true)
        displayLabel.accessibilityKind = .hidden
        displayLabel.lineLimit = 1
        addSubview(displayLabel)
        textColor = inputColor
        refreshLabel()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.textField.rawValue
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hostEnvironmentDidChange()
    }

    func hostEnvironmentDidChange() {
        font = HostTextStyle(size: 13).nsFont(scale: hostEnvironment.textScale)
        displayLabel.hostEnvironmentDidChange()
        superview?.needsLayout = true
    }

    func textHeight(width: CGFloat) -> CGFloat {
        let descent = -(font?.descender ?? 0)
        // A plain text field rounds its descender to the pixel grid. A
        // HostLabel reserves the full descender for wrapping text.
        let extra = max(0, ceil(descent) - pixelRounded(descent))
        return displayLabel.size(forWidth: width).height - extra
    }

    override var stringValue: String {
        didSet { refreshLabel() }
    }

    override func draw(_ dirtyRect: NSRect) {}

    override func layout() {
        super.layout()
        displayLabel.frame = NSRect(x: 0, y: 0, width: bounds.width,
                                    height: displayLabel.size(forWidth: bounds.width).height)
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        displayLabel.isHidden = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        refreshLabel()
        displayLabel.isHidden = false
    }

    private func refreshLabel() {
        displayLabel.text = stringValue.isEmpty ? placeholderString ?? "" : stringValue
        displayLabel.textColor = stringValue.isEmpty ? promptColor : inputColor
    }

}

private final class PluginSearchFieldCell: NSTextFieldCell {
    // SwiftUI's plain field draws its text from its leading edge.
    private func textFrame(_ frame: NSRect) -> NSRect {
        NSRect(x: frame.minX - 2, y: frame.minY, width: frame.width + 4, height: frame.height)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: textFrame(rect), in: controlView, editor: textObj, delegate: delegate,
                     start: selStart, length: selLength)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: textFrame(rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }
}

private final class PluginDataRow: PrivacyLayoutView {
    private var entry: PluginDataEntry
    private let model: PluginDataManagementModel
    private let privacy: PrivacyPermissionsModel
    private let removePlugin: ((PluginDataEntry) -> Void)?
    private let header: PluginDataRowButton
    private let details = PrivacyVerticalLayout()
    private var capabilities: [PluginCapabilityRow] = []
    private var storedData: PluginAccessDetailRow?
    private var detailsEntry: PluginDataEntry?
    private var animateToggle = false

    init(entry: PluginDataEntry, model: PluginDataManagementModel, privacy: PrivacyPermissionsModel,
         removePlugin: ((PluginDataEntry) -> Void)?) {
        self.entry = entry
        self.model = model
        self.privacy = privacy
        self.removePlugin = removePlugin
        header = PluginDataRowButton(entry: entry)
        super.init()
        addSubview(header)
        addSubview(details)
        details.isHidden = true
        header.onPress = { [weak self] in
            guard let self else { return }
            self.animateToggle = true
            self.model.toggleDetails(self.entry.id)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(entry: PluginDataEntry, isOpen: Bool, storedBytes: Int?) {
        if self.entry != entry {
            self.entry = entry
            header.update(entry: entry)
        }
        if isOpen {
            if detailsEntry != entry { buildDetails() }
            capabilities.forEach { $0.updateDecision() }
            storedData?.updateStatus(storedBytes.map {
                ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
            } ?? localized("Size unavailable"), color: HostStyle.Chrome.tertiary)
        } else if let window, let focused = window.firstResponder as? NSView, focused.isDescendant(of: details),
                  !window.makeFirstResponder(header) {
            // Collapsed by a click, which moves no focus to the header: the
            // keys leave the hidden details all the same.
            window.makeFirstResponder(nil)
        }
        details.isHidden = !isOpen
        header.setExpanded(isOpen, animated: animateToggle && window != nil)
        animateToggle = false
        invalidatePrivacyLayout()
    }

    private func buildDetails() {
        capabilities = []
        if entry.status == .installed, let manifest = entry.manifest {
            capabilities = manifest.capabilities.map { PluginCapabilityRow(capability: $0, manifest: manifest, privacy: privacy) }
        }
        var rows = capabilities.map { PrivacyVerticalLayout.Row(view: $0) }
        let storedData = PluginAccessDetailRow(title: localized("Stored Data"))
        self.storedData = storedData
        rows.append(.init(view: storedData))
        let clear = PrivacyFooterLink(localized("Clear Plugin Data…"),
                                      accessibilityLabel: localized("Clear Plugin Data: \(entry.name)"), destructive: true) { [weak self] in
            guard let self else { return }
            self.model.requestClear(self.entry)
        }
        var links = [clear]
        if entry.status == .installed {
            links.append(PrivacyFooterLink(localized("Plugin Settings…")) { [weak self] in
                guard let self else { return }
                self.privacy.showPluginSettings(self.entry.id)
            })
        }
        if entry.status != .removed, let removePlugin {
            links.append(PrivacyFooterLink(localized("Remove Plugin…"), destructive: true) { [weak self] in
                guard let self else { return }
                removePlugin(self.entry)
            })
        }
        rows.append(.init(view: PrivacyFooterStrip(links)))
        details.setRows(rows)
        detailsEntry = entry
    }

    override func accessibilityChildren() -> [Any]? {
        [header] + (details.isHidden ? [] : NSAccessibility.unignoredChildren(from: [details]))
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let headerHeight = HostStyle.Settings.Control.lg
        place(header, y: 0, width: width, height: headerHeight, placing: placing)
        guard !details.isHidden else { return headerHeight }
        let height = details.contentHeight(forWidth: width)
        place(details, y: headerHeight, width: width, height: height, placing: placing)
        return headerHeight + height
    }
}

private final class PluginDataRowButton: PrivacyPlainButton {
    private let badge = HostView()
    private let icon = MenuItemIconImageView(icon: .neutral, side: HostStyle.Settings.badgeSize, symbolPointSize: 12)
    private let fallback = HostIconView(.puzzlePiece, size: 12, color: HostStyle.Chrome.secondary)
    private let name = HostLabel(style: HostStyle.Settings.Font.bodyStrong)
    private let count = HostLabel(style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.secondary)
    private let status = SettingsStatusPill(text: "")
    private let caret = HostIconView(.caretDown, size: 12, color: HostStyle.Chrome.secondary)
    private var expanded = false

    init(entry: PluginDataEntry) {
        super.init()
        badge.layer?.cornerRadius = HostStyle.Settings.badgeSize / 2
        badge.addSubview(icon)
        badge.addSubview(fallback)
        name.accessibilityKind = .hidden
        name.lineLimit = 1
        count.accessibilityKind = .hidden
        caret.wantsLayer = true
        for view in [badge, name, count, status, caret] { addSubview(view) }
        update(entry: entry)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(entry: PluginDataEntry) {
        name.text = entry.name
        spokenName = entry.name
        spokenValue = entry.managementStatus
        let installed = entry.status == .installed
        count.isHidden = !installed
        status.isHidden = installed
        if installed {
            let total = entry.manifest?.capabilities.count ?? 0
            count.text = total == 1 ? localized("1 Capability") : localized("\(total) Capabilities")
        } else {
            status.text = entry.status == .refused ? localized("Refused") : localized("Removed · Data kept")
            status.tone = entry.status == .refused ? .failed : .neutral
        }
        icon.icon = entry.managementIcon
        icon.isHidden = entry.manifest?.icon == nil
        fallback.isHidden = !icon.isHidden
        fallback.color = installed ? HostStyle.accent : HostStyle.Chrome.secondary
        icon.tint = installed ? HostStyle.accent : HostStyle.Chrome.secondary
        refreshBadge()
        needsLayout = true
    }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        spokenHint = expanded ? localized("Hide Access") : localized("Manage Access")
        guard self.expanded != expanded else { return }
        self.expanded = expanded
        let previousRotation = caret.layer?.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat ?? 0
        caret.icon = expanded ? .caretUp : .caretDown
        caret.stopTurning(forKey: "disclosure")
        if animated && !HostStyle.reduceMotion {
            caret.turn(from: previousRotation + (expanded ? -.pi : .pi), to: 0,
                       duration: HostStyle.Settings.Disclosure.duration,
                       timing: HostStyle.Settings.Disclosure.timing, forKey: "disclosure")
        }
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .disclosureTriangle }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onPress()
        return true
    }
    override func isAccessibilityExpanded() -> Bool { expanded }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .expanded { return NSNumber(value: expanded) }
        return super.accessibilityAttributeValue(attribute)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshBadge()
    }

    private func refreshBadge() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            badge.layer?.backgroundColor = icon.icon.picture != nil ? nil
                : (status.isHidden ? HostStyle.faded(HostStyle.accent, HostStyle.Settings.badgeTint) : HostStyle.Settings.fill).cgColor
        }
    }

    override func layout() {
        super.layout()
        let inset = HostStyle.Settings.Space.s4
        let side = HostStyle.Settings.badgeSize
        func centered(_ height: CGFloat) -> CGFloat { pixelRounded((bounds.height - height) / 2) }
        badge.frame = NSRect(x: inset, y: centered(side), width: side, height: side)
        icon.frame = badge.bounds
        let offset = (side - fallback.size) / 2
        fallback.frame = NSRect(x: offset, y: offset, width: fallback.size, height: fallback.size)
        caret.frame = NSRect(x: bounds.width - inset - caret.size, y: centered(caret.size),
                             width: caret.size, height: caret.size)
        let trailing: NSView = status.isHidden ? count : status
        let tail = trailing.intrinsicContentSize
        trailing.frame = NSRect(x: caret.frame.minX - HostStyle.Settings.Space.s3 - tail.width,
                                y: centered(tail.height), width: tail.width, height: tail.height)
        let textX = badge.frame.maxX + HostStyle.Settings.Space.s3
        let height = name.intrinsicContentSize.height
        name.frame = NSRect(x: textX, y: centered(height),
                            width: max(0, trailing.frame.minX - HostStyle.Settings.Space.s2 - textX), height: height)
    }
}

extension PluginDataEntry {
    var managementIcon: MenuItemIcon {
        guard let manifest, status != .removed else { return .neutral }
        return MenuItemIcon.resolve(pluginIcon: manifest.icon, primaryAvailability: .available)
    }

    var managementStatus: String {
        let count = manifest?.capabilities.count ?? 0
        let capabilities = count == 1 ? localized("1 Capability") : localized("\(count) Capabilities")
        switch status {
        case .installed: return count == 0 ? localized("Installed") : localized("Installed · \(capabilities)")
        case .refused: return localized("Refused Plugin · no access")
        case .removed: return localized("Removed · Data Kept")
        }
    }
}
