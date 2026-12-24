import AppKit

/// SwiftUI's PluginShortcutChip: the shortcut in the rounded system font,
/// 11 pt medium, secondary label colour, 5 points in at each side and 1
/// above and below, on a 4-point-radius fill of the label colour at 0.08.
/// Hidden from VoiceOver (the button around it says the shortcut).
final class PluginShortcutChipView: HostView {
    var text: String {
        get { label.text }
        set { label.text = newValue; invalidateIntrinsicContentSize(); needsLayout = true }
    }

    /// Off inside a native button, as its label draws (HostLabel).
    var quantizesGlyphs: Bool {
        get { label.quantizesGlyphs }
        set { label.quantizesGlyphs = newValue }
    }

    /// On a primary button's accent: white on a white quarter fill.
    var isOnAccent = false {
        didSet {
            guard isOnAccent != oldValue else { return }
            label.textColor = isOnAccent ? .alternateSelectedControlTextColor : .secondaryLabelColor
            refreshLayerColors()
        }
    }

    private let label: HostLabel
    private let horizontalInset: CGFloat = 5
    private let verticalInset: CGFloat = 1

    init(text: String) {
        label = HostLabel(text, style: HostTextStyle(size: 11, weight: .medium, design: .rounded),
                          color: .secondaryLabelColor)
        super.init()
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        addSubview(label)
        setAccessibilityElement(false)
        setAccessibilityChildren([])
        layer?.cornerRadius = 4
        layer?.cornerCurve = .continuous
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize {
        let size = label.intrinsicContentSize
        return NSSize(width: size.width + 2 * horizontalInset, height: size.height + 2 * verticalInset)
    }

    override func layout() {
        super.layout()
        label.frame = NSRect(x: bounds.minX + horizontalInset, y: bounds.minY + verticalInset,
                             width: max(0, bounds.width - 2 * horizontalInset),
                             height: max(0, bounds.height - 2 * verticalInset))
    }

    override func hostEnvironmentDidChange() {
        label.hostEnvironmentDidChange()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func updateLayerColors() {
        layer?.backgroundColor = (isOnAccent ? NSColor(white: 1, alpha: 0.25) : HostStyle.quietFill(0.08)).cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
