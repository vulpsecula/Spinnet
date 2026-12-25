import AppKit

/// Opens the menu that chooses which App's Menu the editor shows.
final class MenuAppSwitcherButton: NSButton {
    private let editor: MenuEditorModel
    private let label = SettingsStageControlContent.label("", style: HostStyle.Settings.Font.body)
    private let icon = NSImageView()
    private let content: SettingsStageControlContent
    private var appName = ""
    private let help = localized("Edit the default Menu, or what one App shows in its Slots")

    init(editor: MenuEditorModel) {
        self.editor = editor
        let appIcon = PluginLibraryFixedFrame(icon, width: 18, height: 18)
        let caret = PluginLibraryGlyphView(.chevronsUpDown, size: 12, color: HostStyle.Chrome.secondary)
        let line = PluginLibraryLine([appIcon, label, caret], spacing: HostStyle.Settings.popUpGap)
        line.compressedChild = 1
        content = SettingsStageControlContent(line, padding: HostStyle.Settings.popUpPadding)
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(openMenu))
        toolTip = help
        icon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(content)
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { content.intrinsicContentSize }

    func update() {
        let name = editor.editedApp?.name ?? localized("Default Menu")
        let image = editor.editedApp == nil ? NSApp.applicationIconImage : editor.editedAppIcon
        let enabled = editor.editingMenuIndex == nil
        guard label.text != name || icon.image !== image || isEnabled != enabled else { return }
        appName = editor.editedApp?.name ?? localized("Default")
        label.text = name
        icon.image = image
        isEnabled = enabled
        content.alphaValue = isEnabled ? 1 : HostStyle.Settings.disabledStageControlOpacity
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        content.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    private(set) lazy var list = AppListPresenter(alignment: .leading, content: { [weak self] in
        self?.listContent() ?? AppListContent()
    }, onChoose: { [weak self] in self?.edit($0) })

    /// The default Menu, the Apps with their own Menu and how many Slots each
    /// changes, then every other App, which gets its own Menu once chosen.
    private func listContent() -> AppListContent {
        var content = AppListContent()
        let defaultMenu = ListedApp(name: localized("Default Menu"), bundleID: Self.defaultMenuID, url: nil)
        content.leading = [.init(title: nil, items: [
            .init(app: defaultMenu, icon: NSApp.applicationIconImage, mark: editor.editedApp == nil ? .chosen : .none)
        ])]
        let apps = editor.switcherApps
        if !apps.isEmpty {
            content.leading.append(.init(title: localized("Have their own Menu"), items: apps.map { app in
                let slots = editor.overriddenSlotCount(of: app.bundleIdentifier)
                let listed = ListedApp(bundleID: app.bundleIdentifier.rawValue)
                return .init(app: ListedApp(name: app.name, bundleID: listed.bundleID, url: listed.url),
                             detail: slots == 0 ? nil : slots == 1 ? localized("1 Slot") : localized("\(slots) Slots"),
                             mark: editor.editedAppID == app.bundleIdentifier ? .chosen : .none)
            }))
        }
        if let app = editor.editedApp {
            content.removal = .init(title: localized("Remove \(app.name)’s Menu"), perform: editor.removeEditedApp)
        }
        return content
    }

    private static let defaultMenuID = "spinnet.default-menu"

    private func edit(_ app: ListedApp) {
        if app.bundleID == Self.defaultMenuID {
            editor.editApp(nil)
        } else {
            editor.addApp(bundleIdentifier: app.bundleID, name: app.name)
        }
    }

    @objc private func openMenu() {
        guard isEnabled, window != nil else { return }
        list.toggle(under: self)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityTitle() -> String? { localized("App") }
    override func accessibilityValue() -> Any? { appName }
    override func accessibilityHelp() -> String? { help }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityPerformShowMenu() -> Bool {
        guard isEnabled else { return false }
        openMenu()
        return true
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .title: return accessibilityTitle()
        case .value: return accessibilityValue()
        case .help: return accessibilityHelp()
        case .enabled: return NSNumber(value: isEnabled)
        case .children: return []
        default: return super.accessibilityAttributeValue(attribute)
        }
    }
}
