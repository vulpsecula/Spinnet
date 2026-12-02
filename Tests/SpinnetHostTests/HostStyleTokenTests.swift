import AppKit
import XCTest
@testable import SpinnetHost

final class HostStyleTokenTests: XCTestCase {
    /// SwiftUI drew the quiet fill as Color.primary.opacity(_:), which keeps
    /// the label colour's own translucency; the AppKit token must match it.
    @MainActor
    func testQuietFillIsTheLabelColourWithItsAlphaScaled() throws {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            var label: CGColor?
            var fill: CGColor?
            appearance.performAsCurrentDrawingAppearance {
                label = NSColor.labelColor.cgColor
                fill = HostStyle.quietFill(0.07).cgColor
            }
            let resolvedLabel = try XCTUnwrap(label), resolvedFill = try XCTUnwrap(fill)
            XCTAssertEqual(resolvedFill.alpha, resolvedLabel.alpha * 0.07, accuracy: 0.0001, "\(name.rawValue)")
            XCTAssertEqual(resolvedFill.colorSpace?.name, resolvedLabel.colorSpace?.name, "\(name.rawValue)")
            XCTAssertEqual(Array(try XCTUnwrap(resolvedFill.components).dropLast()),
                           Array(try XCTUnwrap(resolvedLabel.components).dropLast()), "\(name.rawValue)")
        }
    }

    func testMotionTimingCoversTheSpringsVisibleTravel() {
        // Critically damped: 1 − e^(−ωt)(1 + ωt) reaches 0.995 at ωt ≈ 7.43.
        let settle = HostMotion.settle
        let omega = 2 * Double.pi / settle.response
        XCTAssertEqual(settle.nearlySettledDuration, 7.43 / omega, accuracy: 0.0001)
        let travelled = 1 - exp(-omega * settle.nearlySettledDuration) * (1 + omega * settle.nearlySettledDuration)
        XCTAssertEqual(travelled, 0.995, accuracy: 0.0005)
        // Under-damped (raise): the envelope has fallen to 0.5% by then.
        let raise = HostMotion.raise
        let zeta = raise.dampingFraction, raiseOmega = 2 * Double.pi / raise.response
        let envelope = exp(-zeta * raiseOmega * raise.nearlySettledDuration) / (1 - zeta * zeta).squareRoot()
        XCTAssertEqual(envelope, 0.005, accuracy: 0.0001)
    }
}
