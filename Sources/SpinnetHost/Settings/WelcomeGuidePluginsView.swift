import AppKit
import SpinnetCore

final class WelcomeGuidePluginsView: WelcomeGuideColumnView {
    private let rows: [WelcomeGuidePluginRowView]

    init(officialPlugins: OfficialPluginInstallModel, installedIcon: @escaping (PluginID) -> MenuItemIcon? = { _ in nil }) {
        rows = officialPlugins.plugins.map {
            WelcomeGuidePluginRowView(plugin: $0, officialPlugins: officialPlugins, installedIcon: installedIcon)
        }
        super.init()
        appendText(localized("Plugins give the Menu its Actions. The recommended ones are checked and take their places on the Menu."))
        let more = rows.filter { !$0.plugin.isStarter }
        let groups = [(localized("Recommended"), rows.filter(\.plugin.isStarter)),
                      (localized("More for Every App"), more.filter { !$0.plugin.isForOneApp }),
                      (localized("For One App"), more.filter(\.plugin.isForOneApp))]
        for (title, rows) in groups where !rows.isEmpty {
            append(PrivacySectionHeading(title), bottom: HostStyle.Settings.sectionHeadingGap)
            appendCard(rows, bottom: HostStyle.Settings.Space.s5)
        }
        updatePlugins()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func updatePlugins() { rows.forEach { $0.update() } }
}

final class WelcomeGuidePluginRowView: PrivacyLayoutView {
    let plugin: OfficialPlugin
    private let officialPlugins: OfficialPluginInstallModel
    private let installedIcon: (PluginID) -> MenuItemIcon?

    private var badge: MarketplacePluginBadge
    private var icon: MenuItemIcon?
    private let nameLabel: HostLabel
    private let summaryLabel: HostLabel
    private let checkBox: WelcomeGuidePluginCheckBox
    private let spinner = WelcomeGuideSpinner()
    private let installedLabel = HostLabel(localized("Installed"), style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private let errorLabel = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Status.needsAttention)
    private let retryButton: PanelPillButton
    private var state: OfficialPluginInstallModel.State?

    init(plugin: OfficialPlugin, officialPlugins: OfficialPluginInstallModel, installedIcon: @escaping (PluginID) -> MenuItemIcon?) {
        self.plugin = plugin
        self.officialPlugins = officialPlugins
        self.installedIcon = installedIcon
        icon = plugin.symbolName.map(MenuItemIcon.init(symbolName:))
        badge = MarketplacePluginBadge(title: plugin.title, icon: icon, side: HostStyle.Settings.Control.sm)
        nameLabel = HostLabel(plugin.title, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label)
        summaryLabel = HostLabel(plugin.summary, style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
        checkBox = WelcomeGuidePluginCheckBox(spokenName: plugin.title)
        retryButton = PanelPillButton(title: localized("Retry"), prominent: false) { officialPlugins.retry(plugin.id) }
        super.init()
        setAccessibilityElement(false)
        checkBox.target = self
        checkBox.action = #selector(toggleSelection)
        nameLabel.accessibilityKind = .hidden
        summaryLabel.accessibilityKind = .hidden
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityLabel(localized("Installing \(plugin.title)"))
        retryButton.setAccessibilityLabel(localized("Retry \(plugin.title)"))
        answerPointer(.row(radius: HostStyle.Settings.Radius.md, inset: WelcomeGuideRowView.pressInset))
        for child in [badge, nameLabel, summaryLabel, checkBox, spinner, installedLabel, errorLabel, retryButton] as [NSView] {
            addSubview(child)
        }
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update() {
        let selection: NSControl.StateValue = officialPlugins.isSelected(plugin.id) ? .on : .off
        if checkBox.state != selection { checkBox.state = selection }
        let next = officialPlugins.state(for: plugin.id)
        guard state != next else { return }
        state = next
        checkBox.isHidden = next == .installed || next == .downloading
        pointerFeedback?.isHidden = checkBox.isHidden
        spinner.isHidden = next != .downloading
        if next == .downloading { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        installedLabel.isHidden = next != .installed
        var message: String?
        if case .failed(let reason) = next { message = reason }
        errorLabel.text = message ?? ""
        errorLabel.isHidden = message == nil
        retryButton.isHidden = message == nil
        if next == .installed, let installed = installedIcon(plugin.id), installed != icon {
            icon = installed
            badge.removeFromSuperview()
            badge = MarketplacePluginBadge(title: plugin.title, icon: installed, side: HostStyle.Settings.Control.sm)
            addSubview(badge)
        }
        invalidatePrivacyLayout()
    }

    override func mouseDown(with event: NSEvent) {
        guard !checkBox.isHidden else { return super.mouseDown(with: event) }
        pointerFeedback?.follow(event)
    }

    override func mouseDragged(with event: NSEvent) { pointerFeedback?.follow(event) }

    override func mouseUp(with event: NSEvent) {
        pointerFeedback?.follow(event)
        guard !checkBox.isHidden, bounds.contains(convert(event.locationInWindow, from: nil)) else { return super.mouseUp(with: event) }
        checkBox.performClick(nil)
    }

    @objc private func toggleSelection() {
        officialPlugins.setSelected(checkBox.state == .on, for: plugin.id)
    }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let side = HostStyle.Settings.Control.sm
        let leading = inset + side + HostStyle.Settings.Space.s3
        let control: NSView = switch state {
        case .downloading: spinner
        case .installed: installedLabel
        default: checkBox
        }
        let controlSize = control === spinner ? NSSize(width: 16, height: 16) : control.intrinsicContentSize
        let textWidth = max(1, width - leading - inset - controlSize.width - HostStyle.Settings.Space.s3)
        let name = nameLabel.size(forWidth: textWidth)
        let summary = summaryLabel.size(forWidth: textWidth)
        let text = name.height + HostStyle.Settings.subtitleGap + summary.height
        let height = max(HostStyle.Settings.Control.lg, text + 2 * HostStyle.Settings.Space.s2)
        let top = (height - text) / 2
        place(badge, x: inset, y: (height - side) / 2, width: side, height: side, placing: placing)
        place(nameLabel, x: leading, y: top, width: textWidth, height: name.height, placing: placing)
        place(summaryLabel, x: leading, y: top + name.height + HostStyle.Settings.subtitleGap, width: textWidth, height: summary.height,
              placing: placing)
        place(control, x: width - inset - controlSize.width, y: (height - controlSize.height) / 2,
              width: controlSize.width, height: controlSize.height, placing: placing)
        if placing { checkBox.spokenRectInSuperview = NSRect(x: 0, y: 0, width: width, height: height) }
        guard !errorLabel.isHidden else { return height }

        let retry = retryButton.intrinsicContentSize
        let errorWidth = max(1, width - leading - inset - retry.width - HostStyle.Settings.Space.s3)
        let error = errorLabel.size(forWidth: errorWidth)
        let line = max(error.height, retry.height)
        place(errorLabel, x: leading, y: height + (line - error.height) / 2, width: errorWidth, height: error.height, placing: placing)
        place(retryButton, x: width - inset - retry.width, y: height + (line - retry.height) / 2, width: retry.width, height: retry.height,
              placing: placing)
        return height + line + HostStyle.Settings.Space.s3
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [checkBox, spinner, installedLabel, errorLabel, retryButton].filter { !$0.isHidden })
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .children { return accessibilityChildren() }
        return super.accessibilityAttributeValue(attribute)
    }
}

private final class WelcomeGuidePluginCheckBox: NSButton {
    let spokenName: String
    var spokenRectInSuperview: NSRect = .zero

    init(spokenName: String) {
        self.spokenName = spokenName
        super.init(frame: .zero)
        setButtonType(.switch)
        title = ""
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(spokenName)
        cell?.setAccessibilityLabel(spokenName)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilityLabel() -> String? { spokenName }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { NSNumber(value: state == .on ? 1 : 0) }
    override func isAccessibilityEnabled() -> Bool { isEnabled }
    override func accessibilityChildren() -> [Any]? { [] }

    override func accessibilityFrame() -> NSRect {
        guard let superview, !spokenRectInSuperview.isEmpty else { return settingsAccessibilityFrame }
        return window.map { $0.convertToScreen(superview.convert(spokenRectInSuperview, to: nil)) } ?? .zero
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.checkBox.rawValue
        case .description: return spokenName
        case .title: return nil
        case .value: return NSNumber(value: state == .on ? 1 : 0)
        case .enabled: return NSNumber(value: isEnabled)
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}

private final class WelcomeGuideSpinner: NSProgressIndicator {
    override func accessibilityValue() -> NSNumber? { NSNumber(value: 0) }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .value { return NSNumber(value: 0) }
        return super.accessibilityAttributeValue(attribute)
    }
}
