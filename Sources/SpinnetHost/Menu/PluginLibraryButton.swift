import AppKit

/// A plain Settings button with visible content supplied by its caller.
class PluginLibraryButton: NSButton, HostEnvironmentReading {
    let content: NSView
    var actionHandler: () -> Void
    var highlightChanged: ((Bool) -> Void)?
    var menuItems: (() -> [NSMenuItem])?
    private var spokenHelp: String?
    var minimumMenuWidth: CGFloat = 0
    var selected = false { didSet { setAccessibilitySelected(selected) } }

    init(title: String, content: NSView, action: @escaping () -> Void = {}) {
        self.content = content
        actionHandler = action
        super.init(frame: .zero)
        installSettingsCell(title: title, action: #selector(activate)) { [weak self] in
            guard let self else { return }
            highlightChanged?(isHighlighted)
        }
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var intrinsicContentSize: NSSize { content.librarySize() }
    override func layout() { super.layout(); content.frame = bounds }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }
    override func accessibilityRole() -> NSAccessibility.Role? { menuItems == nil ? .button : .menuButton }
    override func accessibilityTitle() -> String? { menuItems == nil ? nil : title }
    override func accessibilityLabel() -> String? { menuItems == nil ? title : nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityHelp() -> String? { spokenHelp }
    override func setAccessibilityHelp(_ help: String?) { spokenHelp = help }

    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); hostEnvironmentDidChange() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hostEnvironmentDidChange() }
    func hostEnvironmentDidChange() { invalidateIntrinsicContentSize(); needsLayout = true }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        case .title: return accessibilityTitle()
        case .description: return accessibilityLabel()
        case .enabled: return NSNumber(value: isEnabled)
        case .help: return accessibilityHelp()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.minimumWidth = minimumMenuWidth
        for item in menuItems?() ?? [] { menu.addItem(item) }
        return menu
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard menuItems != nil, isEnabled else { return false }
        activate()
        return true
    }

    @objc private func activate() {
        guard isEnabled else { return }
        if menuItems != nil {
            guard window != nil else { return }
            makeMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.minY - 3), in: self)
        } else {
            actionHandler()
        }
    }
}

/// A capsule whose label can include a Phosphor glyph.
final class PluginLibraryCapsule: PluginLibraryLayout {
    let parts: PluginLibraryLine
    var fill: () -> (NSColor, NSColor?) = { (HostStyle.Chrome.glass(1), nil) }
    var border: () -> NSColor = { HostStyle.Chrome.line(0.06) }
    var shadowTint: () -> NSColor = { .clear }
    var radius: CGFloat = 2
    var gloss = false
    var stretchesContent = false
    /// These HStacks resolve a half-pixel toward their top edge when
    /// the Host text grows and they keep their fixed capsule height.
    var roundsScaledContentDown = false
    private let artwork = SettingsCapsuleLayer()
    private let backing = NSView()
    private let height: CGFloat
    private let fixedWidth: CGFloat?

    init(_ views: [NSView], spacing: CGFloat = 5, padding: CGFloat, height: CGFloat, width: CGFloat? = nil,
         cornerRadius: CGFloat? = nil) {
        parts = PluginLibraryLine(views, spacing: spacing)
        self.height = height
        fixedWidth = width
        super.init()
        artwork.shapeRadius = cornerRadius
        parts.insets = NSEdgeInsets(top: 0, left: padding, bottom: 0, right: padding)
        backing.wantsLayer = true
        backing.layer?.addSublayer(artwork)
        addSubview(backing)
        addSubview(parts)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: fixedWidth ?? parts.measure(width: width).width, height: height)
    }

    override func placeContent() {
        backing.frame = bounds
        withoutLayerActions { artwork.resize(to: bounds) }
        parts.centerRounding = roundsScaledContentDown && hostEnvironment.textScale > 1 ? .down : .toNearestOrAwayFromZero
        if stretchesContent {
            parts.frame = bounds
            return
        }
        let size = parts.measure(width: bounds.width)
        place(parts, x: (bounds.width - size.width) / 2, y: 0, width: size.width, height: bounds.height)
    }

    func animateArtworkChange() {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = HostStyle.reduceMotion ? 0.12 : HostMotion.settle.nearlySettledDuration
        transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        backing.layer?.add(transition, forKey: "selection")
    }

    override func updateLayerColors() {
        withoutLayerActions {
            let colors = fill()
            artwork.setFill(colors.0, colors.1)
            if gloss {
                artwork.setGradientBorder(NSColor.white.withAlphaComponent(0.22), .white)
            } else {
                artwork.setBorder(border(), width: 0.5)
            }
            artwork.setShadow(shadowTint(), radius: radius, down: 1)
        }
    }
}
