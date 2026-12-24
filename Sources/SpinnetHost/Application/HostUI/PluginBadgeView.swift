import AppKit

/// The round badge that names a Plugin in a row or sheet header: its symbol
/// or template picture in the accent on a tinted disc, a full-colour picture
/// as its own tile, and a grey puzzle piece when there is no icon to show.
final class PluginBadgeView: HostView {
    let side: CGFloat
    private let icon: MenuItemIconImageView
    private let fallback: HostIconView
    private var shown: MenuItemIcon?
    /// Drawn on the accent fill of a highlighted row.
    var isHighlighted = false { didSet { if isHighlighted != oldValue { refreshLayerColors() } } }

    /// A disc unless `cornerRadius` says otherwise, as in a sheet's header.
    init(side: CGFloat, cornerRadius: CGFloat? = nil, icon: MenuItemIcon? = nil) {
        self.side = side
        let glyph = (side * 0.58).rounded()
        self.icon = MenuItemIconImageView(icon: .neutral, side: side, symbolPointSize: glyph, tint: HostStyle.accent)
        fallback = HostIconView(.puzzlePiece, size: glyph, color: HostStyle.Chrome.secondary)
        super.init()
        setAccessibilityElement(false)
        setAccessibilityChildren([])
        layer?.cornerRadius = cornerRadius ?? side / 2
        addSubview(self.icon)
        addSubview(fallback)
        update(icon)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(_ icon: MenuItemIcon?) {
        shown = icon
        self.icon.icon = icon ?? .neutral
        self.icon.isHidden = icon == nil
        fallback.isHidden = icon != nil
        refreshLayerColors()
    }

    override var intrinsicContentSize: NSSize { NSSize(width: side, height: side) }

    override func updateLayerColors() {
        let isPicture = shown?.picture?.isTemplate == false
        let fill: NSColor? = isPicture ? nil : isHighlighted ? NSColor.white.withAlphaComponent(0.94)
            : shown == nil ? HostStyle.Settings.fill : HostStyle.faded(HostStyle.accent, HostStyle.Settings.badgeTint)
        layer?.backgroundColor = fill?.cgColor
    }

    override func layout() {
        super.layout()
        icon.frame = bounds
        fallback.frame = NSRect(x: (bounds.width - fallback.size) / 2, y: (bounds.height - fallback.size) / 2,
                                width: fallback.size, height: fallback.size)
    }
}
