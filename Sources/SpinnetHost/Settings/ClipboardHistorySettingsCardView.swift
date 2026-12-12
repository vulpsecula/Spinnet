import AppKit
import SpinnetCore
import SpinnetWindowing
import UniformTypeIdentifiers

final class ClipboardHistorySettingsCardView: PrivacyCardLayout {
    let exclusionsHeading = HostLabel(localized("Excluded Applications"),
                                      style: HostTextStyle(size: 13, weight: .semibold), color: HostStyle.Chrome.label)
    private let model: ClipboardHistorySettingsModel
    private let rows = PrivacyVerticalLayout(inset: HostStyle.Settings.Space.s4, width: HostStyle.Settings.columnWidth, top: 2, bottom: 2)
    private let exclusions = PrivacyVerticalLayout()
    private let collectTitle = HostLabel(localized("Collect Clipboard History"),
                                         style: HostTextStyle(size: 13, weight: .semibold), color: HostStyle.Chrome.label)
    private let status = HostLabel(style: HostTextStyle(size: 11.5))
    private let dot = HostView()
    private let pauseTitle = HostLabel(localized("Pause collection"), color: HostStyle.Chrome.label)
    private let retentionTitle = HostLabel(localized("Keep entries for"), color: HostStyle.Chrome.label)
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
        super.init(content: rows)

        dot.layer?.cornerRadius = 3.5
        dot.setAccessibilityElement(false)
        rows.append(ClipboardCollectionRow(title: collectTitle, status: status, dot: dot, control: collect))
        rows.append(SettingsRowDividerView())
        rows.append(ClipboardControlRow(label: pauseTitle, control: pause, height: 44))
        rows.append(SettingsRowDividerView())
        rows.append(ClipboardControlRow(label: retentionTitle, control: retention, height: 44))
        retention.setAccessibilityTitleUIElement(retentionTitle)
        retention.cell?.setAccessibilityTitleUIElement(retentionTitle)
        rows.append(SettingsRowDividerView())
        rows.append(HostLabel(localized("Stored only on this Mac. Spinnet does not sync history through iCloud or Plugins."),
                              style: HostTextStyle(size: 11.5), color: HostStyle.Chrome.secondary), top: 10, bottom: 12)
        rows.append(SettingsRowDividerView())
        rows.append(exclusionsHeading, top: 12)
        rows.append(HostLabel(localized("New copies made in these Apps are skipped. Passwords and Keychain Access are always excluded."),
                              style: HostTextStyle(size: 11.5), color: HostStyle.Chrome.secondary), top: 2)
        rows.append(exclusions, top: 6)
        rows.append(ClipboardControlRow(leading: addApp, trailing: clear, height: 26), top: 10, bottom: 14)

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
        status.text = model.status
        status.textColor = model.collectionEnabled && !model.collectionPaused
            ? HostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A) : HostStyle.Chrome.secondary
        refreshLayerColors()

        let ids = model.excludedApplications
        if ids != excludedIDs {
            excludedIDs = ids
            var retained: [String: ExcludedApplicationRow] = [:]
            for id in ids {
                retained[id] = excludedRows[id] ?? ExcludedApplicationRow(bundleID: id) { [weak model] in
                    model?.removeExcludedApplication(bundleID: id)
                }
            }
            exclusions.setRows(ids.compactMap { retained[$0].map { PrivacyVerticalLayout.Row(view: $0) } })
            excludedRows = retained
        }
        rows.invalidatePrivacyLayout()
    }

    override func updateLayerColors() {
        let tint: NSColor = !model.collectionEnabled ? HostStyle.Chrome.tertiary : model.collectionPaused ? .systemOrange : .systemGreen
        dot.layer?.backgroundColor = tint.cgColor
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
    private let status: HostLabel
    private let dot: NSView
    private let control: NSSwitch

    init(title: HostLabel, status: HostLabel, dot: NSView, control: NSSwitch) {
        self.title = title
        self.status = status
        self.dot = dot
        self.control = control
        super.init()
        for view in [title, status, dot, control] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let toggle = control.intrinsicContentSize
        let labelWidth = max(1, width - toggle.width - 12)
        let titleSize = title.size(forWidth: labelWidth)
        let statusSize = status.size(forWidth: max(1, labelWidth - 13))
        let height = max(toggle.height, titleSize.height + 2 + max(7, statusSize.height))
        let statusTop = 12 + titleSize.height + 2
        place(title, y: 12, width: labelWidth, height: titleSize.height, placing: placing)
        place(status, x: 13, y: statusTop, width: labelWidth - 13, height: statusSize.height, placing: placing)
        place(dot, y: statusTop + pixelRounded((statusSize.height - 7) / 2), width: 7, height: 7, placing: placing)
        place(control, x: width - toggle.width, y: 12 + pixelRounded((height - toggle.height) / 2),
              width: toggle.width, height: toggle.height, placing: placing)
        return height + 24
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
        name = HostLabel(displayName ?? bundleID, color: HostStyle.Chrome.label)
        if ClipboardHistoryStore.defaultExcludedApplications.contains(bundleID) {
            trailing = HostLabel(localized("Default"), style: HostTextStyle(size: 11.5), color: HostStyle.Chrome.tertiary)
        } else {
            let button = PrivacyPlainButton(accessibilityLabel: localized("Remove exclusion for \(bundleID)"),
                                            icon: HostIconView(.xCircle, size: 15, color: HostStyle.Chrome.tertiary),
                                            side: 24)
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
        let nameWidth = max(1, width - 40 - tail.width)
        let nameHeight = name.size(forWidth: nameWidth).height
        let height: CGFloat = 34
        place(image, y: 7, width: 20, height: 20, placing: placing)
        place(name, x: 30, y: (height - nameHeight) / 2, width: nameWidth, height: nameHeight, placing: placing)
        place(trailing, x: width - tail.width, y: (height - tail.height) / 2,
              width: tail.width, height: tail.height, placing: placing)
        return height
    }
}

private final class ExcludeApplicationButton: PrivacyPlainButton {
    var makeMenu: (() -> NSMenu)?
    private let plus = HostIconView(.plus, size: 13, color: HostStyle.Chrome.label)

    init() {
        super.init(title: localized("Add App…"), style: HostTextStyle(size: 12, weight: .semibold),
                   color: HostStyle.Chrome.label, accessibilityLabel: localized("Exclude an App"))
        addSubview(plus)
        onPress = { [weak self] in _ = self?.presentMenu() }
        refreshFill()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 12 + 13 + 6 + super.intrinsicContentSize.width + 12, height: 26)
    }

    override func layout() {
        super.layout()
        plus.frame = NSRect(x: 12, y: pixelRounded((bounds.height - 13) / 2), width: 13, height: 13)
        let textHeight = label.intrinsicContentSize.height
        label.frame = NSRect(x: 31, y: pixelRounded((bounds.height - textHeight) / 2),
                             width: bounds.width - 43, height: textHeight)
        layer?.cornerRadius = 13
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
            layer?.backgroundColor = HostStyle.Chrome.well(0.08).cgColor
        }
    }

    private func presentMenu() -> Bool {
        guard window != nil, let menu = makeMenu?() else { return false }
        let anchor = NSPoint(x: bounds.minX, y: isFlipped ? bounds.maxY : bounds.minY)
        return menu.popUp(positioning: nil, at: anchor, in: self)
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
