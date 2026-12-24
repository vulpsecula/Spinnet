import AppKit
import CoreText
import os

/// The Host's functional icons (controls, states, window chrome) in
/// Phosphor, as the Host and Settings boards draw them; Plugin Icons keep
/// SF Symbols, the App's own icon or a package picture. The fonts are
/// @phosphor-icons/web 2.1.2 under the MIT licence (Phosphor-LICENSE.txt).
struct PhosphorIcon: Hashable {
    enum Weight: String { case regular = "Phosphor", bold = "Phosphor-Bold", fill = "Phosphor-Fill" } // Not localized: font names

    let codepoint: UInt32
    var weight: Weight = .regular

    func weight(_ weight: Weight) -> PhosphorIcon { PhosphorIcon(codepoint: codepoint, weight: weight) }

    // Names follow Phosphor's own.
    static let appWindow = PhosphorIcon(codepoint: 0xE5DA)
    static let arrowCircleUp = PhosphorIcon(codepoint: 0xE030, weight: .fill)
    static let arrowSquareOut = PhosphorIcon(codepoint: 0xE5DE)
    static let arrowUUpLeft = PhosphorIcon(codepoint: 0xE08A)
    static let arrowUUpRight = PhosphorIcon(codepoint: 0xE08C)
    static let arrowCounterClockwise = PhosphorIcon(codepoint: 0xE038)
    static let arrowClockwise = PhosphorIcon(codepoint: 0xE036)
    static let arrowsClockwise = PhosphorIcon(codepoint: 0xE094)
    static let batteryFull = PhosphorIcon(codepoint: 0xE0C0)
    static let broom = PhosphorIcon(codepoint: 0xEC54)
    static let caretDown = PhosphorIcon(codepoint: 0xE136, weight: .bold)
    static let caretLeft = PhosphorIcon(codepoint: 0xE138, weight: .bold)
    static let caretRight = PhosphorIcon(codepoint: 0xE13A, weight: .bold)
    static let caretUp = PhosphorIcon(codepoint: 0xE13C, weight: .bold)
    static let caretUpDown = PhosphorIcon(codepoint: 0xE140)
    static let chartDonut = PhosphorIcon(codepoint: 0xEAA6)
    static let check = PhosphorIcon(codepoint: 0xE182, weight: .bold)
    static let checkCircle = PhosphorIcon(codepoint: 0xE184, weight: .fill)
    static let circle = PhosphorIcon(codepoint: 0xE18A)
    static let circleDashed = PhosphorIcon(codepoint: 0xEB44)
    static let clock = PhosphorIcon(codepoint: 0xE19A)
    static let clockCounterClockwise = PhosphorIcon(codepoint: 0xE1A0)
    static let dotsThreeCircle = PhosphorIcon(codepoint: 0xE200)
    static let dotsSixVertical = PhosphorIcon(codepoint: 0xEAE2)
    static let eraser = PhosphorIcon(codepoint: 0xE21E)
    static let eye = PhosphorIcon(codepoint: 0xE220)
    static let filePlus = PhosphorIcon(codepoint: 0xE236)
    static let gearFine = PhosphorIcon(codepoint: 0xE87C)
    static let gearSix = PhosphorIcon(codepoint: 0xE272)
    static let githubLogo = PhosphorIcon(codepoint: 0xE576)
    static let handPalm = PhosphorIcon(codepoint: 0xE57E)
    static let info = PhosphorIcon(codepoint: 0xE2CE)
    static let keyboard = PhosphorIcon(codepoint: 0xE2D8)
    static let magnifyingGlass = PhosphorIcon(codepoint: 0xE30C)
    static let minus = PhosphorIcon(codepoint: 0xE32A)
    static let mouse = PhosphorIcon(codepoint: 0xE33A)
    static let paintBrush = PhosphorIcon(codepoint: 0xE6F0)
    static let pencilSimple = PhosphorIcon(codepoint: 0xE3B4)
    static let plus = PhosphorIcon(codepoint: 0xE3D4)
    static let power = PhosphorIcon(codepoint: 0xE3DA)
    static let pushPin = PhosphorIcon(codepoint: 0xE3E2)
    static let puzzlePiece = PhosphorIcon(codepoint: 0xE596)
    static let shieldCheck = PhosphorIcon(codepoint: 0xE40C)
    static let scan = PhosphorIcon(codepoint: 0xEBB6)
    static let slidersHorizontal = PhosphorIcon(codepoint: 0xE434)
    static let trash = PhosphorIcon(codepoint: 0xE4A6)
    static let warning = PhosphorIcon(codepoint: 0xE4E0)
    static let wifiHigh = PhosphorIcon(codepoint: 0xE4EA)
    static let musicNotes = PhosphorIcon(codepoint: 0xE340)
    static let squaresFour = PhosphorIcon(codepoint: 0xE464)
    static let textAa = PhosphorIcon(codepoint: 0xE6EE)
    static let sparkle = PhosphorIcon(codepoint: 0xE6A2)
    static let sparkleFill = PhosphorIcon(codepoint: 0xE6A2, weight: .fill)
    static let arrowRight = PhosphorIcon(codepoint: 0xE06C, weight: .bold)
    static let downloadSimple = PhosphorIcon(codepoint: 0xE20C)
    static let dotsThree = PhosphorIcon(codepoint: 0xE1FE, weight: .bold)
    static let briefcase = PhosphorIcon(codepoint: 0xE0EE)
    static let storefront = PhosphorIcon(codepoint: 0xE470)
    static let books = PhosphorIcon(codepoint: 0xE758)
    static let sortAscending = PhosphorIcon(codepoint: 0xE444)
    static let listDashes = PhosphorIcon(codepoint: 0xE2F4)
    static let faders = PhosphorIcon(codepoint: 0xE228)
    static let clipboardText = PhosphorIcon(codepoint: 0xE198)
    static let folderSimple = PhosphorIcon(codepoint: 0xE25A)
    static let globe = PhosphorIcon(codepoint: 0xE288)
    static let code = PhosphorIcon(codepoint: 0xE1BC)
    static let cpu = PhosphorIcon(codepoint: 0xE610)
    static let x = PhosphorIcon(codepoint: 0xE4F6)
    static let copy = PhosphorIcon(codepoint: 0xE1CA)
    static let imageBroken = PhosphorIcon(codepoint: 0xE7A8)
    static let arrowsLeftRight = PhosphorIcon(codepoint: 0xE0A0)
    static let warningCircleFill = PhosphorIcon(codepoint: 0xE4E2, weight: .fill)
    static let xCircle = PhosphorIcon(codepoint: 0xE4F8)
    static let lockSimple = PhosphorIcon(codepoint: 0xE308)
    static let folder = PhosphorIcon(codepoint: 0xE24A)
    static let prohibit = PhosphorIcon(codepoint: 0xE3DE)
    static let warningCircle = PhosphorIcon(codepoint: 0xE4E2)
    static let cursorText = PhosphorIcon(codepoint: 0xE7D8)
    static let monitor = PhosphorIcon(codepoint: 0xE32E)
    static let link = PhosphorIcon(codepoint: 0xE2E2)
    static let gauge = PhosphorIcon(codepoint: 0xE628)

    /// Registers the three weights for this process once.
    static let registered: Bool = {
        for weight in [Weight.regular, .bold, .fill] {
            let url = Bundle.main.url(forResource: weight.rawValue, withExtension: "ttf") // Not localized: a resource name
                ?? Bundle.module.url(forResource: weight.rawValue, withExtension: "ttf") // Not localized: a resource name
            if let url { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
        return true
    }()

    /// The icon as its font draws it, nil when the font or the glyph is
    /// missing, and its em square's middle. The font itself stays in here:
    /// an icon set as text has uneven strokes on screen.
    func outline(size: CGFloat) -> (path: CGPath, middle: CGPoint)? {
        _ = Self.registered
        guard let font = NSFont(name: weight.rawValue, size: size) as CTFont?, let scalar = UnicodeScalar(codepoint) else { return nil }
        var character = UniChar(truncatingIfNeeded: scalar.value)
        var glyph = CGGlyph()
        guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1),
              let path = CTFontCreatePathForGlyph(font, glyph, nil), !path.isEmpty else { return nil }
        // The em square runs from the descent to the ascent.
        return (path, CGPoint(x: size / 2, y: (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2))
    }

    /// Icons made of the same part repeated: their parts must fall on the same
    /// fraction of a pixel, or one dot looks bolder than the next.
    private static let repeated: Set<UInt32> = [caretUpDown, dotsThree, dotsThreeCircle, dotsSixVertical]
        .reduce(into: []) { $0.insert($1.codepoint) }

    /// The part of the size every stroke gains, which gives an icon the weight
    /// of the text beside it: macOS thickens text on screen by about as much.
    private static let strokeGain: CGFloat = 0.015

    /// An icon ready to fill, its middle at the origin.
    private struct Shape {
        let path: CGPath
        /// From the middle of the em square to the middle of the shape.
        let offset: CGPoint
    }

    private struct ShapeKey: Hashable {
        let icon: PhosphorIcon
        let size: CGFloat
        let scale: CGFloat
    }

    /// Thickening an outline takes longer than drawing it, so shapes are kept.
    private static let shapes = OSAllocatedUnfairLock<[ShapeKey: Shape]>(initialState: [:])

    private func shape(size: CGFloat, scale: CGFloat) -> Shape? {
        let isRepeated = Self.repeated.contains(codepoint)
        let key = ShapeKey(icon: self, size: size, scale: isRepeated ? scale : 1)
        if let shape = Self.shapes.withLock({ $0[key] }) { return shape }
        guard let (outline, em) = outline(size: size) else { return nil }
        let path = CGMutablePath()
        var offset = CGPoint.zero
        if isRepeated {
            // Each part a whole number of pixels from the middle.
            for part in Self.parts(of: outline) {
                let box = part.boundingBoxOfPath
                path.addPath(part, transform: CGAffineTransform(
                    translationX: ((box.midX - em.x) * scale).rounded() / scale - box.midX,
                    y: ((box.midY - em.y) * scale).rounded() / scale - box.midY))
            }
        } else {
            let box = outline.boundingBoxOfPath
            offset = CGPoint(x: box.midX - em.x, y: box.midY - em.y)
            path.addPath(outline, transform: CGAffineTransform(translationX: -box.midX, y: -box.midY))
        }
        let edge = path.copy(strokingWithWidth: size * Self.strokeGain, lineCap: .round, lineJoin: .round, miterLimit: 1)
        let shape = Shape(path: path.union(edge), offset: offset)
        Self.shapes.withLock {
            if $0.count >= 512 { $0.removeAll() }
            $0[key] = shape
        }
        return shape
    }

    /// Draws the icon around `centre`. The middle of its outline falls on a
    /// pixel's edge or a pixel's middle, so both halves of a symmetric icon
    /// soften alike. Drawn as text, one arrow of a pair would look bolder, and
    /// icons whose outlines run the other way would stay thinner than the rest.
    func draw(at centre: CGPoint, size: CGFloat, color: NSColor, in context: CGContext) {
        let toDevice = context.userSpaceToDeviceSpaceTransform
        let scale = max(hypot(toDevice.a, toDevice.b), 0.01)
        guard let shape = shape(size: size, scale: scale) else { return }
        var middle = CGPoint(x: centre.x + shape.offset.x, y: centre.y + shape.offset.y).applying(toDevice)
        middle.x = (middle.x * 2).rounded() / 2
        middle.y = (middle.y * 2).rounded() / 2
        middle = middle.applying(toDevice.inverted())
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: middle.x, y: middle.y)
        context.setFillColor(color.cgColor)
        context.addPath(shape.path)
        context.fillPath()
    }

    private static func parts(of outline: CGPath) -> [CGPath] {
        var parts: [CGMutablePath] = []
        outline.applyWithBlock { pointer in
            let element = pointer.pointee
            let points = element.points
            switch element.type {
            case .moveToPoint:
                parts.append(CGMutablePath())
                parts.last?.move(to: points[0])
            case .addLineToPoint: parts.last?.addLine(to: points[0])
            case .addQuadCurveToPoint: parts.last?.addQuadCurve(to: points[1], control: points[0])
            case .addCurveToPoint: parts.last?.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .closeSubpath: parts.last?.closeSubpath()
            @unknown default: break
            }
        }
        return parts.filter { !$0.boundingBoxOfPath.isEmpty }
    }

    /// The glyph as an image of `size` points, tinted with `color` (a
    /// template image when `color` is nil), for AppKit views.
    func image(size: CGFloat, color: NSColor? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(at: CGPoint(x: rect.midX, y: rect.midY), size: size, color: color ?? .black, in: context)
            return true
        }
        image.isTemplate = color == nil
        return image
    }
}
