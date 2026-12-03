import AppKit

extension NSView {
    /// How many pixels one point covers where this view draws: its window's
    /// backing scale, or 1 before it is in a window.
    var pixelScale: CGFloat { window?.backingScaleFactor ?? 1 }

    /// Rounds a length or an offset to this view's pixel grid, as SwiftUI
    /// rounds its layout to the display's pixels: to whole points at 1x and
    /// to half points at 2x.
    func pixelRounded(_ value: CGFloat, _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> CGFloat {
        let scale = pixelScale
        return (value * scale).rounded(rule) / scale
    }
}
