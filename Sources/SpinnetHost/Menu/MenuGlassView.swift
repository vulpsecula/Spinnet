import AppKit

extension NSBezierPath {
    /// A key's path, for AppKit's own drawing. The full ring, two circles,
    /// is filled between them.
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

/// The system's Liquid Glass cut to the Menu's glass shape, laid under the
/// Menu view: one pane of Regular glass under the keys, the gutters between
/// them and the Hub, reaching out under a raised key and the open Alternate
/// Ring. The glass itself is the system's; its rim and shadow, which would
/// follow the pane's own edge, are cut away with everything outside the
/// shape, and the Menu draws them along the shape instead. It never takes the
/// pointer.
@available(macOS 26.0, *)
final class MenuLiquidGlassView: NSView {
    private let pane = NSGlassEffectView()

    /// How far the pane reaches past this view on every side, so the edge
    /// the system lights lies outside any shape the Menu can take.
    private static let overreach: CGFloat = 48

    /// `cut` is the Menu's glass shape (`RadialMenuView.glassCut`), in the
    /// coordinates of a view with this view's frame. The Menu keeps it as it
    /// draws, so the glass rises with the keys in the same frames.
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

    /// Takes the Menu's own theme, which may differ from the window's.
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
