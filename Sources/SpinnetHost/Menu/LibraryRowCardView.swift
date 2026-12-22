import AppKit

class LibraryRowCardView: PluginLibraryLayout {
    let content: PluginLibraryLine
    var ringed = false { didSet { refreshLayerColors() } }
    private var hoverArea: NSTrackingArea?
    private var hovering = false { didSet { refreshLayerColors() } }
    private let tracksHover: Bool
    private let artwork = SettingsRoundedChrome(radius: HostStyle.Settings.Radius.md)

    init(content: PluginLibraryLine, label: String, tracksHover: Bool = true) {
        self.content = content
        self.tracksHover = tracksHover
        super.init()
        addSubview(content)
        group(label)
        clipsToBounds = false
        layer?.insertSublayer(artwork, at: 0)
        observeDisplayOptionsForColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func accessibilityHelp() -> String? { nil }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == .help { return nil }
        return super.accessibilityAttributeValue(attribute)
    }

    override func measure(width: CGFloat) -> NSSize { content.measure(width: width) }
    override func placeContent() {
        content.frame = bounds
        withoutLayerActions { artwork.resize(to: bounds) }
    }

    override func updateLayerColors() {
        withoutLayerActions {
            // A single-layer card (Liquid Glass Design Spec): a quiet fill and
            // a half-point hairline, no shadow; hover deepens the fill.
            artwork.setFill(hovering ? HostStyle.Chrome.well(0.07) : HostStyle.Settings.cardFill)
            artwork.setBorder(ringed ? .controlAccentColor : HostStyle.Settings.cardLine,
                              width: ringed ? 1.5 : HostStyle.Settings.hairline)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracksHover else { return }
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
}
