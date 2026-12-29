import AppKit
import SpinnetCore

final class ConfigurationImportSheetViewController: HostViewController {
    static let width: CGFloat = 480

    private let pending: PendingConfigurationImport
    private let appearance: MenuAppearanceModel?
    private let onCancel: () -> Void
    private let onImport: () -> Void
    private(set) lazy var cancel = HostCapsuleButton(title: localized("Cancel"), action: onCancel)
    private(set) lazy var confirm = HostCapsuleButton(title: localized("Import and Relaunch"), role: .accent, action: onImport)

    init(_ pending: PendingConfigurationImport, appearance: MenuAppearanceModel? = nil,
         onCancel: @escaping () -> Void, onImport: @escaping () -> Void) {
        self.pending = pending
        self.appearance = appearance
        self.onCancel = onCancel
        self.onImport = onImport
        super.init(nibName: nil, bundle: nil)
        if let appearance { observe(appearance) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        cancel.shortcut = .cancelAction
        confirm.shortcut = .defaultAction
        let configuration = pending.configuration
        let content = PrivacyVerticalLayout()
        func group(_ title: String, _ values: [(String, String)]) {
            guard !values.isEmpty else { return }
            content.append(PrivacySectionHeading(title), top: content.subviews.isEmpty ? 0 : HostStyle.Settings.Space.s5,
                           bottom: HostStyle.Settings.sectionHeadingGap)
            content.append(PluginAccessListView.card(values.map { ConfigurationImportValueRow(title: $0.0, value: $0.1) }))
        }
        group(localized("Replaced"), replaced(by: configuration))
        group(localized("Kept from This Mac"), kept)
        let asking = configuration.access.map { review in
            (review, PluginAccess.all(of: review.manifest, addedHosts: review.addedHTTPSHosts).filter {
                review.requestedAccess.contains($0.capability) || ($0.capability == .contactHTTPS && !review.addedHTTPSHosts.isEmpty)
            })
        }.sorted { $0.1.rank < $1.1.rank }
        for (review, access) in asking {
            let icon = MenuItemIcon(manifest: review.manifest, packageRoot: configuration.packageRoots[review.manifest.id])
            content.append(PluginReviewLabelView(icon: icon, name: review.manifest.name), top: HostStyle.Settings.Space.s5,
                           bottom: HostStyle.Settings.Space.s2)
            content.append(PluginAccessListView(access, showsHosts: true))
        }
        let others = configuration.plugins.count - asking.count
        if !asking.isEmpty, others > 0 {
            content.append(HostLabel(others == 1 ? localized("1 other Plugin asks for nothing new.")
                                        : localized("\(others) other Plugins ask for nothing new."),
                                     style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary),
                           top: HostStyle.Settings.Space.s3)
        }
        group(localized("To Enter Again"), configuration.credentialsToEnter.map { ($0.plugin.name, MenuEditorModel.listed($0.titles)) })

        let date = configuration.exportedAt.formatted(.dateTime.day().month(.wide).year().locale(HostLocalization.locale))
        let header = SettingsSheetHeaderView(badge: ConfigurationImportBadgeView(), title: localized("Import Configuration?"),
                                             subtitle: localized("Exported on \(date) from Spinnet \(configuration.spinnetVersion)"))
        let sheet = SettingsSheetView(width: Self.width, header: header, content: content,
                                      foot: SettingsSheetFootView(buttons: [cancel, confirm]))
        sheet.setAccessibilityElement(true)
        sheet.setAccessibilityRole(.group)
        sheet.setAccessibilityLabel(header.title.text)
        view = sheet
        applyModelState()
    }

    private func replaced(by configuration: StagedConfiguration) -> [(String, String)] {
        let slots = configuration.slotCount == 1 ? localized("1 Slot") : localized("\(configuration.slotCount) Slots")
        let overrides = configuration.overrideCount == 1 ? localized("1 App Override") : localized("\(configuration.overrideCount) App Overrides")
        let menu = configuration.slotCount == 0 ? localized("Empty")
            : configuration.overrideCount == 0 ? slots : localized("\(slots), \(overrides)")
        let plugins = configuration.plugins.count + configuration.refusedPlugins.count
        var values = [
            (localized("Menu"), menu),
            (localized("Plugins"), plugins == 0 ? localized("None") : localized("\(plugins), with their settings and data")),
            (localized("Settings"), localized("Appearance, Open Menu, General, Privacy"))
        ]
        if configuration.startsClipboardCollection {
            values.append((localized("Clipboard History"), localized("Starts to collect what you copy")))
        }
        return values
    }

    private var kept: [(String, String)] {
        var values: [(String, String)] = []
        let kept = pending.kept
        if kept.clipboardEntries > 0 {
            values.append((localized("Clipboard History"),
                           kept.clipboardEntries == 1 ? localized("1 entry") : localized("\(kept.clipboardEntries) entries")))
        }
        if kept.credentials > 0 { values.append((localized("Plugin credentials"), kept.credentials.formatted(.number.locale(HostLocalization.locale)))) }
        if kept.isActivated { values.append((localized("Activation"), localized("Activated"))) }
        return values
    }

    override func applyModelState() {
        if let appearance { view.updateHostEnvironment { $0.textScale = CGFloat(appearance.textScale) } }
    }
}

final class ConfigurationImportValueRow: PrivacyLayoutView {
    private let title: HostLabel
    private let value: HostLabel

    init(title: String, value: String) {
        self.title = HostLabel(title, style: HostStyle.Settings.Font.body)
        self.value = HostLabel(value, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.secondary)
        super.init()
        for label in [self.title, self.value] {
            label.accessibilityKind = .hidden
            addSubview(label)
        }
        spokenRole = .staticText
        setAccessibilityLabel(title)
        setAccessibilityValue(value)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func arrange(width: CGFloat, placing: Bool) -> CGFloat {
        let inset = HostStyle.Settings.Space.s4
        let available = max(1, width - 2 * inset - HostStyle.Settings.Space.s3)
        let titleWidth = min(title.size(forWidth: .infinity).width, available / 2)
        let titleHeight = title.size(forWidth: titleWidth).height
        let valueSize = value.size(forWidth: available - titleWidth)
        let height = max(HostStyle.Settings.Control.lg, max(titleHeight, valueSize.height) + 2 * HostStyle.Settings.Space.s2)
        place(title, x: inset, y: (height - titleHeight) / 2, width: titleWidth, height: titleHeight, placing: placing)
        place(value, x: width - inset - valueSize.width, y: (height - valueSize.height) / 2,
              width: valueSize.width, height: valueSize.height, placing: placing)
        return height
    }
}

/// Spinnet's own icon, as About shows it.
private final class ConfigurationImportBadgeView: HostView {
    private let image = NSImageView(image: NSApp.applicationIconImage)

    override init() {
        super.init()
        image.imageScaling = .scaleProportionallyUpOrDown
        image.setAccessibilityElement(false)
        setAccessibilityElement(false)
        addSubview(image)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: SettingsSheetHeaderView.badgeSide, height: SettingsSheetHeaderView.badgeSide)
    }

    override func layout() {
        super.layout()
        image.frame = bounds
    }
}
