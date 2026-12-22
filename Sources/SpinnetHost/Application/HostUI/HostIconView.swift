import AppKit
import CoreText

/// A Phosphor glyph drawn as SwiftUI's Phosphor draws it, in a square
/// frame. Hidden from VoiceOver.
final class HostIconView: HostTurningView {
    var icon: PhosphorIcon { didSet { needsDisplay = true } }
    var size: CGFloat { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var color: NSColor { didSet { needsDisplay = true } }
    /// A template image drawn in `color` in place of the Phosphor glyph,
    /// such as Spinnet's mark.
    var templateImage: NSImage? { didSet { needsDisplay = true } }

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
        if let templateImage {
            let rect = NSRect(x: bounds.midX - size / 2, y: bounds.midY - size / 2, width: size, height: size)
            let color = color
            // Tint in an image of its own, so the fill touches only the mark.
            NSImage(size: rect.size, flipped: false) { frame in
                templateImage.draw(in: frame)
                color.set()
                frame.fill(using: .sourceAtop)
                return true
            }.draw(in: rect)
            return
        }
        if icon.drawEvenly(at: CGPoint(x: bounds.midX, y: bounds.midY), size: size, color: color, in: context) { return }
        let font = icon.nsFont(size: size)
        let text = NSAttributedString(string: icon.glyph, attributes: [.font: font, .foregroundColor: color])
        let line = CTLineCreateWithAttributedString(text)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.saveGState()
        defer { context.restoreGState() }
        // A non-flipped view drawn inside a flipped table cell can inherit a
        // flipped text matrix from earlier text draws on the same CGContext.
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: bounds.midX - width / 2,
                                       y: bounds.midY - size / 2 + (-font.descender).rounded())
        CTLineDraw(line, context)
    }
}
