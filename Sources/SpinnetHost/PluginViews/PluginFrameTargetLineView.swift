import AppKit

final class PluginFrameTargetLineView: PageLayoutView {
    var text: String {
        get { label.text }
        set {
            label.text = newValue
            setAccessibilityValue(newValue)
            invalidatePageLayout()
        }
    }

    private let divider = HostView()
    private let symbol = NSImageView()
    private let label = HostLabel(style: HostStyle.TextStyle.secondary, color: .secondaryLabelColor)

    override init() {
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityChildren([])
        label.accessibilityKind = .hidden
        label.lineLimit = 1
        symbol.image = NSImage(systemSymbolName: "character.cursor.ibeam", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: HostStyle.TextStyle.secondary.size, weight: .regular))
        symbol.imageScaling = .scaleNone
        symbol.contentTintColor = .secondaryLabelColor
        symbol.setAccessibilityElement(false)
        for view in [divider, symbol, label] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func updateLayerColors() {
        divider.layer?.backgroundColor = HostStyle.faded(.separatorColor, 0.6).cgColor
    }

    override func size(forWidth width: CGFloat) -> NSSize { .init(width: width, height: 36 + 1 / pixelScale) }

    override func accessibilityFrame() -> NSRect {
        let visibleHeight = 1 / pixelScale + (36 + label.size(forWidth: bounds.width).height) / 2
        let rect = NSRect(x: 0, y: 0, width: bounds.width, height: visibleHeight)
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    override func layout() {
        super.layout()
        let line = 1 / pixelScale
        let inset = HostStyle.Space.l
        let symbolSize = symbol.image?.size ?? .zero
        // SwiftUI's Label puts its title 8 points after the symbol's
        // alignment width, and centres the pair on the font's unrounded
        // line height; the symbol shares the title's baseline.
        let x = inset + (symbol.image?.symbolLayoutWidth ?? 0) + 8
        let size = label.size(forWidth: max(1, bounds.width - x - inset))
        let font = NSFont.systemFont(ofSize: HostStyle.TextStyle.secondary.size)
        let top = line + pixelRounded((36 - (font.ascender - font.descender)) / 2)
        let baseline = label.firstBaseline(forWidth: size.width)
        place(divider, y: 0, size: .init(width: bounds.width, height: line))
        place(symbol, x: inset, y: top + baseline - (symbol.image?.symbolBaseline ?? 0), size: symbolSize)
        place(label, x: x, y: top, size: size)
    }
}
