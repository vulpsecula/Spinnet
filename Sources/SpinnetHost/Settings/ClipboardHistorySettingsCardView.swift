import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers

final class ClipboardHistorySettingsCardView: PrivacyVerticalLayout {
    var exclusionsHeading: HostLabel { exclusionSection.title }
    private let exclusionSection: PrivacySectionHeading
    private let model: ClipboardHistorySettingsModel
    private let rows = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
    private let exclusions = PrivacyVerticalLayout(width: HostStyle.Settings.columnWidth)
    private let collectTitle = HostLabel(localized("Collect Clipboard History"), style: HostStyle.Settings.Font.body)
    private let status = SettingsStatusPill(text: "")
    private let pauseTitle = HostLabel(localized("Pause collection"), style: HostStyle.Settings.Font.body)
    private let retentionTitle = HostLabel(localized("Keep entries for"), style: HostStyle.Settings.Font.body)
    private let addApp = ExcludeApplicationButton()
    private lazy var collect = GeneralSettingsToggle(label: collectTitle.text) { [weak self] in self?.confirmCollection($0) }
    private lazy var pause = GeneralSettingsToggle(label: localized("Pause Clipboard History collection")) { [weak self] in
        self?.model.collectionPaused = $0
    }
    private lazy var retention = SettingsCapsulePopUpButton(
        label: localized("Clipboard retention"), titles: ClipboardRetention.allCases.map { localized(key: $0.rawValue) },
        selectedIndex: 0) { [weak self] index in self?.model.retention = ClipboardRetention.allCases[index] }
    private lazy var clear = ClipboardHistoryClearButtonView { [weak model] in model?.clear() }
    private lazy var popover = HostPopoverPresenter { [weak self] in self?.closeBundleIDPopover() }
    private let alerts = HostAlertPresenter()
    private var exclusionDraft = ""
    private(set) var bundleIDEntry: NSViewController?
    private var excludedRows: [String: ExcludedApplicationRow] = [:]
    private var excludedIDs: [String]?

    init(model: ClipboardHistorySettingsModel) {
        self.model = model
        exclusionSection = PrivacySectionHeading(localized("Excluded Applications"), trailing: addApp)
        super.init(width: HostStyle.Settings.columnWidth)
        rows.append(ClipboardCollectionRow(title: collectTitle, status: status, control: collect))
        rows.append(SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))
        let controls = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s4)
        let height = HostStyle.Settings.Control.lg
        controls.append(ClipboardControlRow(label: pauseTitle, control: pause, height: height))
        rows.append(controls)
        rows.append(SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5))
        let retentionRow = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s4)
        retentionRow.append(ClipboardControlRow(label: retentionTitle, control: retention, height: height))
        rows.append(retentionRow)
        retention.setAccessibilityTitleUIElement(retentionTitle)
        retention.cell?.setAccessibilityTitleUIElement(retentionTitle)
        rows.append(PrivacyFooterStrip([clear]))
        append(PrivacyCardLayout(content: rows), bottom: HostStyle.Settings.Space.s5)
        append(exclusionSection, bottom: HostStyle.Settings.sectionHeadingGap)
        append(PrivacyCardLayout(content: exclusions))

        addApp.makeMenu = { [weak self] in self?.exclusionMenu() ?? NSMenu() }

        observe(model)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func applyModelState() {
        collect.isOn = model.collectionEnabled
        collect.setAccessibilityValueDescription(model.collectionEnabled ? localized("On") : localized("Off"))
        pause.isOn = model.collectionPaused
        pause.setAccessibilityValueDescription(model.collectionPaused ? localized("Paused") : localized("Running"))
        pause.isEnabled = model.collectionEnabled
        retention.isEnabled = model.collectionEnabled
        let index = ClipboardRetention.allCases.firstIndex(of: model.retention) ?? 0
        if retention.selectedIndex != index { retention.selectedIndex = index }
        if model.error != nil || model.isSaving {
            status.text = model.status
        } else if !model.collectionEnabled {
            status.text = localized("Off")
        } else {
            status.text = model.collectionPaused ? localized("Paused") : localized("Collecting")
        }
        status.tone = if model.error != nil { .failed }
            else if !model.collectionEnabled { .neutral }
            else { model.collectionPaused ? .attention : .good }

        let defaults = ClipboardHistoryStore.defaultExcludedApplications
        let ids = defaults + model.excludedApplications.filter { !defaults.contains($0) }
        if ids != excludedIDs {
            excludedIDs = ids
            exclusionSection.count = ids.count.formatted()
            var retained: [String: ExcludedApplicationRow] = [:]
            for id in ids {
                retained[id] = excludedRows[id] ?? ExcludedApplicationRow(bundleID: id) { [weak model] in
                    model?.removeExcludedApplication(bundleID: id)
                }
            }
            var exclusionRows: [PrivacyVerticalLayout.Row] = []
            for id in ids {
                guard let row = retained[id] else { continue }
                if !exclusionRows.isEmpty {
                    exclusionRows.append(.init(view: SettingsRowDividerView(inset: HostStyle.Settings.Space.s2_5)))
                }
                exclusionRows.append(.init(view: row))
            }
            exclusions.setRows(exclusionRows)
            excludedRows = retained
        }
        rows.invalidatePrivacyLayout()
    }

    private func confirmCollection(_ enable: Bool) {
        collect.isOn = model.collectionEnabled
        guard let window, window.attachedSheet == nil else { return }
        let cancel = HostAlertContent.Button(title: localized("Cancel"), role: .cancel, id: "cancel")
        let content: HostAlertContent
        if enable {
            content = HostAlertContent(
                title: localized("Collect Clipboard History?"),
                message: localized("Spinnet will retain text, URLs, images, rich text, file references, and embedded binary content on this Mac. Source application and copy time are recorded, but not window or document titles. Finder files are not cloned. Default retention is 24 hours. Passwords, Keychain Access, excluded applications, and concealed or transient items are skipped. Plugins need separate type-scoped access, including to entries retained before their grant."),
                buttons: [.init(title: localized("Enable Collection"), isDefault: true, id: "enable"), cancel])
        } else {
            content = HostAlertContent(
                title: localized("Turn off Clipboard History?"),
                message: localized("Collection stops. Retained entries still expire on schedule and remain available to authorized Plugins. Plugin grants do not change."),
                buttons: [.init(title: localized("Turn Off and Retain"), isDefault: true, id: "retain"),
                          .init(title: localized("Turn Off and Delete"), role: .destructive, id: "delete"), cancel])
        }
        alerts.update(nil, over: window) { _ in }
        alerts.update(content, over: window) { [weak self] id in
            guard let self else { return }
            self.alerts.update(nil, over: self.window) { _ in }
            switch id {
            case "enable":
                self.model.collectionPaused = false
                self.model.collectionEnabled = true
            case "retain", "delete":
                self.model.turnOff(deleteEntries: id == "delete")
            default: break
            }
        }
    }

    func exclusionMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(HostMenuItem(localized("Choose Application…")) { [weak self] in self?.chooseExcludedApplication() })
        menu.addItem(HostMenuItem(localized("Enter Bundle Identifier…")) { [weak self] in self?.showBundleIDPopover() })
        return menu
    }

    private func chooseExcludedApplication() {
        let panel = HostDialogs.makeOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = localized("Exclude Application")
        if panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier {
            model.addExcludedApplication(bundleID: bundleID)
        }
    }

    private func showBundleIDPopover() {
        popover.update(isShown: true, relativeTo: addApp, preferredEdge: .maxY) {
            let font = HostTextStyle(size: 13).nsFont(scale: hostEnvironment.textScale)
            let controller = ExclusionBundleIdentifierController(draft: exclusionDraft, font: font,
                onEdit: { [weak self] in self?.exclusionDraft = $0 },
                submit: { [weak self] in
                    self?.exclusionDraft = ""
                    self?.model.addExcludedApplication(bundleID: $0)
                    self?.closeBundleIDPopover()
                })
            bundleIDEntry = controller
            return controller
        }
    }

    private func closeBundleIDPopover() {
        bundleIDEntry = nil
        popover.update(isShown: false, relativeTo: addApp, preferredEdge: .maxY) { NSViewController() }
    }
}

private final class ClipboardCollectionRow: PrivacyLayoutView {
    private let title: HostLabel
    private let status: SettingsStatusPill
    private let control: NSSwitch

    init(title: HostLabel, status: SettingsStatusPill, control: NSSwitch) {
        self.title = title
        self.status = status
        self.control = control
        super.init()
        for view in [title, status, control] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let gap = HostStyle.Settings.Space.s2
        let toggle = control.intrinsicContentSize
        var pill = status.intrinsicContentSize
        pill.width = min(pill.width, max(1, width / 2))
        let controlX = width - inset - toggle.width
        let pillX = controlX - gap - pill.width
        let titleWidth = max(1, pillX - gap - inset)
        let titleHeight = title.size(forWidth: titleWidth).height
        let height = max(HostStyle.Settings.Control.lg, titleHeight + 2 * gap)
        place(title, x: inset, y: (height - titleHeight) / 2,
              width: titleWidth, height: titleHeight, placing: placing)
        place(status, x: pillX, y: (height - pill.height) / 2, width: pill.width, height: pill.height, placing: placing)
        place(control, x: controlX, y: (height - toggle.height) / 2,
              width: toggle.width, height: toggle.height, placing: placing)
        return height
    }
}

private final class ClipboardControlRow: PrivacyLayoutView {
    private let leading: NSView
    private let trailing: NSView
    private let height: CGFloat

    convenience init(label: HostLabel, control: NSView, height: CGFloat) {
        self.init(leading: label, trailing: control, height: height)
    }

    init(leading: NSView, trailing: NSView, height: CGFloat) {
        self.leading = leading
        self.trailing = trailing
        self.height = height
        super.init()
        addSubview(leading)
        addSubview(trailing)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let left = leading.intrinsicContentSize
        let right = trailing.intrinsicContentSize
        place(leading, y: (height - left.height) / 2, width: min(left.width, max(0, width - right.width - 8)),
              height: left.height, placing: placing)
        let offset = (height - right.height) / 2
        place(trailing, x: width - right.width, y: trailing is NSButton && !(trailing is PrivacyPlainButton) ? pixelRounded(offset) : offset,
              width: right.width, height: right.height, placing: placing)
        return height
    }
}

private final class ExcludedApplicationRow: PrivacyLayoutView {
    private let image = GeneralSettingsDecorationImage()
    private let name: HostLabel
    private let trailing: NSView
    private let hasAppIcon: Bool

    init(bundleID: String, remove: @escaping () -> Void) {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        hasAppIcon = url != nil
        let displayName = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
        let defaultName: String? = switch bundleID {
        case "com.apple.Passwords": localized("Passwords")
        case "com.apple.keychainaccess": localized("Keychain Access")
        default: nil
        }
        name = HostLabel(displayName ?? defaultName ?? bundleID, style: HostStyle.Settings.Font.body)
        if ClipboardHistoryStore.defaultExcludedApplications.contains(bundleID) {
            trailing = HostLabel(localized("Default"), style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        } else {
            let button = PrivacyPlainButton(accessibilityLabel: localized("Remove exclusion for \(bundleID)"),
                                            icon: HostIconView(.xCircle, size: 15, color: HostStyle.Chrome.tertiary),
                                            side: HostStyle.Settings.Control.sm)
            button.toolTip = localized("Remove")
            button.spokenHint = button.toolTip
            button.onPress = remove
            trailing = button
        }
        super.init()
        image.imageScaling = .scaleNone
        if let url {
            image.image = NSWorkspace.shared.icon(forFile: url.path)
            image.imageScaling = .scaleProportionallyUpOrDown
        } else {
            image.contentTintColor = HostStyle.Chrome.tertiary
            updateSymbol()
        }
        name.toolTip = bundleID
        name.setAccessibilityHelp(bundleID)
        for view in [image, name, trailing] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        if !hasAppIcon { updateSymbol() }
    }

    private func updateSymbol() {
        image.image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13 * hostEnvironment.textScale, weight: .regular))
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let tail = trailing.intrinsicContentSize
        let inset = HostStyle.Settings.Space.s4
        let badge = HostStyle.Settings.badgeSize
        let textX = inset + badge + HostStyle.Settings.Space.s3
        let tailX = width - inset - tail.width
        let nameWidth = max(1, tailX - textX - HostStyle.Settings.Space.s2)
        let nameHeight = name.size(forWidth: nameWidth).height
        let height = max(HostStyle.Settings.Control.lg, nameHeight + 2 * HostStyle.Settings.Space.s2)
        place(image, x: inset, y: (height - badge) / 2, width: badge, height: badge, placing: placing)
        place(name, x: textX, y: (height - nameHeight) / 2, width: nameWidth, height: nameHeight, placing: placing)
        place(trailing, x: tailX, y: (height - tail.height) / 2,
              width: tail.width, height: tail.height, placing: placing)
        return height
    }
}

private final class ExcludeApplicationButton: PrivacyPlainButton {
    var makeMenu: (() -> NSMenu)?
    private let plus = HostIconView(.plus, size: 13, color: HostStyle.Chrome.label)

    init() {
        super.init(title: localized("Add App…"), style: HostStyle.Settings.Font.bodyStrong,
                   color: HostStyle.Chrome.label, accessibilityLabel: localized("Exclude an App"))
        addSubview(plus)
        onPress = { [weak self] in _ = self?.presentMenu() }
        refreshFill()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The 13 glyph 12 in and 4 from its title (DESIGN.md, the grid).
    static let labelX = 12 + 13 + HostStyle.Settings.glyphGap

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.labelX + super.intrinsicContentSize.width + 12, height: HostStyle.Settings.Control.sm)
    }

    override func layout() {
        super.layout()
        plus.frame = NSRect(x: 12, y: pixelRounded((bounds.height - 13) / 2), width: 13, height: 13)
        let textHeight = label.intrinsicContentSize.height
        label.frame = NSRect(x: Self.labelX, y: pixelRounded((bounds.height - textHeight) / 2),
                             width: bounds.width - Self.labelX - 12, height: textHeight)
        layer?.cornerRadius = HostStyle.Settings.Radius.sm
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshFill()
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityPerformShowMenu() -> Bool { presentMenu() }

    override func mouseDown(with event: NSEvent) { _ = presentMenu() }

    private func refreshFill() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = HostStyle.Settings.fill.cgColor
        }
    }

    private func presentMenu() -> Bool {
        guard window != nil, let menu = makeMenu?() else { return false }
        return popUpMenuBelow(menu)
    }
}

private final class ExclusionBundleIdentifierController: NSViewController, NSTextFieldDelegate {
    private let field = NSTextField(string: "")
    private let add: NSButton
    private let draft: String
    private let font: NSFont
    private let onEdit: (String) -> Void
    private let submit: (String) -> Void

    init(draft: String, font: NSFont, onEdit: @escaping (String) -> Void, submit: @escaping (String) -> Void) {
        self.draft = draft
        self.font = font
        self.onEdit = onEdit
        self.submit = submit
        add = NSButton(title: localized("Add"), target: nil, action: nil)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        field.stringValue = draft
        field.font = font
        field.placeholderString = localized("Application bundle identifier")
        field.setAccessibilityLabel(localized("Excluded application bundle identifier"))
        field.delegate = self
        field.target = self
        field.action = #selector(addIdentifier)
        add.target = self
        add.action = #selector(addIdentifier)
        add.isEnabled = !trimmedIdentifier.isEmpty

        let row = NSStackView(views: [field, add])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        field.widthAnchor.constraint(equalToConstant: 240).isActive = true
        view = row
        preferredContentSize = row.fittingSize
    }

    func controlTextDidChange(_ notification: Notification) {
        onEdit(field.stringValue)
        add.isEnabled = !trimmedIdentifier.isEmpty
    }

    private var trimmedIdentifier: String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    @objc private func addIdentifier() {
        let identifier = trimmedIdentifier
        guard !identifier.isEmpty else { return }
        field.stringValue = ""
        add.isEnabled = false
        submit(identifier)
    }
}
