import AppKit

class LibraryRowCardView: PluginLibraryLayout {
    let content: PluginLibraryLine
    var ringed = false { didSet { refreshLayerColors() } }
    private var hovering = false { didSet { refreshLayerColors() } }
    private let tracksHover: Bool
    private var awaitsPlace = false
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

    /// A list that is rebuilt takes its cards out of the window and puts them
    /// back. A hovered card keeps its look if the place it then gets is under
    /// the pointer too.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard tracksHover else { return }
        trackPointer()
        guard hovering else { return }
        awaitsPlace = true
        needsLayout = true
    }

    override func layout() {
        if awaitsPlace, window != nil {
            awaitsPlace = false
            pointerMoved(inside: isUnderPointer)
        }
        super.layout()
    }

    override func mouseEntered(with event: NSEvent) { pointerMoved(inside: true) }
    override func mouseExited(with event: NSEvent) { pointerMoved(inside: false) }

    /// Override to show more of a hovered card.
    func pointerMoved(inside: Bool) { hovering = inside }
}
