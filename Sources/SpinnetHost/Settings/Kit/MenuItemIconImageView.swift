import AppKit

/// One optical size across the kinds of icon (the Icons-Harmony board): in
/// an icon box, a system symbol's point size is 72% of the box (its ink
/// about 30 of 38), a full-colour tile's body takes 31 of the 38 points and
/// a template (drawn) picture 32, so they weigh the same.
enum MenuIconProportion {
    static let symbol: CGFloat = 0.72
    static let colourPicture: CGFloat = 31 / 38
    static let templatePicture: CGFloat = 32 / 38

    /// The side a template picture takes beside symbols of `pointSize`.
    static func templateSide(besideSymbolsOf pointSize: CGFloat) -> CGFloat {
        pointSize * templatePicture / symbol
    }
}

/// SwiftUI's MenuItemIconImage: the icon's package picture fitted into a
/// `side`-point square (its dark picture in Dark; a template picture
/// tinted with `tint`), or its system symbol at `symbolPointSize`. Hidden
/// from VoiceOver.
final class MenuItemIconImageView: HostView {
    var icon: MenuItemIcon { didSet { if icon != oldValue { updateImage() } } }
    var side: CGFloat { didSet { if side != oldValue { updateImage() } } }
    var symbolPointSize: CGFloat { didSet { if symbolPointSize != oldValue { updateImage() } } }
    var tint: NSColor { didSet { if !tint.isEqual(oldValue) { updateImage() } } }

    private let imageView = NSImageView()
    private var imageSize = NSSize.zero
    private var packagePicture: NSImage?

    init(icon: MenuItemIcon, side: CGFloat, symbolPointSize: CGFloat, tint: NSColor = .labelColor) {
        self.icon = icon
        self.side = side
        self.symbolPointSize = symbolPointSize
        self.tint = tint
        super.init()
        setAccessibilityElement(false)
        setAccessibilityChildren([])
        imageView.setAccessibilityElement(false)
        imageView.imageScaling = .scaleNone
        addSubview(imageView)
        updateImage()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { imageSize }

    override func layout() {
        super.layout()
        imageView.frame = NSRect(x: pixelRounded(bounds.midX - imageSize.width / 2),
                                 y: pixelRounded(bounds.midY - imageSize.height / 2),
                                 width: imageSize.width, height: imageSize.height)
    }

    /// The side a package picture is drawn at: a full-colour picture is its
    /// own tile and fills `side`; a template picture is a drawn glyph and
    /// takes the size of the symbols beside it.
    var pictureSide: CGFloat {
        icon.picture?.isTemplate == true
            ? min(side, MenuIconProportion.templateSide(besideSymbolsOf: symbolPointSize))
            : side
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image = packagePicture, let graphics = NSGraphicsContext.current else { return }
        let scale = pictureSide / max(image.size.width, image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let rect = NSRect(x: pixelRounded(bounds.midX - size.width / 2),
                          y: pixelRounded(bounds.midY - size.height / 2),
                          width: size.width, height: size.height)
        graphics.imageInterpolation = .high
        if icon.picture?.isTemplate == true {
            // Replace the picture's colour while keeping its alpha mask.
            let context = graphics.cgContext
            context.saveGState()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            tint.setFill()
            rect.fill(using: .sourceIn)
            context.endTransparencyLayer()
            context.restoreGState()
        } else {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    override func updateLayerColors() { updateImage() }

    /// The symbol's size follows the pixel grid of the screen it is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateImage()
    }

    private func updateImage() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if let picture = icon.picture,
               let source = PackagePictures.image(at: (effectiveAppearance.isDark ? picture.darkURL : nil) ?? picture.url),
               source.size.width > 0, source.size.height > 0 {
                packagePicture = source
                imageView.image = nil
                imageSize = NSSize(width: side, height: side)
            } else {
                packagePicture = nil
                let configuration = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .regular)
                imageView.image = NSImage(systemSymbolName: icon.drawable.symbolName, accessibilityDescription: nil)?
                    .withSymbolConfiguration(configuration)
                imageView.contentTintColor = tint
                // `NSImage.size` rounds a symbol's width up to whole points;
                // SwiftUI lays it out at its exact width (the alignment
                // width), which a 2x screen keeps at half points.
                let size = imageView.image?.size ?? .zero
                let width = imageView.image.map { $0.alignmentRect.width } ?? 0
                imageSize = NSSize(width: pixelRounded(width, .up), height: pixelRounded(size.height, .up))
            }
        }
        invalidateIntrinsicContentSize()
        needsLayout = true
        needsDisplay = true
    }
}
