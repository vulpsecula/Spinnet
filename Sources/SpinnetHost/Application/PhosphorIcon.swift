import AppKit
import CoreText

/// The Host's functional icons (controls, states, window chrome) in
/// Phosphor, as the Host and Settings boards draw them; Plugin Icons keep
/// SF Symbols, the App's own icon or a package picture. The fonts are
/// @phosphor-icons/web 2.1.2 under the MIT licence (Phosphor-LICENSE.txt).
struct PhosphorIcon: Hashable {
    enum Weight: String { case regular = "Phosphor", bold = "Phosphor-Bold", fill = "Phosphor-Fill" } // Not localized: font names

    let codepoint: UInt32
    var weight: Weight = .regular

    var glyph: String { String(UnicodeScalar(codepoint).map(Character.init) ?? " ") }

    func weight(_ weight: Weight) -> PhosphorIcon { PhosphorIcon(codepoint: codepoint, weight: weight) }

    // Names follow Phosphor's own.
    static let appWindow = PhosphorIcon(codepoint: 0xE5DA)
    static let arrowCircleUp = PhosphorIcon(codepoint: 0xE030, weight: .fill)
    static let arrowSquareOut = PhosphorIcon(codepoint: 0xE5DE)
    static let arrowUUpLeft = PhosphorIcon(codepoint: 0xE08A)
    static let arrowUUpRight = PhosphorIcon(codepoint: 0xE08C)
    static let arrowClockwise = PhosphorIcon(codepoint: 0xE036)
    static let arrowsClockwise = PhosphorIcon(codepoint: 0xE094)
    static let batteryFull = PhosphorIcon(codepoint: 0xE0C0)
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
    static let dotsThreeCircle = PhosphorIcon(codepoint: 0xE200)
    static let dotsSixVertical = PhosphorIcon(codepoint: 0xEAE2)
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
    static let plus = PhosphorIcon(codepoint: 0xE3D4)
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

    /// Registers the three weights for this process once.
    static let registered: Bool = {
        for weight in [Weight.regular, .bold, .fill] {
            let url = Bundle.main.url(forResource: weight.rawValue, withExtension: "ttf") // Not localized: a resource name
                ?? Bundle.module.url(forResource: weight.rawValue, withExtension: "ttf") // Not localized: a resource name
            if let url { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
        return true
    }()

    func nsFont(size: CGFloat) -> NSFont {
        _ = Self.registered
        return NSFont(name: weight.rawValue, size: size) ?? .systemFont(ofSize: size)
    }

    /// Icons made of the same part repeated. As one glyph their parts fall on
    /// different fractions of a pixel, so one dot or chevron looks bolder or
    /// thinner than the next.
    private static let repeated: Set<UInt32> = [caretUpDown, dotsThree, dotsThreeCircle, dotsSixVertical]
        .reduce(into: []) { $0.insert($1.codepoint) }

    /// Draws an icon of repeated parts around `centre`, each part a whole
    /// number of pixels from the middle. False for every other icon, which
    /// the caller draws as text.
    func drawEvenly(at centre: CGPoint, size: CGFloat, color: NSColor, in context: CGContext) -> Bool {
        guard Self.repeated.contains(codepoint), let scalar = UnicodeScalar(codepoint) else { return false }
        let font = nsFont(size: size) as CTFont
        var character = UniChar(truncatingIfNeeded: scalar.value)
        var glyph = CGGlyph()
        guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1),
              let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { return false }
        let toDevice = context.userSpaceToDeviceSpaceTransform
        let scale = max(hypot(toDevice.a, toDevice.b), 0.01)
        // On a pixel edge or a pixel's middle, both sides soften alike.
        var middle = centre.applying(toDevice)
        middle.x = (middle.x * 2).rounded() / 2
        middle.y = (middle.y * 2).rounded() / 2
        middle = middle.applying(toDevice.inverted())
        // The em square runs from the descent to the ascent.
        let em = CGPoint(x: size / 2, y: (CTFontGetAscent(font) - CTFontGetDescent(font)) / 2)
        let path = CGMutablePath()
        for part in Self.parts(of: outline) {
            let box = part.boundingBoxOfPath
            let offset = CGPoint(x: box.midX - em.x, y: box.midY - em.y)
            path.addPath(part, transform: CGAffineTransform(
                translationX: middle.x + (offset.x * scale).rounded() / scale - box.midX,
                y: middle.y + (offset.y * scale).rounded() / scale - box.midY))
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(color.cgColor)
        context.addPath(path)
        context.fillPath()
        return true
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
        let font = nsFont(size: size)
        let text = NSAttributedString(string: glyph, attributes: [.font: font, .foregroundColor: color ?? .black])
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            if let context = NSGraphicsContext.current?.cgContext,
               drawEvenly(at: CGPoint(x: rect.midX, y: rect.midY), size: size, color: color ?? .black, in: context) {
                return true
            }
            let bounds = text.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin])
            text.draw(at: NSPoint(x: (rect.width - bounds.width) / 2, y: (rect.height - bounds.height) / 2))
            return true
        }
        image.isTemplate = color == nil
        return image
    }
}
