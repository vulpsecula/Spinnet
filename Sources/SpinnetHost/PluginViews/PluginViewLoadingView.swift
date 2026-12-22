import AppKit

/// A fetched section while the Host's request is out, after the Detail
/// board: a turning dashed circle beside two skeleton lines, 90% and 62%
/// of the width. VoiceOver reads "<section> is loading".
final class PluginViewLoadingView: PageLayoutView {
    let glyph = HostIconView(.circleDashed, size: 16, color: PluginUIStyle.List.accessory)
    private(set) var lines: [CALayer] = [CALayer(), CALayer()]
    static let lineHeight: CGFloat = 9
    static let lineGap: CGFloat = 6
    static let glyphGap: CGFloat = 10
    static let lineFractions: [CGFloat] = [0.9, 0.62]

    init(label accessibilityLabel: String) {
        super.init()
        for line in lines {
            line.cornerRadius = 5
            line.cornerCurve = .continuous
            layer?.addSublayer(line)
        }
        addSubview(glyph)
        setAccessibilityElement(true)
        setAccessibilityRole(.unknown)
        setAccessibilityChildren([])
        setAccessibilityLabel(accessibilityLabel)
        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(label accessibilityLabel: String) {
        setAccessibilityLabel(accessibilityLabel)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            glyph.spin(period: 2, forKey: "loading")
        } else {
            glyph.stopTurning(forKey: "loading")
        }
    }

    override func updateLayerColors() {
        for line in lines { line.backgroundColor = PluginUIStyle.List.skeleton.cgColor }
    }

    override func size(forWidth width: CGFloat) -> NSSize {
        NSSize(width: width, height: 2 * Self.lineHeight + Self.lineGap)
    }

    override func layout() {
        super.layout()
        let side = glyph.size
        place(glyph, x: 0, y: (bounds.height - side) / 2, size: NSSize(width: side, height: side))
        let x = side + Self.glyphGap
        let available = max(0, bounds.width - x)
        withoutLayerActions {
            for (index, line) in lines.enumerated() {
                let top = CGFloat(index) * (Self.lineHeight + Self.lineGap)
                let y = isFlipped ? top : bounds.height - top - Self.lineHeight
                line.frame = NSRect(x: x, y: y, width: pixelRounded(available * Self.lineFractions[index]),
                                    height: Self.lineHeight)
            }
        }
    }
}
