import AppKit

/// A three-row column centres each row's content within its minimum height.
final class OpenMenuRowView: HostView {
    private let minimumHeight: CGFloat
    private let content: OpenMenuRowContent
    private let rule: CALayer?

    init(_ content: OpenMenuRowContent, minimumHeight: CGFloat, hasRule: Bool) {
        self.content = content
        self.minimumHeight = minimumHeight
        rule = hasRule ? CALayer() : nil
        super.init()
        addSubview(content)
        if let rule { layer?.addSublayer(rule) }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func height(at width: CGFloat) -> CGFloat { content.isHidden ? 0 : max(minimumHeight, content.height(at: width)) }

    override func layout() {
        super.layout()
        let height = content.height(at: bounds.width)
        content.frame = NSRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
        content.needsLayout = true
        withoutLayerActions { rule?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 0.5) }
    }

    override func updateLayerColors() {
        withoutLayerActions { rule?.backgroundColor = HostStyle.Chrome.line(0.10).cgColor }
    }
}

class OpenMenuRowContent: HostView {
    func height(at width: CGFloat) -> CGFloat { 0 }

    func place(_ view: NSView, x: CGFloat, y: CGFloat, size: NSSize) {
        // Measure and position from the unrounded row origin, then snap to
        // the panel's pixel grid. Child labels lay out their text themselves.
        let windowOrigin = convert(NSPoint.zero, to: nil)
        let origin = NSPoint(x: windowOrigin.x, y: (window?.contentView?.bounds.height ?? 0) - windowOrigin.y)
        let x = pixelRounded(origin.x + x) - origin.x
        let y = pixelRounded(origin.y + y) - origin.y
        view.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        if let label = view as? HostLabel, label.attributedText?.string.contains("\u{2060}") == true {
            label.setAccessibilityValue(label.text)
        }
    }

    static func title(_ text: String) -> HostLabel {
        HostLabel(text, style: HostStyle.Settings.Font.body, color: HostStyle.Chrome.label)
    }

    static func note(_ text: String, color: NSColor = HostStyle.Chrome.secondary,
                     keepLastWordsTogether: Bool = false) -> HostLabel {
        let label = HostLabel(text, style: HostTextStyle(size: 11), color: color)
        label.lineLimit = nil
        if keepLastWordsTogether, let space = text.lastIndex(of: " ") {
            var displayed = text
            // Word joiners preserve the normal-width space and prevent an isolated last word.
            displayed.replaceSubrange(space...space, with: "\u{2060} \u{2060}")
            label.attributedText = NSAttributedString(string: displayed)
        }
        return label
    }
}

extension HostLabel {
    /// The first baseline of a Host text style, snapped as HostLabel draws it.
    var openMenuBaseline: CGFloat { style.nsFont(scale: hostEnvironment.textScale).ascender.rounded() }
}
