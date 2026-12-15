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
}
