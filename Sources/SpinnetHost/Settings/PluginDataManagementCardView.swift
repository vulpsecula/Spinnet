import AppKit
import SpinnetCore

final class PluginDataManagementCardView: PrivacyCardLayout, NSTextFieldDelegate {
    private let model: PluginDataManagementModel
    private let privacy: PrivacyPermissionsModel
    private let rows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth - 2 * HostStyle.Settings.Space.s4)
    private let results = PluginDataResultsView()
    private let searchRow = PluginSearchRow()
    private let empty = HostLabel(style: HostTextStyle(size: 12), color: HostStyle.Chrome.secondary)
    private let presenter = HostAlertPresenter()
    private var presented: HostAlertContent?
    private var pluginRows: [PluginID: PluginDataRow] = [:]
    private var visibleIDs: [PluginID] = []
    private lazy var showMore = PanelPillButton(title: localized("Show More Plugins"), prominent: false, action: model.showMore)

    init(model: PluginDataManagementModel, privacy: PrivacyPermissionsModel) {
        self.model = model
        self.privacy = privacy
        let inset = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s4, width: HostStyle.Settings.columnWidth, top: 2, bottom: 2)
        super.init(content: inset)
        inset.append(rows)
        rows.spokenRole = .group
        rows.setAccessibilityLabel(localized("Plugin Access & Data"))
        rows.append(searchRow, top: 14, bottom: 6)
        rows.append(empty, top: 12, bottom: 12)
        rows.append(results)
        rows.append(showMore, top: 8, bottom: 8, fillsWidth: false)
        rows.append(SettingsRowDividerView())
        rows.append(PluginDataClosingNote(results: results), top: 8, bottom: 14)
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
        let visible = model.visible
        empty.isHidden = !visible.isEmpty
        empty.text = model.isLoading ? localized("Loading Plugins…") : localized("No matching Plugins.")
        results.isHidden = visible.isEmpty
        showMore.isHidden = !model.canShowMore

        let ids = visible.map(\.id)
        var retained: [PluginID: PluginDataRow] = [:]
        for entry in visible {
            let row = pluginRows[entry.id] ?? PluginDataRow(entry: entry, model: model, privacy: privacy)
            row.update(entry: entry, isOpen: model.expanded.contains(entry.id))
            retained[entry.id] = row
        }
        if ids != visibleIDs {
            visibleIDs = ids
            var sequence: [PrivacyVerticalLayout.Row] = []
            for id in ids {
                if !sequence.isEmpty { sequence.append(.init(view: SettingsRowDividerView())) }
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

private final class PluginDataClosingNote: PrivacyLayoutView {
    private let label = HostLabel(localized("Commands that need a denied Capability stay unavailable; their Menu Items are kept."),
                                  style: HostTextStyle(size: 11.5), color: HostStyle.Chrome.tertiary)

    private weak var results: PluginDataResultsView?

    init(results: PluginDataResultsView) {
        self.results = results
        super.init()
        spokenRole = .staticText
        setAccessibilityValue(label.text)
        label.accessibilityKind = .hidden
        addSubview(label)
        // A final word on its own would wrap one word sooner in SwiftUI.
        var text = label.text
        if let space = text.lastIndex(of: " ") {
            text.replaceSubrange(space...space, with: "\u{00a0}")
            label.attributedText = NSAttributedString(string: text)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let height = label.size(forWidth: width).height
        place(label, y: 0, width: width, height: height, placing: placing)
        return height
    }

    override func accessibilityFrame() -> NSRect {
        label.accessibilityFrame().offsetBy(dx: 0, dy: results?.unrealizedHeightDifference ?? 0)
    }
}

private final class PluginDataResultsView: PrivacyVerticalLayout {
    override init(inset: CGFloat = 0, width: CGFloat? = nil, top: CGFloat = 0, bottom: CGFloat = 0) {
        super.init(inset: inset, width: width, top: top, bottom: bottom)
        spokenRole = NSAccessibility.Role(rawValue: "AXOpaqueProviderGroup") // Not localized: a macOS accessibility role identifier
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        pixelRounded(super.arrange(width: width, placing: placing), .up)
    }

    /// Before its first row is in view, SwiftUI's LazyVStack measures the
    /// first row and estimates the rest at alternating full and half heights.
    /// Its accessibility footer uses that estimate until rows are realized.
    var unrealizedHeightDifference: CGFloat {
        guard !isHidden, let clip = enclosingScrollView?.contentView,
              convert(clip.bounds, from: clip).maxY <= bounds.minY else { return 0 }
        let count = subviews.lazy.filter { $0 is PluginDataRow }.count
        return CGFloat(count / 2) * PluginDataRow.headerHeight / 2
    }

    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        NSAccessibility.Subrole(rawValue: "AXOpaqueProviderList") // Not localized: a macOS accessibility subrole identifier
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .subrole: return accessibilitySubrole()?.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityChildren() -> [Any]? {
        guard let clip = enclosingScrollView?.contentView else { return super.accessibilityChildren() }
        let viewport = convert(clip.bounds, from: clip)
        let visible = subviews.filter { $0 is PluginDataRow && $0.frame.intersects(viewport) }
        return NSAccessibility.unignoredChildren(from: visible)
    }

    override func accessibilityFrame() -> NSRect {
        guard let clip = enclosingScrollView?.contentView else { return settingsAccessibilityFrame }
        let viewport = convert(clip.bounds, from: clip)
        let realized = subviews.filter { $0 is PluginDataRow && $0.frame.intersects(viewport) }
        guard let first = realized.first else { return NSRect(x: .infinity, y: -.infinity, width: 0, height: 0) }
        let frame = realized.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        return window.map { $0.convertToScreen(convert(frame, to: nil)) } ?? .zero
    }
}

private final class PluginSearchRow: PrivacyLayoutView {
    let field = PluginSearchField()
    private let icon = HostIconView(.magnifyingGlass, size: 14, color: HostStyle.Chrome.secondary)

    override init() {
        super.init()
        addSubview(icon)
        addSubview(field)
        layer?.cornerRadius = 15
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() { layer?.backgroundColor = HostStyle.Chrome.well(0.07).cgColor }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        place(icon, x: 12, y: 8, width: 14, height: 14, placing: placing)
        let fieldWidth = max(1, width - 45)
        let height = field.textHeight(width: fieldWidth)
        place(field, x: 33, y: pixelRounded((30 - height) / 2), width: fieldWidth, height: height, placing: placing)
        return 30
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
    static let headerHeight: CGFloat = 48
    private var entry: PluginDataEntry
    private var isOpen = false
    private var animateChange = false
    private var motion = HostSpring(0, motion: .layout)
    private var animation: Timer?
    private var lastFrameTime: TimeInterval = 0
    private let model: PluginDataManagementModel
    private let privacy: PrivacyPermissionsModel
    private let header: PluginDataRowButton
    private let details = PrivacyVerticalLayout(bottom: 12)
    private var capabilities: [PluginCapabilityRow] = []
    private var detailsEntry: PluginDataEntry?

    init(entry: PluginDataEntry, model: PluginDataManagementModel, privacy: PrivacyPermissionsModel) {
        self.entry = entry
        self.model = model
        self.privacy = privacy
        header = PluginDataRowButton(entry: entry)
        super.init()
        clipsToBounds = true
        addSubview(header)
        addSubview(details)
        details.isHidden = true
        header.onPress = { [weak self] in
            guard let self else { return }
            self.animateChange = true
            self.model.toggleDetails(self.entry.id)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(entry: PluginDataEntry, isOpen: Bool) {
        if self.entry != entry { self.entry = entry; header.update(entry: entry) }
        if isOpen {
            if detailsEntry != entry { buildDetails() }
            for row in capabilities { row.updateDecision() }
        }
        header.spokenHint = isOpen ? localized("Hide Access") : localized("Manage Access")
        guard self.isOpen != isOpen else { return }
        self.isOpen = isOpen
        if animateChange && window != nil {
            startAnimation()
        } else {
            motion.reset(to: isOpen ? 1 : 0)
            updateExpansion()
        }
        animateChange = false
    }

    private func buildDetails() {
        var rows: [PrivacyVerticalLayout.Row] = []
        capabilities = []
        if entry.status == .installed, let manifest = entry.manifest {
            for capability in manifest.capabilities {
                let row = PluginCapabilityRow(capability: capability, manifest: manifest, privacy: privacy)
                capabilities.append(row)
                rows.append(.init(view: row))
            }
        }
        rows.append(.init(view: PluginStoredDataRow(entry: entry) { [weak self] in
            guard let self else { return }
            self.model.requestClear(self.entry)
        }))
        details.setRows(rows)
        detailsEntry = entry
    }

    private func startAnimation() {
        motion.target = isOpen ? 1 : 0
        lastFrameTime = ProcessInfo.processInfo.systemUptime
        animation?.invalidate()
        let timer = Timer(timeInterval: 1 / 60, target: self, selector: #selector(stepAnimation),
                          userInfo: nil, repeats: true)
        animation = timer
        RunLoop.main.add(timer, forMode: .common)
        updateExpansion()
    }

    @objc private func stepAnimation() {
        let time = ProcessInfo.processInfo.systemUptime
        motion.step(time - lastFrameTime)
        lastFrameTime = time
        updateExpansion()
        if motion.isSettled {
            animation?.invalidate()
            animation = nil
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            animation?.invalidate()
            animation = nil
            motion.reset(to: isOpen ? 1 : 0)
            updateExpansion()
        }
    }

    private func updateExpansion() {
        let progress = max(0, min(1, motion.value))
        details.isHidden = progress == 0 && !isOpen
        details.alphaValue = progress
        header.progress = progress
        invalidatePrivacyLayout()
    }

    override func accessibilityChildren() -> [Any]? {
        [header] + (isOpen ? NSAccessibility.unignoredChildren(from: [details]) : [])
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let headerHeight = Self.headerHeight
        place(header, y: 0, width: width, height: headerHeight, placing: placing)
        guard !details.isHidden else { return headerHeight }
        let detailWidth = max(1, width - 42)
        let detailHeight = details.contentHeight(forWidth: detailWidth)
        place(details, x: 42, y: headerHeight, width: detailWidth, height: detailHeight, placing: placing)
        return headerHeight + pixelRounded(detailHeight * max(0, min(1, motion.value)))
    }
}

private final class PluginDataRowButton: PrivacyPlainButton {
    private let well = HostView()
    private let icon: MenuItemIconImageView
    private let name = HostLabel(style: HostTextStyle(size: 13, weight: .semibold), color: HostStyle.Chrome.label)
    private let status = HostLabel(style: HostTextStyle(size: 11.5), color: HostStyle.Chrome.secondary)
    private let caret = HostIconView(.caretRight, size: 12, color: HostStyle.Chrome.tertiary)
    var progress: CGFloat = 0 { didSet { needsLayout = true } }

    init(entry: PluginDataEntry) {
        icon = MenuItemIconImageView(icon: entry.managementIcon, side: 24, symbolPointSize: 17)
        super.init()
        well.layer?.cornerRadius = 8.3
        well.layer?.cornerCurve = .continuous
        well.addSubview(icon)
        name.accessibilityKind = .hidden
        status.accessibilityKind = .hidden
        for view in [well, name, status, caret] { addSubview(view) }
        update(entry: entry)
        refreshWell()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(entry: PluginDataEntry) {
        name.text = entry.name
        status.text = entry.managementStatus
        spokenName = name.text
        spokenValue = status.text
        icon.icon = entry.managementIcon
        icon.tint = entry.status == .installed ? .controlAccentColor : HostStyle.Chrome.secondary
        needsLayout = true
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        icon.symbolPointSize = 17 * hostEnvironment.textScale
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshWell()
    }

    private func refreshWell() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            well.layer?.backgroundColor = HostStyle.Chrome.well(0.07).cgColor
        }
    }

    override func layout() {
        super.layout()
        well.frame = NSRect(x: 0, y: 8, width: 32, height: 32)
        let image = icon.intrinsicContentSize
        let x = (well.bounds.width - image.width) / 2
        if x < 0, x != pixelRounded(x) {
            // A wide symbol's leading edge can fall on a half pixel outside
            // the well. Round the SwiftUI frame inward at that edge.
            let y = (well.bounds.height - image.height) / 2
            icon.frame = well.bounds.offsetBy(dx: pixelRounded(x, .up) - pixelRounded(x),
                                              dy: pixelRounded(y, .down) - pixelRounded(y))
        } else {
            icon.frame = well.bounds
        }
        let width = max(1, bounds.width - 64)
        let titleHeight = name.size(forWidth: width).height
        let statusHeight = status.size(forWidth: width).height
        let y = (bounds.height - titleHeight - statusHeight) / 2
        name.frame = NSRect(x: 42, y: y, width: width, height: titleHeight)
        status.frame = NSRect(x: 42, y: y + titleHeight, width: width, height: statusHeight)
        caret.frame = NSRect(x: bounds.width - 12, y: 18, width: 12, height: 12)
        withoutLayerActions { caret.layer?.setAffineTransform(CGAffineTransform(rotationAngle: progress * .pi / 2)) }
    }
}

private final class PluginCapabilityRow: PrivacyLayoutView {
    private let capability: PluginCapability
    private let manifest: PluginManifest
    private let privacy: PrivacyPermissionsModel
    private let divider = SettingsRowDividerView()
    private let name = HostLabel(style: HostTextStyle(size: 12.5, weight: .medium), color: HostStyle.Chrome.label)
    private let status = HostLabel(style: HostTextStyle(size: 11.5), color: HostStyle.Chrome.tertiary)
    private let actionButton = PanelPillButton(title: "", prominent: false, height: 22, action: {})
    private let optional: Bool
    private var granted = false

    init(capability: PluginCapability, manifest: PluginManifest, privacy: PrivacyPermissionsModel) {
        self.capability = capability
        self.manifest = manifest
        self.privacy = privacy
        optional = manifest.commands.contains { manifest.optionalCapabilities(forCommand: $0).contains(capability) }
        super.init()
        for view in [divider, name, status, actionButton] { addSubview(view) }
        actionButton.actionHandler = { [weak self] in
            guard let self else { return }
            self.privacy.setCapabilityDecision(self.granted ? .denied : .granted, for: manifest.id,
                                               pluginVersion: manifest.version, capability: capability)
        }
        updateName()
        updateDecision()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        updateName()
    }

    private func updateName() {
        let title = NSMutableAttributedString(string: capability.localizedTitle)
        if optional {
            title.append(NSAttributedString(string: " · " + localized("Optional"), attributes: [
                .foregroundColor: HostStyle.Chrome.tertiary,
                .font: HostTextStyle(size: 12.5).nsFont(scale: hostEnvironment.textScale)
            ]))
        }
        name.attributedText = title
    }

    func updateDecision() {
        let decision = privacy.capabilityGrants(for: manifest).first { $0.capability == capability }?.decision ?? .notDetermined
        granted = decision == .granted
        status.text = decision == .notDetermined ? localized("Not reviewed") : decision.localizedTitle
        status.textColor = granted ? HostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A) : HostStyle.Chrome.tertiary
        actionButton.title = granted ? localized("Revoke") : localized("Grant")
        let label = "\(granted ? localized("Revoke Access") : localized("Grant Access")): \(manifest.name), \(capability.localizedTitle)"
        actionButton.setAccessibilityLabel(label)
        actionButton.setAccessibilityTitle("")
        actionButton.cell?.setAccessibilityLabel(label)
        actionButton.cell?.setAccessibilityTitle("")
        invalidatePrivacyLayout()
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let action = actionButton.intrinsicContentSize
        let decision = status.intrinsicContentSize
        let nameWidth = max(1, width - action.width - decision.width - 16)
        let nameHeight = name.size(forWidth: nameWidth).height
        let height = max(38, max(nameHeight, decision.height, action.height) + 8)
        place(divider, y: 0, width: width, height: divider.intrinsicContentSize.height, placing: placing)
        place(name, y: (height - nameHeight) / 2, width: nameWidth, height: nameHeight, placing: placing)
        place(status, x: nameWidth + 8, y: (height - decision.height) / 2,
              width: decision.width, height: decision.height, placing: placing)
        place(actionButton, x: width - action.width, y: (height - action.height) / 2,
              width: action.width, height: action.height, placing: placing)
        return height
    }
}

private final class PluginStoredDataRow: PrivacyLayoutView {
    private let divider = SettingsRowDividerView()
    private let label = HostLabel(localized("Stored Data"), style: HostTextStyle(size: 11.5), color: HostStyle.Chrome.secondary)
    private let clear: PrivacyPlainButton

    init(entry: PluginDataEntry, action: @escaping () -> Void) {
        clear = PrivacyPlainButton(title: localized("Clear Plugin Data…"), style: HostTextStyle(size: 12, weight: .semibold),
                                   color: HostStyle.Chrome.refused, accessibilityLabel: localized("Clear Plugin Data: \(entry.name)"))
        super.init()
        clear.onPress = action
        for view in [divider, label, clear] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let buttonSize = clear.intrinsicContentSize
        let labelWidth = max(1, width - buttonSize.width - 8)
        let labelHeight = label.size(forWidth: labelWidth).height
        let height = max(labelHeight, buttonSize.height)
        place(divider, y: 0, width: width, height: divider.intrinsicContentSize.height, placing: placing)
        place(label, y: 10 + (height - labelHeight) / 2, width: labelWidth, height: labelHeight, placing: placing)
        place(clear, x: width - buttonSize.width, y: 10 + (height - buttonSize.height) / 2,
              width: buttonSize.width, height: buttonSize.height, placing: placing)
        return 10 + height
    }
}

extension PluginDataEntry {
    var managementIcon: MenuItemIcon {
        guard let manifest = manifest, status == .installed else { return .neutral }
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
