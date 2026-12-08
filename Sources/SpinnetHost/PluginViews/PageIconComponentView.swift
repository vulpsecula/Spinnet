import AppKit
import SpinnetCore

final class PageIconComponentView: PageLayoutView {
    private let image = PageIconImageView()
    private var icon: PluginPageIcon?
    private var symbolSize = NSSize.zero
    private var ink = NSRect.zero
    private let appArtwork = NSAccessibilityElement()

    override init() {
        super.init()
        addSubview(image)
        setAccessibilityChildren([])
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private var side: CGFloat { CGFloat(icon?.size ?? 0) }

    func update(_ icon: PluginPageIcon) {
        guard self.icon != icon else { return }
        self.icon = icon
        let configuration = NSImage.SymbolConfiguration(pointSize: side, weight: .regular)
        image.show(icon.source, side: side, tint: icon.style?.color?.nsColor ?? .secondaryLabelColor,
                   symbolConfiguration: configuration)
        let symbol = image.image?.withSymbolConfiguration(configuration)
        symbolSize = symbol?.size ?? .zero
        setAccessibilityElement(icon.label != nil)
        setAccessibilityLabel(icon.label)
        switch icon.source {
        case .symbol:
            ink = symbol.map(Self.drawingBounds) ?? .zero
            image.imageScaling = .scaleAxesIndependently
            setAccessibilityRole(icon.label == nil ? nil : .image)
            setAccessibilityChildren([])
        case .app:
            image.imageScaling = .scaleProportionallyDown
            setAccessibilityRole(icon.label == nil ? nil : .unknown)
            appArtwork.setAccessibilityRole(.image)
            appArtwork.setAccessibilityParent(self)
        }
        invalidatePageLayout()
    }

    private var appAccessibilityBounds: NSRect {
        // The representable's accessibility element spans the fallback
        // symbol's fitted width and the height of the component.
        guard image.image?.isTemplate == true else { return bounds }
        return NSRect(x: min(bounds.minX, image.frame.minX), y: 0,
                      width: max(bounds.width, image.frame.width), height: bounds.height)
    }

    override func accessibilityFrame() -> NSRect {
        let rect: NSRect
        if case .app? = icon?.source { rect = appAccessibilityBounds } else { rect = bounds }
        return window.map { $0.convertToScreen(convert(rect, to: nil)) } ?? .zero
    }

    override func accessibilityChildren() -> [Any]? {
        guard icon?.label != nil, case .app? = icon?.source, let artwork = image.image else { return [] }
        appArtwork.setAccessibilityLabel(artwork.accessibilityDescription)
        let frame = appAccessibilityBounds.insetBy(dx: -1, dy: -1)
        appArtwork.setAccessibilityFrame(window.map { $0.convertToScreen(convert(frame, to: nil)) } ?? .zero)
        return [appArtwork]
    }

    override func size(forWidth width: CGFloat) -> NSSize { .init(width: side, height: side) }

    override func layout() {
        super.layout()
        switch icon?.source {
        case .symbol where !ink.isEmpty:
            let scale = min(bounds.width / ink.width, bounds.height / ink.height)
            let size = NSSize(width: symbolSize.width * scale, height: symbolSize.height * scale)
            let x = bounds.midX - ink.midX * scale
            let y = bounds.midY - ink.midY * scale
            // The symbol's transparent inset is scaled along with its glyph.
            image.frame = NSRect(origin: .init(x: x, y: y), size: size)
        case .app where image.image?.isTemplate == true:
            // SwiftUI sizes the representable to the image view's alignment
            // rectangle, centres that, and snaps the view's frame to pixels
            // in AppKit's bottom-up coordinates, half a pixel rounding up.
            let insets = image.alignmentRectInsets
            let content = image.intrinsicContentSize
            let size = NSSize(width: content.width + insets.left + insets.right,
                              height: content.height + insets.top + insets.bottom)
            let snap = { (value: CGFloat) in (value * self.pixelScale + 0.5).rounded(.down) / self.pixelScale }
            let x = snap((bounds.width - content.width) / 2 - insets.left)
            let bottom = snap((bounds.height - content.height) / 2 - insets.bottom)
            image.frame = NSRect(x: x, y: bounds.height - bottom - size.height, width: size.width, height: size.height)
        default:
            image.frame = bounds
        }
    }

    /// A resizable SwiftUI symbol fits the shape itself, excluding the
    /// transparent padding around the AppKit template image.
    private static func drawingBounds(_ symbol: NSImage) -> NSRect {
        let scale: CGFloat = 4
        let width = Int((symbol.size.width * scale).rounded(.up))
        let height = Int((symbol.size.height * scale).rounded(.up))
        guard width > 0, height > 0 else { return .zero }
        let bytesPerRow = width * 4
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return .zero }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        symbol.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()

        var left = width, top = height, right = 0, bottom = 0
        for y in 0..<height {
            for x in 0..<width where data[y * bytesPerRow + x * 4 + 3] > 127 {
                left = min(left, x)
                right = max(right, x + 1)
                top = min(top, y)
                bottom = max(bottom, y + 1)
            }
        }
        guard right > left, bottom > top else { return .zero }
        return NSRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale,
                      width: CGFloat(right - left) / scale, height: CGFloat(bottom - top) / scale)
    }
}
