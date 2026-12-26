import AppKit

extension NSView {
    var pixelScale: CGFloat { window?.backingScaleFactor ?? 1 }

    func pixelRounded(_ value: CGFloat, _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> CGFloat {
        let scale = pixelScale
        return (value * scale).rounded(rule) / scale
    }
}
