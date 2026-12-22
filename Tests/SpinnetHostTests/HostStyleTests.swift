import AppKit
import XCTest
@testable import SpinnetHost

final class HostStyleTests: XCTestCase {
    func testTheSpringsMatchTheFoundations() {
        XCTAssertEqual(HostMotion.raise.response, 0.30)
        XCTAssertEqual(HostMotion.raise.dampingFraction, 0.80)
        XCTAssertEqual(HostMotion.settle.response, 0.22)
        XCTAssertEqual(HostMotion.settle.dampingFraction, 1.0)
        XCTAssertEqual(HostMotion.openClose.response, 0.34)
    }

    func testASettlingSpringReachesItsTargetWithoutOvershoot() throws {
        try XCTSkipIf(HostStyle.reduceMotion, "Reduce Motion replaces springs with a cross-fade")
        var spring = HostSpring(0, motion: .settle)
        spring.target = 1
        var peak: CGFloat = 0
        for _ in 0..<120 { spring.step(1.0 / 120); peak = max(peak, spring.value) }
        XCTAssertTrue(spring.isSettled)
        XCTAssertEqual(spring.value, 1)
        XCTAssertLessThanOrEqual(peak, 1.0001, "A critically damped spring never overshoots")
    }

    func testARaiseOvershootsALittle() throws {
        try XCTSkipIf(HostStyle.reduceMotion, "Reduce Motion replaces springs with a cross-fade")
        var spring = HostSpring(0, motion: .raise)
        spring.target = 1
        var peak: CGFloat = 0
        for _ in 0..<180 { spring.step(1.0 / 120); peak = max(peak, spring.value) }
        XCTAssertGreaterThan(peak, 1.005)
        XCTAssertLessThan(peak, 1.1)
    }

    /// Retargeting mid-flight keeps the velocity, so a reversed motion
    /// slows and turns instead of jumping.
    func testRetargetingKeepsTheValueAndVelocity() throws {
        try XCTSkipIf(HostStyle.reduceMotion, "Reduce Motion replaces springs with a cross-fade")
        var spring = HostSpring(0, motion: .raise)
        spring.target = 1
        for _ in 0..<6 { spring.step(1.0 / 120) }
        let value = spring.value, velocity = spring.velocity
        XCTAssertGreaterThan(velocity, 0)
        spring.target = 0
        XCTAssertEqual(spring.value, value)
        XCTAssertEqual(spring.velocity, velocity)
        spring.step(1.0 / 120)
        XCTAssertGreaterThan(spring.value, value, "It keeps moving outward for a moment before turning back")
    }

    func testEveryGlassHasItsCanvasRadius() {
        XCTAssertEqual(HostGlass.key.cornerRadius, 10)
        XCTAssertEqual(HostGlass.selectedKey.cornerRadius, 16)
        XCTAssertEqual(HostGlass.panel.cornerRadius, 22)
        XCTAssertEqual(HostGlass.sheet.cornerRadius, 22)
        XCTAssertEqual(HostGlass.chip.cornerRadius, 12)
        XCTAssertTrue(HostGlass.key.shadows(dark: false).isEmpty, "Resting keys cast no shadow")
        XCTAssertEqual(HostGlass.selectedKey.shadows(dark: true).count, 2)
    }

    /// The functional icons are glyphs of the bundled Phosphor fonts; a
    /// missing font would draw every one of them as a blank box.
    func testPhosphorFontsLoad() {
        for weight in [PhosphorIcon.Weight.regular, .bold, .fill] {
            let font = PhosphorIcon(codepoint: 0xE272, weight: weight).nsFont(size: 16)
            XCTAssertEqual(font.fontName, weight.rawValue)
            var glyph = CGGlyph(0)
            var character = UniChar(0xE272)
            XCTAssertTrue(CTFontGetGlyphsForCharacters(font, &character, &glyph, 1), "\(weight) has the gear glyph")
        }
    }

    /// Each dot of a three-dot icon weighs the same, and the chevrons of a
    /// pop-up mirror each other, at every size and scale the Host uses.
    func testRepeatedPartsOfAnIconLookAlike() throws {
        for scale in [1, 2] {
            for size in stride(from: CGFloat(11), through: 20, by: 1) {
                for asImage in [false, true] {
                    let id = "\(size) at \(scale)x, image: \(asImage)"
                    let dots = try ink(.dotsThree, size: size, scale: scale, asImage: asImage)
                    let columns = (0..<dots[0].count).map { x in dots.reduce(0) { $0 + $1[x] } }
                    // Small dots' soft edges touch, so split by the dots' distance.
                    let pitch = Int((size * CGFloat(scale) * 272 / 1024).rounded())
                    let first = try XCTUnwrap(columns.firstIndex { $0 > 0 }, id)
                    let runs = (0..<3).map { columns[(first + $0 * pitch)..<(first + ($0 + 1) * pitch)].reduce(0, +) }
                    XCTAssertEqual(runs.reduce(0, +), columns.reduce(0, +), id)
                    XCTAssertLessThanOrEqual((runs.max() ?? 0) - (runs.min() ?? 0), 12, "\(id): \(runs)")

                    let rows = try ink(.caretUpDown, size: size, scale: scale, asImage: asImage).map { $0.reduce(0, +) }
                    let chevrons = rows.split(separator: 0).map(Array.init)
                    XCTAssertEqual(chevrons.count, 2, id)
                    for (up, down) in zip(chevrons.first ?? [], (chevrons.last ?? []).reversed()) {
                        XCTAssertLessThanOrEqual(abs(up - down), 24, "\(id): \(chevrons)")
                    }
                }
            }
        }
    }

    /// The icon's alpha, row by row, drawn in a 24-point square as a view
    /// or as an image.
    private func ink(_ icon: PhosphorIcon, size: CGFloat, scale: Int, asImage: Bool) throws -> [[Int]] {
        let side = 24
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side * scale, pixelsHigh: side * scale, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        if asImage {
            let origin = ((CGFloat(side) - size) / 2).rounded()
            icon.image(size: size, color: .black).draw(in: NSRect(x: origin, y: origin, width: size, height: size))
        } else {
            let view = HostIconView(icon, size: size, color: .black)
            view.frame = NSRect(x: 0, y: 0, width: side, height: side)
            view.draw(view.bounds)
        }
        NSGraphicsContext.current?.flushGraphics()
        let data = try XCTUnwrap(bitmap.bitmapData)
        return (0..<side * scale).map { y in
            (0..<side * scale).map { x in
                let alpha = Int(data[y * bitmap.bytesPerRow + x * 4 + 3])
                return alpha < 3 ? 0 : alpha
            }
        }
    }
}
