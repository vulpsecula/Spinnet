import AppKit

extension NSBezierPath {
    /// The path as Core Graphics draws it, element by element.
    var menuGlassPath: CGPath {
        let path = CGMutablePath()
        var points = [NSPoint](repeating: .zero, count: 3)
        for index in 0..<elementCount {
            switch element(at: index, associatedPoints: &points) {
            case .moveTo: path.move(to: points[0])
            case .lineTo: path.addLine(to: points[0])
            case .curveTo, .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
            case .closePath: path.closeSubpath()
            @unknown default: break
            }
        }
        return path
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
    private let cut = CAShapeLayer()
    private var shape: CGPath?

    /// How far the pane reaches past this view on every side, so the edge
    /// the system lights lies outside any shape the Menu can take.
    private static let overreach: CGFloat = 48

    override init(frame frameRect: NSRect) {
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

    /// Shows the glass cut to `shape`, given in the coordinates of a view
    /// with this view's frame, in the Menu's own theme (`appearance`, which
    /// may differ from the window's). The new shape lands in the same frame
    /// as the Menu drawn over it, never animated on its own.
    func show(_ shape: CGPath, appearance menuAppearance: NSAppearance?) {
        if appearance?.name != menuAppearance?.name { appearance = menuAppearance }
        guard shape != self.shape else { return }
        self.shape = shape
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cut.path = shape
        CATransaction.commit()
    }

    private func fit() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pane.frame = bounds.insetBy(dx: -Self.overreach, dy: -Self.overreach)
        cut.frame = bounds
        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
