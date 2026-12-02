import AppKit
import XCTest
@testable import SpinnetHost

final class MenuColourToneTests: XCTestCase {
    private let radiansPerDegree = CGFloat.pi / 180

    func testGlyphToneUsesLightAndDarkRoles() {
        XCTAssertEqual(MenuColourTone.glyphTone(dark: false), 40)
        XCTAssertEqual(MenuColourTone.glyphTone(dark: true), 80)
    }

    func testGlyphColourSetsToneAndPreservesHueWithoutAHarmonizationSource() {
        for accent in [srgb(10, 108, 240), srgb(77, 155, 255)] {
            let accentHue = referenceOKLCH(accent).hue
            for tone in [CGFloat(40), 80] {
                let glyph = MenuColourTone.glyphColour(accent: accent, tone: tone, towardsHue: nil)
                assertOpaqueSRGB(glyph)
                XCTAssertEqual(referenceTone(glyph), tone, accuracy: 0.5)
                assertHue(referenceOKLCH(glyph).hue, equals: accentHue, withinDegrees: 2)
            }
        }
    }

    func testGlyphColourHarmonizesByHalfTheShortArcUpToFifteenDegrees() {
        let accent = srgb(10, 108, 240)
        let accentHue = referenceOKLCH(accent).hue
        let rotations: [(source: CGFloat, expected: CGFloat)] = [(10, 5), (120, 15), (-60, -15), (350, -5)]

        for tone in [CGFloat(40), 80] {
            for (source, expected) in rotations {
                let glyph = MenuColourTone.glyphColour(
                    accent: accent,
                    tone: tone,
                    towardsHue: accentHue + source * radiansPerDegree
                )
                assertOpaqueSRGB(glyph)
                XCTAssertEqual(referenceTone(glyph), tone, accuracy: 0.5)
                assertHue(
                    referenceOKLCH(glyph).hue,
                    equals: accentHue + expected * radiansPerDegree,
                    withinDegrees: 1
                )
            }
        }
    }

    func testGlyphColourKeepsChromaWhenItFitsInSRGB() {
        let accent = srgb(100, 125, 150).withAlphaComponent(0.25)
        let glyph = MenuColourTone.glyphColour(accent: accent, tone: 80, towardsHue: nil)

        assertOpaqueSRGB(glyph)
        XCTAssertEqual(referenceOKLCH(glyph).chroma, referenceOKLCH(accent).chroma, accuracy: 0.000001)
    }

    func testGlyphColourReachesTheEndsOfTheToneRange() {
        let accent = srgb(224, 0, 96)
        for tone in [CGFloat(0), 100] {
            let glyph = MenuColourTone.glyphColour(accent: accent, tone: tone, towardsHue: nil)
            assertOpaqueSRGB(glyph)
            XCTAssertEqual(referenceTone(glyph), tone, accuracy: 0.5)
        }
    }

    func testSourceHueFindsIndigoAmongNearWhiteSamples() throws {
        let indigo = srgb(88, 101, 242)
        let samples = Array(repeating: indigo, count: 12) + Array(repeating: srgb(246, 246, 248), count: 24)

        let hue = try XCTUnwrap(MenuColourTone.sourceHue(of: samples))
        assertHue(hue, equals: referenceOKLCH(indigo).hue, withinDegrees: 3)
    }

    func testSourceHueIgnoresNearBlackSamples() {
        let samples = Array(repeating: srgb(13, 0, 14), count: 18) + Array(repeating: srgb(5, 0, 5), count: 18)
        XCTAssertNil(MenuColourTone.sourceHue(of: samples))
    }

    func testSourceHueIgnoresWhiteAndGreySamples() {
        let samples = [srgb(255, 255, 255), srgb(192, 192, 192), srgb(127, 127, 127)]
            .flatMap { Array(repeating: $0, count: 12) }
        XCTAssertNil(MenuColourTone.sourceHue(of: samples))
    }

    func testSourceHueSelectsTheHeaviestHueBin() throws {
        let blue = srgb(62, 99, 221)
        let samples = Array(repeating: blue, count: 20)
            + Array(repeating: srgb(229, 72, 77), count: 10)
            + Array(repeating: srgb(48, 164, 108), count: 6)

        let hue = try XCTUnwrap(MenuColourTone.sourceHue(of: samples))
        assertHue(hue, equals: referenceOKLCH(blue).hue, withinDegrees: 5)
    }

    func testSourceHueUsesSquaredTrustedChromaForTheWinningBinsMean() throws {
        let blue = srgb(42, 110, 185)
        let darkBlue = srgb(15, 22, 100)
        let samples = [blue, darkBlue] + Array(repeating: srgb(150, 128, 132), count: 4)
        let bright = referenceOKLCH(blue)
        let dark = referenceOKLCH(darkBlue)
        let brightWeight = pow(bright.chroma, 2)
        let darkWeight = pow(dark.chroma * (dark.lightness - 0.12) / 0.3, 2)
        let expected = atan2(
            brightWeight * sin(bright.hue) + darkWeight * sin(dark.hue),
            brightWeight * cos(bright.hue) + darkWeight * cos(dark.hue)
        )

        let hue = try XCTUnwrap(MenuColourTone.sourceHue(of: samples))
        assertHue(hue, equals: expected, withinDegrees: 0.1)
    }

    func testSourceHueRequiresEnoughTrustedChromaInOneBin() throws {
        let mutedBlue = srgb(100, 120, 145)
        XCTAssertNil(MenuColourTone.sourceHue(of: [mutedBlue]))

        let hue = try XCTUnwrap(MenuColourTone.sourceHue(of: [mutedBlue, mutedBlue]))
        assertHue(hue, equals: referenceOKLCH(mutedBlue).hue, withinDegrees: 0.1)
    }

    func testDisplayP3ColoursAreConvertedToSRGBBeforeMeasuringHue() throws {
        let accent = NSColor(displayP3Red: 0.24, green: 0.52, blue: 0.78, alpha: 0.4)
        let expectedHue = referenceOKLCH(try XCTUnwrap(accent.usingColorSpace(.sRGB))).hue
        let glyph = MenuColourTone.glyphColour(accent: accent, tone: 40, towardsHue: nil)
        let iconHue = try XCTUnwrap(MenuColourTone.sourceHue(of: [accent]))

        assertOpaqueSRGB(glyph)
        assertHue(referenceOKLCH(glyph).hue, equals: expectedHue, withinDegrees: 2)
        assertHue(iconHue, equals: expectedHue, withinDegrees: 0.1)
    }

    func testUnconvertibleColoursAreTreatedAsBlack() {
        let pattern = NSColor(patternImage: NSImage(size: NSSize(width: 1, height: 1)))
        XCTAssertNil(pattern.usingColorSpace(.sRGB))
        XCTAssertNil(MenuColourTone.sourceHue(of: [pattern]))

        let glyph = MenuColourTone.glyphColour(accent: pattern, tone: 40, towardsHue: nil)
        let blackGlyph = MenuColourTone.glyphColour(accent: srgb(0, 0, 0), tone: 40, towardsHue: nil)
        assertOpaqueSRGB(glyph)
        assertOpaqueSRGB(blackGlyph)
        XCTAssertEqual(glyph, blackGlyph)
    }

    private func srgb(_ red: Int, _ green: Int, _ blue: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }

    private func assertOpaqueSRGB(_ colour: NSColor, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(colour.colorSpace, .sRGB, file: file, line: line)
        XCTAssertEqual(colour.alphaComponent, 1, file: file, line: line)
        for component in [colour.redComponent, colour.greenComponent, colour.blueComponent] {
            XCTAssertTrue((0...1).contains(component), "Out-of-gamut component \(component)", file: file, line: line)
        }
    }

    private func assertHue(
        _ actual: CGFloat, equals expected: CGFloat, withinDegrees tolerance: CGFloat,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let difference = abs(atan2(sin(actual - expected), cos(actual - expected)))
        XCTAssertLessThanOrEqual(difference / radiansPerDegree, tolerance, file: file, line: line)
    }

    private func linearComponents(_ colour: NSColor) -> [CGFloat] {
        [colour.redComponent, colour.greenComponent, colour.blueComponent].map { component in
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
    }

    private func referenceTone(_ colour: NSColor) -> CGFloat {
        let rgb = linearComponents(colour)
        let y = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
        return y > 216.0 / 24_389 ? 116 * cbrt(y) - 16 : y * 24_389 / 27
    }

    private func referenceOKLCH(_ colour: NSColor) -> (lightness: CGFloat, chroma: CGFloat, hue: CGFloat) {
        let rgb = linearComponents(colour)
        let l = cbrt(0.4122214708 * rgb[0] + 0.5363325363 * rgb[1] + 0.0514459929 * rgb[2])
        let m = cbrt(0.2119034982 * rgb[0] + 0.6806995451 * rgb[1] + 0.1073969566 * rgb[2])
        let s = cbrt(0.0883024619 * rgb[0] + 0.2817188376 * rgb[1] + 0.6299787005 * rgb[2])
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        return (lightness, hypot(a, b), atan2(b, a))
    }
}
