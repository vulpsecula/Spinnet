import AppKit

/// The Library can share a drawing context with native text fields inside
/// the editor's hosting view. Set the text matrix for each Phosphor draw,
/// since saving the graphics state does not save the text matrix.
final class PluginLibraryGlyphView: HostTurningView {
    private let glyph: HostIconView

    var color: NSColor {
        get { glyph.color }
        set { glyph.color = newValue; needsDisplay = true }
    }

    init(_ icon: PhosphorIcon, size: CGFloat, color: NSColor) {
        glyph = HostIconView(icon, size: size, color: color)
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var intrinsicContentSize: NSSize { glyph.intrinsicContentSize }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let previous = context.textMatrix
        context.textMatrix = .identity
        glyph.frame = bounds
        glyph.draw(dirtyRect)
        context.textMatrix = previous
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
