import AppKit

final class HostPopupButton: NSPopUpButton {
    init(popupCell: NSPopUpButtonCell? = nil) {
        super.init(frame: .zero, pullsDown: false)
        if let popupCell { cell = popupCell }
        isBordered = false
        font = HostStyle.TextStyle.body.nsFont(scale: 1)
        wantsLayer = true
        layer?.cornerRadius = HostStyle.Settings.Radius.sm
        answerPointer(.quiet())
        updateFill()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let title = titleOfSelectedItem ?? ""
        let textWidth = (title as NSString).size(withAttributes: [.font: font ?? HostStyle.Font.body]).width
        return NSSize(width: ceil(textWidth) + 38, height: HostStyle.buttonHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let style: [NSAttributedString.Key: Any] = [
            .font: font ?? HostStyle.Font.body, .foregroundColor: NSColor.labelColor
        ]
        let title = NSAttributedString(string: titleOfSelectedItem ?? "", attributes: style)
        let textHeight = title.size().height
        title.draw(in: NSRect(x: 12, y: (bounds.height - textHeight) / 2,
                              width: max(0, bounds.width - 36), height: textHeight))
        LucideIcon.chevronsUpDown.image(size: 12, color: .secondaryLabelColor)
            .draw(in: NSRect(x: bounds.width - 20, y: (bounds.height - 12) / 2, width: 12, height: 12))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateFill()
    }

    override func accessibilityFrame() -> NSRect {
        window.map { $0.convertToScreen(convert(bounds, to: nil)) } ?? .zero
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { pointerFeedback?.focusPath.fill() }

    private func updateFill() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = HostStyle.Settings.fill.cgColor
        }
    }
}
