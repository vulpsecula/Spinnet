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
        let caret = PluginLibraryGlyphView(.caretUpDown, size: 12, color: HostStyle.Chrome.secondary)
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

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.minimumWidth = 236
        let defaultMenu = HostMenuItem(localized("Default Menu")) { [editor] in editor.editApp(nil) }
        defaultMenu.state = editor.editedApp == nil ? .on : .off
        defaultMenu.image = menuImage(NSApp.applicationIconImage)
        menu.addItem(defaultMenu)
        let apps = editor.switcherApps
        if !apps.isEmpty { menu.addItem(.separator()) }
        for app in apps {
            let item = HostMenuItem(app.name) { [editor] in editor.editApp(app.bundleIdentifier) }
            item.state = editor.editedAppID == app.bundleIdentifier ? .on : .off
            item.image = menuImage(appImage(for: app))
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let add = NSMenuItem(title: localized("Add App"), action: nil, keyEquivalent: "")
        let runningMenu = NSMenu()
        let running = editor.runningAppsToAdd
        for app in running {
            runningMenu.addItem(HostMenuItem(app.name) { [editor] in
                _ = editor.addApp(bundleIdentifier: app.bundleIdentifier.rawValue, name: app.name)
            })
        }
        if !running.isEmpty { runningMenu.addItem(.separator()) }
        runningMenu.addItem(HostMenuItem(localized("Choose from Applications"), action: editor.chooseAppToAdd))
        add.submenu = runningMenu
        menu.addItem(add)
        if let app = editor.editedApp {
            menu.addItem(.separator())
            let removeTitle = localized("Remove \(app.name)")
            let remove = HostMenuItem(removeTitle, action: editor.removeEditedApp)
            remove.attributedTitle = NSAttributedString(string: removeTitle, attributes: [
                .foregroundColor: HostStyle.Chrome.refusedText
            ])
            remove.setAccessibilityLabel(localized("Remove App \(app.name)"))
            menu.addItem(remove)
        }
        return menu
    }

    private func appImage(for app: MenuEditorApp) -> NSImage? {
        if editor.editedAppID == app.bundleIdentifier, let icon = editor.editedAppIcon { return icon }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier.rawValue).first,
           let icon = running.icon { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier.rawValue) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    private func menuImage(_ image: NSImage?) -> NSImage? {
        guard let icon = image?.copy() as? NSImage else { return nil }
        icon.size = NSSize(width: HostStyle.Settings.Space.s4, height: HostStyle.Settings.Space.s4)
        return icon
    }

    @objc private func openMenu() {
        guard isEnabled, window != nil else { return }
        popUpMenuBelow(makeMenu())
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
