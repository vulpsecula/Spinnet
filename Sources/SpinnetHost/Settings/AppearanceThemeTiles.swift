import AppKit
import SpinnetCore

final class AppearanceThemeTiles: PluginLibraryLayout {
    private let buttons: [AppearanceThemeTile]
    var selectedIndex = -1 {
        didSet {
            for (index, button) in buttons.enumerated() { button.chosen = index == selectedIndex }
        }
    }

    init(titles: [String], select: @escaping (Int) -> Void) {
        buttons = titles.enumerated().map { index, title in
            AppearanceThemeTile(title: title, theme: AppearanceThemeTile.Theme.allCases[index]) { select(index) }
        }
        super.init()
        group(localized("Menu Theme"))
        buttons.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func measure(width: CGFloat) -> NSSize {
        NSSize(width: width.isFinite ? width : HostStyle.Settings.sideColumnWidth,
               height: buttons.map { $0.intrinsicContentSize.height }.max() ?? 0)
    }

    override func placeContent() {
        let spacing = HostStyle.Settings.Space.s4
        let side = (bounds.width - spacing * CGFloat(buttons.count - 1)) / CGFloat(buttons.count)
        for (index, button) in buttons.enumerated() {
            place(button, x: CGFloat(index) * (side + spacing), y: 0, width: side, height: bounds.height)
        }
    }
}

private final class AppearanceThemeTile: NSButton, HostEnvironmentReading {
    typealias Theme = MenuAppearanceConfiguration.Theme

    private let actionHandler: () -> Void
    private let titleLabel: HostLabel
    private let picture: AppearanceThemePicture
    private let outline = SettingsRoundedChrome(radius: HostStyle.Settings.Radius.sm)
    private let pictureHeight = HostStyle.Settings.themeTilePictureHeight + 2 * HostStyle.Settings.themeTilePadding
    var chosen = false {
        didSet {
            guard chosen != oldValue else { return }
            setAccessibilitySelected(chosen)
            refreshColors()
        }
    }

    init(title: String, theme: Theme, action: @escaping () -> Void) {
        actionHandler = action
        titleLabel = HostLabel(title, style: HostStyle.Settings.Font.caption)
        picture = AppearanceThemePicture(theme: theme)
        super.init(frame: .zero)
        installSettingsCell(title: title, action: #selector(activate)) { [weak self] in self?.refreshColors() }
        wantsLayer = true
        layer?.addSublayer(outline)
        addSubview(picture)
        titleLabel.accessibilityKind = .hidden
        titleLabel.alignment = .center
        titleLabel.lineLimit = 1
        addSubview(titleLabel)
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: 120, height: pictureHeight + HostStyle.Settings.themeTileLabelGap + titleLabel.intrinsicContentSize.height)
    }

    func hostEnvironmentDidChange() {
        titleLabel.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let frame = NSRect(x: 0, y: 0, width: bounds.width, height: pictureHeight)
        outline.resize(to: frame)
        let pad = HostStyle.Settings.themeTilePadding
        picture.frame = NSRect(x: pad, y: pad, width: max(0, frame.width - 2 * pad), height: max(0, frame.height - 2 * pad))
        titleLabel.frame = NSRect(x: 0, y: pictureHeight + HostStyle.Settings.themeTileLabelGap, width: bounds.width, height: titleLabel.intrinsicContentSize.height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func isAccessibilitySelected() -> Bool { chosen }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            outline.setBorder(chosen ? HostStyle.Chrome.label.withAlphaComponent(HostStyle.Settings.themeTileSelectionOpacity) : HostStyle.Settings.cardLine,
                              width: chosen ? HostStyle.Settings.themeTileSelectionWidth : HostStyle.Settings.hairline)
        }
        titleLabel.style = HostTextStyle(size: HostStyle.Settings.Font.caption.size, weight: chosen ? .semibold : .medium)
        picture.alphaValue = isHighlighted ? 0.72 : 1
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}

private final class AppearanceThemePicture: NSView {
    private let theme: AppearanceThemeTile.Theme

    init(theme: AppearanceThemeTile.Theme) {
        self.theme = theme
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let radius = HostStyle.Settings.themeTilePictureRadius
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).addClip()
        if theme == .system {
            drawTheme(dark: false, clip: NSRect(x: 0, y: 0, width: bounds.midX, height: bounds.height), in: context)
            drawTheme(dark: true, clip: NSRect(x: bounds.midX, y: 0, width: bounds.midX, height: bounds.height), in: context)
            NSColor.white.withAlphaComponent(0.6).setFill()
            NSRect(x: bounds.midX, y: 0, width: HostStyle.Settings.hairline, height: bounds.height).fill()
        } else {
            drawTheme(dark: theme == .dark, clip: bounds, in: context)
        }
    }

    private func drawTheme(dark: Bool, clip: NSRect, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: clip)
        let scale = window?.backingScaleFactor ?? 2
        if let wallpaper = SettingsStagePainter.image(size: bounds.size, scale: scale, dark: dark) {
            context.draw(wallpaper, in: bounds)
        }
        let centre = NSPoint(x: bounds.midX, y: bounds.midY)
        let geometry = RadialMenuLayout(itemCount: 8, innerRadius: 6, outerRadius: 20, itemCenterRadius: 13)
        let plate = dark ? HostStyle.rgb(0x171B2D).withAlphaComponent(0.78) : NSColor.white.withAlphaComponent(0.7)
        plate.setFill()
        for index in 0..<geometry.itemCount {
            let middle = 90 - CGFloat(index) * 45
            let start = middle - 21
            let end = middle + 21
            let wedge = NSBezierPath()
            wedge.appendArc(withCenter: centre, radius: geometry.outerRadius, startAngle: start, endAngle: end)
            let radians = end * .pi / 180
            wedge.line(to: NSPoint(x: centre.x + geometry.innerRadius * cos(radians),
                                   y: centre.y + geometry.innerRadius * sin(radians)))
            wedge.appendArc(withCenter: centre, radius: geometry.innerRadius, startAngle: end, endAngle: start, clockwise: true)
            wedge.close()
            wedge.fill()
        }
        let hub = geometry.innerRadius - 1
        NSBezierPath(ovalIn: NSRect(x: centre.x - hub, y: centre.y - hub, width: 2 * hub, height: 2 * hub)).fill()
    }
}
