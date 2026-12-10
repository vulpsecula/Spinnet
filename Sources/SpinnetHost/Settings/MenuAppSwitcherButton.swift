import AppKit

/// Opens the menu that chooses which App's Menu the editor shows.
final class MenuAppSwitcherButton: NSButton {
    private let editor: MenuEditorModel
    // The icon is a layer of the button's own, not an image view: AppKit
    // manages a layer-backed view's layer geometry and can drop the hover's
    // scale, while a sublayer keeps it.
    private let icon = CALayer()
    private var iconImage: NSImage?
    private let well = CALayer()
    private var hoverArea: NSTrackingArea?
    private var isHovered = false
    private var appName = ""
    private let help = localized("Edit the default Menu, or what one App shows in its Slots")

    init(editor: MenuEditorModel) {
        self.editor = editor
        super.init(frame: .zero)
        installSettingsCell(title: "", action: #selector(openMenu))
        toolTip = help
        icon.contentsGravity = .resize
        layer?.addSublayer(well)
        layer?.addSublayer(icon)
        update()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: 36, height: 36) }
    override var isEnabled: Bool { didSet { updateHover(animated: false) } }

    func update() {
        appName = editor.editedApp?.name ?? localized("Default")
        iconImage = (editor.centre.icon ?? NSApp.applicationIconImage).map { image in
            NSImage(size: NSSize(width: 26, height: 26), flipped: false) { rect in
                image.draw(in: rect)
                return true
            }
        }
        updateIconContents()
        isEnabled = editor.editingMenuIndex == nil
    }

    private func updateIconContents() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        withoutLayerActions {
            icon.contentsScale = scale
            icon.contents = iconImage?.layerContents(forContentsScale: scale)
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateIconContents()
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(HostMenuItem(localized("Default Menu")) { [editor] in editor.editApp(nil) })
        let apps = editor.switcherApps
        if !apps.isEmpty { menu.addItem(.separator()) }
        for app in apps {
            menu.addItem(HostMenuItem(app.name) { [editor] in editor.editApp(app.bundleIdentifier) })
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
        runningMenu.addItem(HostMenuItem(localized("Choose from Applications…"), action: editor.chooseAppToAdd))
        add.submenu = runningMenu
        menu.addItem(add)
        if let app = editor.editedApp {
            menu.addItem(.separator())
            let remove = HostMenuItem(localized("Remove \(app.name)…"), action: editor.removeEditedApp)
            remove.setAccessibilityLabel(localized("Remove App \(app.name)"))
            menu.addItem(remove)
        }
        return menu
    }

    @objc private func openMenu() {
        guard isEnabled, window != nil else { return }
        makeMenu().popUp(positioning: nil, at: NSPoint(x: bounds.minX, y: bounds.minY), in: self)
    }

    override func layout() {
        super.layout()
        withoutLayerActions {
            icon.bounds = NSRect(x: 0, y: 0, width: 26, height: 26)
            icon.position = CGPoint(x: pixelRounded(bounds.midX - 13) + 13, y: pixelRounded(bounds.midY - 13) + 13)
            well.frame = NSRect(x: bounds.midX - 20, y: bounds.midY - 20, width: 40, height: 40)
            well.cornerRadius = 20
        }
        updateHover(animated: false)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard NSBezierPath(ovalIn: bounds).contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) == nil ? nil : self
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: bounds).fill() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; updateHover(animated: true) }
    override func mouseExited(with event: NSEvent) { isHovered = false; updateHover(animated: true) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHover(animated: false)
    }

    private func updateHover(animated: Bool) {
        let raised = isHovered && isEnabled
        let previousOpacity = well.presentation()?.opacity ?? well.opacity
        effectiveAppearance.performAsCurrentDrawingAppearance {
            withoutLayerActions {
                well.backgroundColor = HostStyle.Chrome.well(0.07).cgColor
                well.opacity = raised ? 1 : 0
            }
        }
        let layer = icon
        // SwiftUI draws a disabled menu's label at half opacity.
        withoutLayerActions { icon.opacity = isEnabled ? 1 : 0.5 }
        let transform = CATransform3DMakeScale(raised ? 1.06 : 1, raised ? 1.06 : 1, 1)
        let previous = layer.presentation()?.transform ?? layer.transform
        withoutLayerActions { layer.transform = transform }
        if animated, window?.isVisible == true,
           let animation = HostMotion.raise.animation(keyPath: "transform") as? CABasicAnimation,
           let fade = HostMotion.raise.animation(keyPath: "opacity") as? CABasicAnimation {
            animation.fromValue = NSValue(caTransform3D: previous)
            animation.toValue = NSValue(caTransform3D: transform)
            layer.add(animation, forKey: "hover")
            fade.fromValue = previousOpacity
            fade.toValue = well.opacity
            well.add(fade, forKey: "hover")
        }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
    override func accessibilityTitle() -> String? { localized("App") }
    override func accessibilityValue() -> Any? { appName }
    override func accessibilityHelp() -> String? { help }
    override func accessibilityFrame() -> NSRect {
        let frame = settingsAccessibilityFrame
        guard isHovered, isEnabled else { return frame }
        return frame.insetBy(dx: -frame.width * 0.03, dy: -frame.height * 0.03)
    }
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
