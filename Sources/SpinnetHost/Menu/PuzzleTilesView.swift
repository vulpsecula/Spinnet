import AppKit

final class PuzzleTilesView: HostView {
    private let tiles = CALayer()
    private let rear = CAGradientLayer()
    private let front = CAGradientLayer()

    override init() {
        super.init()
        setAccessibilityElement(false)
        layer?.addSublayer(tiles)
        for tile in [rear, front] {
            tiles.addSublayer(tile)
            tile.cornerRadius = 15
            tile.cornerCurve = .continuous
            tile.colors = [HostStyle.rgb(0xBFD6FF).cgColor, HostStyle.rgb(0x6E9BF5).cgColor]
            tile.startPoint = CGPoint(x: 0, y: 0)
            tile.endPoint = CGPoint(x: 1, y: 1)

            tile.shadowColor = HostStyle.rgb(0x3D6FD8).cgColor
            tile.shadowOpacity = 0.28
            tile.shadowRadius = 8
            // The two tiles are nested in a rotated layer whose local
            // coordinates put positive y toward the card's bottom.
            tile.shadowOffset = CGSize(width: 0, height: 6)
            tile.frame.size = CGSize(width: 58, height: 58)
            let border = CAGradientLayer()
            border.frame = tile.bounds
            border.startPoint = tile.startPoint
            border.endPoint = tile.endPoint
            border.colors = [NSColor.white.withAlphaComponent(0.8).cgColor, NSColor.white.withAlphaComponent(0.1).cgColor]
            let ring = CAShapeLayer()
            ring.frame = border.bounds
            let path = CGMutablePath()
            path.addPath(StageGlassView.outline(in: tile.bounds, radius: 15))
            path.addPath(StageGlassView.outline(in: tile.bounds.insetBy(dx: 1, dy: 1), radius: 14))
            ring.path = path
            ring.fillRule = .evenOdd
            border.mask = ring
            tile.addSublayer(border)
        }
        rear.opacity = 0.45
        rear.frame.origin = CGPoint(x: 23, y: 20)
        front.frame.origin = CGPoint(x: 17, y: 11)
        let image = PhosphorIcon.puzzlePiece.image(size: 30, color: .white)
        let icon = CALayer()
        var rect = NSRect(origin: .zero, size: image.size)
        icon.contents = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        icon.contentsGravity = .resizeAspect
        icon.shadowColor = NSColor.black.cgColor
        icon.shadowOpacity = 0.12
        icon.shadowRadius = 1
        icon.shadowOffset = CGSize(width: 0, height: 1)
        icon.frame = CGRect(x: 14, y: 14, width: 30, height: 30)
        front.addSublayer(icon)
        tiles.setAffineTransform(CGAffineTransform(rotationAngle: -14 * .pi / 180))
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override var intrinsicContentSize: NSSize { NSSize(width: 92, height: 80) }

    override func layout() {
        super.layout()
        withoutLayerActions {
            tiles.bounds = bounds
            tiles.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
}
