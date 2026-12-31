import AppKit

extension CGRect {
    func insetForFrame(dx: CGFloat, dy: CGFloat) -> CGRect {
        // An oversized inset returns CGRect.null, whose infinite origin
        // cannot be assigned to an AppKit frame during layout.
        let frame = insetBy(dx: dx, dy: dy)
        return frame.isNull ? .zero : frame
    }
}

extension NSView {
    var pixelScale: CGFloat { window?.backingScaleFactor ?? 1 }

    func pixelRounded(_ value: CGFloat, _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> CGFloat {
        let scale = pixelScale
        return (value * scale).rounded(rule) / scale
    }
}
