import AppKit

class LibraryRowCardView: PluginLibraryLayout {
    let content: PluginLibraryLine
    private var hoverArea: NSTrackingArea?
    private var hovering = false { didSet { refreshLayerColors() } }
    private let tracksHover: Bool
    private let artwork = SettingsRoundedChrome(radius: 13)

    init(content: PluginLibraryLine, label: String, tracksHover: Bool = true) {
        self.content = content
        self.tracksHover = tracksHover
        super.init()
        addSubview(content)
        group(label)
        clipsToBounds = false
        layer?.insertSublayer(artwork, at: 0)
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
            artwork.setFill(HostStyle.Chrome.glass(1))
            artwork.setBorder(HostStyle.Chrome.line(0.05))
            artwork.setShadow(HostStyle.Chrome.shadow, opacity: hovering ? 0.12 : 0.06,
                              radius: hovering ? 5 : 3, down: 1)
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
