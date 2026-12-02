import AppKit
import XCTest
@testable import SpinnetHost

final class HostTextStyleTests: XCTestCase {
    func testScaledSystemAndMonospacedFontsKeepTheirWeight() {
        let proportional = HostTextStyle(size: 12, weight: .semibold)
        XCTAssertEqual(proportional.nsFont(scale: 1.25), .systemFont(ofSize: 15, weight: .semibold))

        let mono = HostTextStyle(size: 12, weight: .medium, design: .monospaced)
        XCTAssertEqual(mono.nsFont(scale: 1.5), .monospacedSystemFont(ofSize: 18, weight: .medium))
    }

    func testMonospacedDigitsKeepEqualWidthsInAProportionalFont() {
        let style = HostTextStyle(size: 13, weight: .medium, monospacedDigit: true)
        let font = style.nsFont(scale: 1.5)
        XCTAssertEqual(font, .monospacedDigitSystemFont(ofSize: 19.5, weight: .medium))
        XCTAssertEqual(width("111", font), width("888", font), accuracy: 0.001)
        XCTAssertNotEqual(width("iii", font), width("www", font))
    }

    private func width(_ text: String, _ font: NSFont) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width
    }
}
