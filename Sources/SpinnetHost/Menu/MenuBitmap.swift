import AppKit

/// The Editor Mode Menu drawn into its own 8-bit bitmap, for its layer to
/// show as it is (`RadialMenuView.updateLayer`).
///
/// Drawn into its layer, the Menu's gradients and shadows are recorded and
/// then rasterized by Core Animation in the window's format: half floats on
/// a display with extended range, about 300 ms for a whole Menu on the main
/// thread. The same drawing into an 8-bit bitmap takes about 30 ms.
@MainActor
final class MenuBitmap {
    private var context: CGContext?
    private var size: CGSize = .zero
    private(set) var scale: CGFloat = 0
    private var colorSpace: CGColorSpace?

    /// `view` drawn by `draw` into the bitmap, at the scale and in the
    /// colour space of its window; nil when no bitmap can be made.
    func image(of view: NSView, draw: (NSRect) -> Void) -> CGImage? {
        let bounds = view.bounds
        guard bounds.width >= 1, bounds.height >= 1 else { return nil }
        let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let space = view.window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)
        if context == nil || bounds.size != size || scale != self.scale || space != colorSpace {
            guard let space, let made = CGContext(
                data: nil, width: Int((bounds.width * scale).rounded(.up)), height: Int((bounds.height * scale).rounded(.up)),
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            made.scaleBy(x: scale, y: scale)
            made.translateBy(x: -bounds.minX, y: -bounds.minY)
            context = made
            size = bounds.size
            self.scale = scale
            colorSpace = space
        }
        guard let context else { return nil }
        context.saveGState()
        context.clear(bounds)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: view.isFlipped)
        draw(bounds)
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
        return context.makeImage()
    }
}
