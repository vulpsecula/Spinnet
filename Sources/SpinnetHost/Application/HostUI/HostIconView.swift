import AppKit
import CoreText

/// A Phosphor glyph drawn as SwiftUI's Phosphor draws it, in a square
/// frame. Hidden from VoiceOver.
final class HostIconView: NSView {
    var icon: PhosphorIcon { didSet { needsDisplay = true } }
    var size: CGFloat { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var color: NSColor { didSet { needsDisplay = true } }

    init(_ icon: PhosphorIcon, size: CGFloat = 16, color: NSColor = .labelColor) {
        self.icon = icon
        self.size = size
        self.color = color
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: size, height: size) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let font = icon.nsFont(size: size)
        let text = NSAttributedString(string: icon.glyph, attributes: [.font: font, .foregroundColor: color])
        let line = CTLineCreateWithAttributedString(text)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textPosition = CGPoint(x: bounds.midX - width / 2,
                                       y: bounds.midY - size / 2 + (-font.descender).rounded())
        CTLineDraw(line, context)
    }
}
