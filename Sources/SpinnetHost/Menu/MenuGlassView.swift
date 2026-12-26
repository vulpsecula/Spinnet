import AppKit

extension NSBezierPath {
    convenience init(menuPath: CGPath) {
        self.init()
        windingRule = .evenOdd
        menuPath.applyWithBlock { pointer in
            let element = pointer.pointee, points = element.points
            switch element.type {
            case .moveToPoint: move(to: points[0])
            case .addLineToPoint: line(to: points[0])
            case .addCurveToPoint: curve(to: points[2], controlPoint1: points[0], controlPoint2: points[1])
            case .addQuadCurveToPoint:
                let start = currentPoint, control = points[0], end = points[1]
                curve(to: end, controlPoint1: CGPoint(x: start.x + (control.x - start.x) * 2 / 3, y: start.y + (control.y - start.y) * 2 / 3),
                      controlPoint2: CGPoint(x: end.x + (control.x - end.x) * 2 / 3, y: end.y + (control.y - end.y) * 2 / 3))
            case .closeSubpath: close()
            @unknown default: break
            }
        }
    }
}

@available(macOS 26.0, *)
final class MenuLiquidGlassView: NSView {
    private let pane = NSGlassEffectView()

    /// How far the pane reaches past this view on every side, so the edge
    /// the system lights lies outside any shape the Menu can take.
    private static let overreach: CGFloat = 48

    init(frame frameRect: NSRect, cut: CALayer) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.mask = cut
        pane.style = .regular
        addSubview(pane)
        fit()
    }

    required init?(coder: NSCoder) { fatalError("MenuLiquidGlassView is not decoded from a nib") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fit()
    }

    func show(appearance menuAppearance: NSAppearance?) {
        if appearance?.name != menuAppearance?.name { appearance = menuAppearance }
    }

    private func fit() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pane.frame = bounds.insetBy(dx: -Self.overreach, dy: -Self.overreach)
        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
