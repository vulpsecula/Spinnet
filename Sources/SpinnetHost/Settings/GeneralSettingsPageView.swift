import AppKit
import SpinnetCore

/// The Host's app-wide preferences on the General stage.
final class GeneralSettingsPageView: HostView {
    private let model: SettingsWindowModel
    private let column = GeneralSettingsStack()
    private let launchSwitch: GeneralSettingsToggle
    private let launchSwitchPlacement: LaunchAtLoginSwitchPlacement
    private let loginRow: SettingsCardRowView
    private let loginSettings: PanelPillButton
    private let loginFailure = GeneralSettingsSymbolLabel(font: nil, color: .systemRed, spacing: 8)
    private let loginSettingsFooter = GeneralSettingsStack()
    private let loginFailureFooter = GeneralSettingsStack()
    private let statusSwitch: GeneralSettingsToggle
    private let preview: MenuBarPreviewView
    private let retention: SettingsCapsulePopUpButton
    #if DEBUG
    private var developer: DeveloperSettingsSectionView?
    #endif

    private static let retentions: [EndedTaskRetention] = [.immediately, .oneHour, .oneDay, .sevenDays, .never]

    init(model: SettingsWindowModel) {
        self.model = model
        let loginTitle = localized("Launch at Login")
        let statusTitle = localized("Show Status Item")
        let retentionLabel = localized("Remove Ended Tasks")
        let launch = model.launchAtLogin
        launchSwitch = GeneralSettingsToggle(label: loginTitle) { launch.setEnabled($0) }
        launchSwitchPlacement = LaunchAtLoginSwitchPlacement(launchSwitch)
        loginRow = SettingsCardRowView(title: loginTitle, control: launchSwitchPlacement)
        loginSettings = PanelPillButton(title: localized("Open Login Items Settings…"), prominent: false,
                                       action: launch.openLoginItemsSettings)
        statusSwitch = GeneralSettingsToggle(label: statusTitle) { [weak model] in model?.showsStatusItem = $0 }
        preview = MenuBarPreviewView(showsStatusItem: model.showsStatusItem)
        retention = SettingsCapsulePopUpButton(label: retentionLabel, titles: Self.retentions.map(retentionTitle),
                                              selectedIndex: Self.retentionIndex(model.endedTaskRetention)) { [weak model] in
            model?.endedTaskRetention = Self.retentions[$0]
        }
        super.init()

        let scroll = SettingsPageScrollView(page: .general, column: column, width: 640, top: 28, bottom: 28)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        column.addRow(SpinnetMasterSwitchView(trigger: model.trigger), after: 26)

        loginSettings.setAccessibilityLabel(localized("Open Login Items Settings"))
        loginSettings.setAccessibilityTitle("")
        loginSettings.cell?.setAccessibilityTitle("")
        loginSettings.setAccessibilityHelp(localized("Allow Spinnet in System Settings → General → Login Items."))
        loginFailure.combineAccessibility = true
        let startup = Self.addSection(to: column, title: localized("Startup"))
        startup.addRow(loginRow)
        loginSettingsFooter.addRow(loginSettings, fill: false)
        loginSettingsFooter.addSpace(12)
        startup.addRow(loginSettingsFooter)
        loginFailureFooter.addRow(loginFailure)
        loginFailureFooter.addSpace(12)
        startup.addRow(loginFailureFooter)

        let menuBar = Self.addSection(to: column, title: localized("Menu bar"))
        menuBar.addRow(SettingsCardRowView(title: statusTitle,
                                           detail: localized("When off, it still appears for ongoing Tasks and Effects, and while ended Tasks are kept."),
                                           control: statusSwitch))
        menuBar.addRow(preview, after: 14)
        menuBar.addRow(GeneralSettingsHairline(precedingHairlines: 0))
        let retentionRow = SettingsCardRowView(title: retentionLabel,
                                               detail: localized("Clear ended Tasks from the Status Item after this time. History is also limited to make room for new Host Activities."),
                                               control: retention)
        retention.linkSettingsTitle(in: retentionRow)
        menuBar.addRow(retentionRow)

        let languageHelp = Self.addSection(to: column, title: localized("Language and help"), after: 14)
        languageHelp.addRow(InterfaceLanguageRowView(language: model.interfaceLanguage))
        languageHelp.addRow(GeneralSettingsHairline(precedingHairlines: 1))
        let welcome = PanelPillButton(title: localized("Open…"), prominent: false, action: model.openWelcomeGuide)
        welcome.setAccessibilityLabel(localized("Open Welcome Guide"))
        welcome.setAccessibilityTitle("")
        welcome.cell?.setAccessibilityTitle("")
        languageHelp.addRow(GeneralSettingsBalancedRow(title: localized("Welcome Guide"),
                                                        detail: localized("Walk through System Permissions, how to open the Menu and which Official Plugins to install."),
                                                        control: welcome))
        column.addRow(GeneralSettingsClosingNote())

        observe(model)
        observe(model.launchAtLogin)
        observe(model.pluginUpdates)
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { model.launchAtLogin.refreshAsynchronously() }
    }

    override func applyModelState() {
        let launch = model.launchAtLogin
        let detail = launch.note ?? localized("Open Spinnet when you log in, so the Menu is ready.")
        if loginRow.textView.detail != detail { loginRow.textView.detail = detail }
        launchSwitch.isOn = launch.isOn
        loginSettingsFooter.isHidden = !launch.needsApproval
        loginFailureFooter.isHidden = launch.failure == nil
        launchSwitchPlacement.roundsDown = launch.failure != nil
        if let failure = launch.failure {
            loginFailure.setText(failure, symbol: "exclamationmark.triangle.fill")
        }
        statusSwitch.isOn = model.showsStatusItem
        preview.showsStatusItem = model.showsStatusItem
        let index = Self.retentionIndex(model.endedTaskRetention)
        if retention.selectedIndex != index { retention.selectedIndex = index }

        #if DEBUG
        if developer?.tools !== model.developerTools {
            if let developer { column.removeArrangedSubview(developer); developer.removeFromSuperview() }
            developer = model.developerTools.map { DeveloperSettingsSectionView(tools: $0, activation: model.activation) }
            if let developer {
                if let note = column.arrangedSubviews.last { column.setCustomSpacing(18, after: note) }
                column.addRow(developer)
            } else if let note = column.arrangedSubviews.last {
                column.setCustomSpacing(0, after: note)
            }
        }
        #endif
    }

    private static func retentionIndex(_ retention: EndedTaskRetention) -> Int {
        retentions.firstIndex(of: retention) ?? 0
    }

    private static func addSection(to column: GeneralSettingsStack, title: String,
                                   after: CGFloat = 18) -> GeneralSettingsStack {
        let section = GeneralSettingsStack()
        section.sectionName = title
        section.addRow(SettingsSectionLabelView(title: title), after: 6)
        let card = SettingsCardView()
        let rows = GeneralSettingsStack(horizontalInset: 20, verticalInset: 2)
        card.contentView.pinGeneralContent(rows)
        section.addRow(card)
        column.addRow(section, after: after)
        return rows
    }
}

func retentionTitle(_ value: EndedTaskRetention) -> String {
    switch value {
    case .immediately: return localized("Immediately")
    case .oneHour: return localized("After 1 hour")
    case .oneDay: return localized("After 1 day")
    case .sevenDays: return localized("After 7 days")
    case .never: return localized("Never")
    }
}

private final class GeneralSettingsClosingNote: HostView {
    override init() {
        super.init()
        let icon = HostIconView(.info, size: 15, color: HostStyle.Chrome.body)
        let note = HostLabel(localized("Plugin updates live with Installed on the Menu page. How the Menu opens, and how long to hold the trigger, sit at the foot of the sidebar. Spinnet's own updates are in About."),
                             style: HostTextStyle(size: 12), color: HostStyle.Chrome.body)
        note.lineSpacing = 1.5
        for view in [icon, note] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            note.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            note.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            note.topAnchor.constraint(equalTo: topAnchor),
            note.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
}

/// Snap the successive edges of the page's half-point dividers. On a
/// 1x screen the first uses a pixel and the second shares its ending edge.
private final class GeneralSettingsHairline: HostView {
    private let divider = SettingsRowDividerView()
    private let precedingHairlines: CGFloat

    init(precedingHairlines: CGFloat) {
        self.precedingHairlines = precedingHairlines
        super.init()
        addSubview(divider)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let start = precedingHairlines * divider.intrinsicContentSize.height
        let end = start + divider.intrinsicContentSize.height
        return NSSize(width: NSView.noIntrinsicMetric, height: pixelRounded(end) - pixelRounded(start))
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        divider.frame = bounds
    }
}

/// Vertical groups shared by the General page and its own subsections.
final class GeneralSettingsStack: NSStackView {
    var sectionName: String? {
        didSet {
            setAccessibilityElement(sectionName != nil)
            setAccessibilityLabel(sectionName)
        }
    }

    init(horizontalInset: CGFloat = 0, verticalInset: CGFloat = 0, spacing: CGFloat = 0) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        self.spacing = spacing
        edgeInsets = NSEdgeInsets(top: verticalInset, left: horizontalInset, bottom: verticalInset, right: horizontalInset)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityRole() -> NSAccessibility.Role? { sectionName == nil ? super.accessibilityRole() : .group }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .role, sectionName != nil { return NSAccessibility.Role.group.rawValue }
        return super.accessibilityAttributeValue(attribute)
    }

    func addSpace(_ height: CGFloat) {
        let space = NSView()
        space.heightAnchor.constraint(equalToConstant: height).isActive = true
        addRow(space)
    }

    func addRow(_ view: NSView, fill: Bool = true, after spacing: CGFloat? = nil) {
        addArrangedSubview(view)
        if fill {
            view.widthAnchor.constraint(equalTo: widthAnchor, constant: -edgeInsets.left - edgeInsets.right).isActive = true
        }
        if let spacing { setCustomSpacing(spacing, after: view) }
    }
}

extension NSView {
    func pinGeneralContent(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}

/// SwiftUI's text avoids putting a final word on a line by itself.
final class GeneralSettingsBalancedRow: HostView {
    let row: SettingsCardRowView
    private let detail: String
    private weak var detailLabel: HostLabel?

    init(title: String, detail: String, control: NSView) {
        self.detail = detail
        row = SettingsCardRowView(title: title, detail: detail, control: control)
        super.init()
        pinGeneralContent(row)
        if let index = detail.lastIndex(of: " "),
           let label = row.textView.subviews.compactMap({ $0 as? HostLabel }).first(where: { $0.text == detail }) {
            var keptTogether = detail
            keptTogether.replaceSubrange(index...index, with: "\u{00a0}")
            label.attributedText = NSAttributedString(string: keptTogether)
            detailLabel = label
            label.setAccessibilityValue(detail)
        }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func layout() {
        super.layout()
        detailLabel?.setAccessibilityValue(detail)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }
}

extension SettingsCapsulePopUpButton {
    func linkSettingsTitle(in row: SettingsCardRowView) {
        let label = row.textView.subviews.first { ($0 as? HostLabel)?.text == row.textView.title }
        setAccessibilityTitleUIElement(label)
        cell?.setAccessibilityTitleUIElement(label)
    }
}

/// The failure label leaves a fractional point in Startup's SwiftUI
/// layout, so the switch's centre tie snaps towards the top at 1x.
private final class LaunchAtLoginSwitchPlacement: HostView {
    var roundsDown = false {
        didSet { if roundsDown != oldValue { needsLayout = true } }
    }

    private let control: NSSwitch

    init(_ control: NSSwitch) {
        self.control = control
        super.init()
        addSubview(control)
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { control.intrinsicContentSize }

    override func layout() {
        super.layout()
        let center = ((superview?.bounds.height ?? bounds.height) - bounds.height) / 2
        let offset = roundsDown ? pixelRounded(center, .down) - pixelRounded(center) : 0
        control.frame = bounds.offsetBy(dx: 0, dy: offset)
    }
}

final class GeneralSettingsToggle: NSSwitch {
    var isOn: Bool {
        get { state == .on }
        set {
            if newValue != isOn { state = newValue ? .on : .off }
        }
    }

    private let onChange: (Bool) -> Void

    init(label: String, hint: String? = nil, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        target = self
        action = #selector(change)
        setAccessibilityLabel(label)
        setAccessibilityHelp(hint)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .switch }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .subrole: return accessibilitySubrole()?.rawValue
        case .value: return NSNumber(value: isOn ? 1 : 0)
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    @objc private func change() { onChange(isOn) }
}

/// A native bordered button with the action and accessibility name of a SwiftUI button.
final class GeneralSettingsButton: NSButton {
    private let onPress: () -> Void
    private let spokenName: String
    private var spokenHint: String?

    init(title: String, label: String, hint: String? = nil, size: NSControl.ControlSize = .regular,
         action: @escaping () -> Void) {
        onPress = action
        spokenName = label
        spokenHint = hint
        super.init(frame: .zero)
        self.title = title
        controlSize = size
        font = .systemFont(ofSize: NSFont.systemFontSize(for: size))
        bezelStyle = .push
        setButtonType(.momentaryPushIn)
        target = self
        self.action = #selector(press)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityChildren([])
        setAccessibilityLabel(label)
        setAccessibilityHelp(hint)
        cell?.setAccessibilityLabel(label)
        cell?.setAccessibilityTitle("")
        cell?.setAccessibilityHelp(hint)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityLabel() -> String? { spokenName }
    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityHelp() -> String? { spokenHint }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .title, .value: return nil
        case .description: return spokenName
        case .children: return []
        case .enabled: return NSNumber(value: isEnabled)
        case .help: return spokenHint
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    func updateHint(_ hint: String) {
        spokenHint = hint
        setAccessibilityHelp(hint)
        cell?.setAccessibilityHelp(hint)
    }

    @objc private func press() { onPress() }
}

/// A footnote or warning backed by a system symbol and a wrapping label.
final class GeneralSettingsSymbolLabel: HostView {
    private let image = GeneralSettingsDecorationImage()
    private let label: HostLabel
    private let font: NSFont?
    private let color: NSColor
    private let spacing: CGFloat
    private var symbol: String?
    private var message: String?
    private var imageWidth: NSLayoutConstraint!
    private var imageHeight: NSLayoutConstraint!
    var combineAccessibility = false

    init(font: NSFont?, color: NSColor, spacing: CGFloat) {
        self.font = font
        self.color = color
        self.spacing = spacing
        label = HostLabel(style: HostTextStyle(size: 12), color: color)
        super.init()
        image.contentTintColor = color
        image.imageScaling = .scaleProportionallyUpOrDown
        image.setAccessibilityElement(false)
        for view in [image, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        imageWidth = image.widthAnchor.constraint(equalToConstant: 0)
        imageHeight = image.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageWidth, imageHeight,
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: spacing),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func setText(_ text: String, symbol: String) {
        guard message != text || self.symbol != symbol else { return }
        message = text
        self.symbol = symbol
        if let font {
            label.attributedText = NSAttributedString(string: text, attributes: [.font: font])
        } else {
            label.text = text
        }
        setAccessibilityElement(combineAccessibility)
        if combineAccessibility {
            label.accessibilityKind = .hidden
            setAccessibilityRole(.staticText)
            setAccessibilityValue(text)
            setAccessibilityChildren([])
        }
        updateImage()
    }

    override func hostEnvironmentDidChange() {
        super.hostEnvironmentDidChange()
        updateImage()
    }

    private func updateImage() {
        let font = font ?? label.style.nsFont(scale: hostEnvironment.textScale)
        let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
        let symbolImage = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
            .withSymbolConfiguration(configuration)
        image.image = symbolImage
        imageWidth.constant = symbolImage?.alignmentRect.width ?? 0
        imageHeight.constant = symbolImage?.size.height ?? 0
    }

    override func accessibilityRole() -> NSAccessibility.Role? { combineAccessibility ? .staticText : nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if combineAccessibility {
            switch attribute {
            case .role: return accessibilityRole()?.rawValue
            case .children: return []
            default: break
            }
        }
        return super.accessibilityAttributeValue(attribute)
    }

    override func accessibilityFrame() -> NSRect {
        let size = label.size(forWidth: label.bounds.width)
        let width = label.frame.minX + size.width
        let inset = pixelRounded((font?.pointSize ?? label.style.size * hostEnvironment.textScale) / 10)
        let rect = NSRect(x: inset, y: 0, width: width - inset, height: bounds.height)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }
}

/// Decorative images have no independent accessibility content.
final class GeneralSettingsDecorationImage: NSImageView {
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role, .description, .title: return nil
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
