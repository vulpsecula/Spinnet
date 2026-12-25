import AppKit

/// An icon that fills its view, as the Library's buttons turn and tint it.
final class PluginLibraryGlyphView: HostTurningView {
    private let glyph: HostIconView

    var color: NSColor {
        get { glyph.color }
        set { glyph.color = newValue; needsDisplay = true }
    }

    init(_ icon: LucideIcon, size: CGFloat, color: NSColor) {
        glyph = HostIconView(icon, size: size, color: color)
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var intrinsicContentSize: NSSize { glyph.intrinsicContentSize }

    override func draw(_ dirtyRect: NSRect) {
        glyph.frame = bounds
        glyph.draw(dirtyRect)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
