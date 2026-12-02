import AppKit

/// Material-style colour roles for the Menu's single-colour glyphs.
enum MenuColourTone {
    /// The glyph's CIELAB tone is 40 on a Light Menu and 80 on a Dark Menu.
    static func glyphTone(dark: Bool) -> CGFloat {
        dark ? 80 : 40
    }

    /// Turns the accent's OKLCH hue halfway along the short arc to the source, up to 15°.
    /// A nil source hue leaves the hue unchanged.
    /// Sets the CIELAB tone and keeps as much chroma as fits in opaque sRGB.
    static func glyphColour(accent: NSColor, tone: CGFloat, towardsHue sourceHue: CGFloat?) -> NSColor {
        let accent = oklch(of: accent)
        let hue = sourceHue.map { harmonizedHue(accent.hue, towards: $0) } ?? accent.hue
        let rgb = toneMappedRGB(tone: tone, chroma: accent.chroma, hue: hue)
        return NSColor(
            srgbRed: encodeSRGB(rgb.red),
            green: encodeSRGB(rgb.green),
            blue: encodeSRGB(rgb.blue),
            alpha: 1
        )
    }

    /// Returns the dominant OKLCH hue in radians, or nil for colourless icon samples.
    static func sourceHue(of samples: [NSColor]) -> CGFloat? {
        var bins = Array(repeating: HueBin(), count: 12)
        let fullTurn = 2 * CGFloat.pi
        let binWidth = fullTurn / CGFloat(bins.count)

        for sample in samples {
            let colour = oklch(of: sample)
            let trustedChroma = colour.chroma * clampToUnit((colour.lightness - 0.12) / 0.3)
            guard trustedChroma >= 0.02 else { continue }

            let hue = colour.hue < 0 ? colour.hue + fullTurn : colour.hue
            let index = Int(hue / binWidth) % bins.count
            let directionWeight = trustedChroma * trustedChroma
            bins[index].weight += trustedChroma
            bins[index].x += directionWeight * cos(hue)
            bins[index].y += directionWeight * sin(hue)
        }

        guard let winner = bins.max(by: { $0.weight < $1.weight }), winner.weight >= 0.08 else {
            return nil
        }
        return atan2(winner.y, winner.x)
    }

    private struct HueBin {
        var weight: CGFloat = 0
        var x: CGFloat = 0
        var y: CGFloat = 0
    }

    private typealias LinearRGB = (red: CGFloat, green: CGFloat, blue: CGFloat)
    private typealias OKLCH = (lightness: CGFloat, chroma: CGFloat, hue: CGFloat)

    private static func decodeSRGB(_ component: CGFloat) -> CGFloat {
        component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }

    private static func encodeSRGB(_ component: CGFloat) -> CGFloat {
        component <= 0.0031308 ? 12.92 * component : 1.055 * pow(component, 1 / 2.4) - 0.055
    }

    private static func oklch(of colour: NSColor) -> OKLCH {
        guard let srgb = colour.usingColorSpace(.sRGB) else { return (0, 0, 0) }
        let r = decodeSRGB(srgb.redComponent)
        let g = decodeSRGB(srgb.greenComponent)
        let b = decodeSRGB(srgb.blueComponent)

        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let opponentB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return (lightness, hypot(a, opponentB), atan2(opponentB, a))
    }

    private static func linearRGB(lightness: CGFloat, a: CGFloat, b: CGFloat) -> LinearRGB {
        let lRoot = lightness + 0.3963377774 * a + 0.2158037573 * b
        let mRoot = lightness - 0.1055613458 * a - 0.0638541728 * b
        let sRoot = lightness - 0.0894841775 * a - 1.2914855480 * b
        let l = lRoot * lRoot * lRoot
        let m = mRoot * mRoot * mRoot
        let s = sRoot * sRoot * sRoot
        return (
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        )
    }

    private static func labTone(of rgb: LinearRGB) -> CGFloat {
        let luminance = 0.2126 * rgb.red + 0.7152 * rgb.green + 0.0722 * rgb.blue
        return luminance > 216.0 / 24_389 ? 116 * cbrt(luminance) - 16 : luminance * 24_389 / 27
    }

    private static func clampToUnit(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }

    private static func gamutMappedRGB(lightness: CGFloat, chroma: CGFloat, hue: CGFloat) -> LinearRGB {
        let x = cos(hue)
        let y = sin(hue)
        var chroma = chroma
        var rgb = linearRGB(lightness: lightness, a: chroma * x, b: chroma * y)
        for _ in 0..<60 {
            if min(rgb.red, rgb.green, rgb.blue) >= -0.001,
               max(rgb.red, rgb.green, rgb.blue) <= 1.001 {
                break
            }
            chroma *= 0.94
            rgb = linearRGB(lightness: lightness, a: chroma * x, b: chroma * y)
        }
        return (clampToUnit(rgb.red), clampToUnit(rgb.green), clampToUnit(rgb.blue))
    }

    private static func toneMappedRGB(tone: CGFloat, chroma: CGFloat, hue: CGFloat) -> LinearRGB {
        var lower: CGFloat = 0
        var upper: CGFloat = 1
        var closest: LinearRGB = tone < 50 ? (0, 0, 0) : (1, 1, 1)
        var closestError = min(abs(tone), abs(100 - tone))

        for _ in 0..<30 {
            let lightness = (lower + upper) / 2
            let rgb = gamutMappedRGB(lightness: lightness, chroma: chroma, hue: hue)
            let difference = labTone(of: rgb) - tone
            let error = abs(difference)
            if error <= 0.5 { return rgb }
            if error < closestError {
                closest = rgb
                closestError = error
            }
            if difference < 0 {
                lower = lightness
            } else {
                upper = lightness
            }
        }
        return closest
    }

    private static func harmonizedHue(_ hue: CGFloat, towards sourceHue: CGFloat) -> CGFloat {
        let difference = sourceHue - hue
        let shortArc = atan2(sin(difference), cos(difference))
        let rotation = min(abs(shortArc) / 2, .pi / 12)
        return hue + (shortArc < 0 ? -rotation : rotation)
    }
}
