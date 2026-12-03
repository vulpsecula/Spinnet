import AppKit
import CoreText

/// SwiftUI's RestartSpinnetLink: "Restart Spinnet" as a small link button,
/// read by VoiceOver as "Restart Spinnet to finish enabling Screen
/// Recording". It shows the pointing-hand cursor. Like the original, and
/// like the native buttons beside it, it keeps the small control font
/// (11 pt) whatever the Host's Text Size.
final class RestartSpinnetLinkButton: NSButton {
    var actionHandler: () -> Void
    private let linkFont = HostTextStyle(size: 11).nsFont(scale: 1)

    init(action: @escaping () -> Void) {
        actionHandler = action
        super.init(frame: .zero)
        let title = localized("Restart Spinnet")
        installSettingsCell(title: title, action: #selector(activate)) { [weak self] in self?.refreshColors() }
        setAccessibilityRole(.link)
        setAccessibilityLabel(localized("Restart Spinnet to finish enabling Screen Recording"))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { textLine().size }
    override var isEnabled: Bool {
        didSet {
            refreshColors()
            window?.invalidateCursorRects(for: self)
        }
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let (line, size, baseline) = textLine()
        context.saveGState()
        if isFlipped {
            context.translateBy(x: 0, y: bounds.minY + bounds.maxY)
            context.scaleBy(x: 1, y: -1)
        }
        context.textMatrix = .identity
        if pixelScale == 1 {
            context.setAllowsFontSubpixelQuantization(false)
            context.setShouldSubpixelQuantizeFonts(false)
        }
        context.textPosition = CGPoint(x: pixelRounded(bounds.midX - size.width / 2),
                                       y: bounds.maxY - pixelRounded((bounds.height - size.height) / 2) - baseline)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return accessibilityRole()?.rawValue
        case .children: return []
        case .value: return accessibilityValue()
        case .enabled: return NSNumber(value: isEnabled)
        case .title: return nil
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    override func accessibilityTitle() -> String? { nil }
    override func accessibilityValue() -> Any? { nil }
    override func accessibilityFrame() -> NSRect { settingsAccessibilityFrame }

    private func refreshColors() { needsDisplay = true }

    private func textLine() -> (line: CTLine, size: NSSize, baseline: CGFloat) {
        let color = HostStyle.faded(.linkColor, isEnabled ? (isHighlighted ? 0.7 : 1) : 0.45)
        let attributes: [NSAttributedString.Key: Any] = [.font: linkFont, .foregroundColor: color]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: attributes))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        let baseline = ascent.rounded()
        return (line, NSSize(width: pixelRounded(width, .up), height: baseline + ceil(descent)), baseline)
    }

    @objc private func activate() { if isEnabled { actionHandler() } }
}
