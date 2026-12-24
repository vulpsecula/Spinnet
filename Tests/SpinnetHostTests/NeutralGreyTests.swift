import AppKit
import XCTest
@testable import SpinnetHost

/// DESIGN.md: beside the stage and the accent, everything is neutral. Text
/// is Label or Secondary and a quiet fill is black in Light, white in Dark.
@MainActor
final class NeutralGreyTests: XCTestCase {
    /// A grey that turns white in Dark is neutral in Light too: the greys
    /// once took a blue tint there (#162450, #5A6070, #2B3040).
    func testGreysThatTurnWhiteInDarkHaveNoTintInLight() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/SpinnetHost")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let pair = try NSRegularExpression(pattern: #"light:\s*0x([0-9A-Fa-f]{6}),\s*dark:\s*0xFFFFFF"#)
        var checked = 0
        var tinted: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in pair.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                let hex = try XCTUnwrap(Range(match.range(at: 1), in: source).flatMap { UInt32(source[$0], radix: 16) })
                checked += 1
                let channels = [hex >> 16 & 0xFF, hex >> 8 & 0xFF, hex & 0xFF]
                if channels.max()! - channels.min()! > 8 {
                    tinted.append("\(file.lastPathComponent): 0x\(String(hex, radix: 16, uppercase: true))")
                }
            }
        }
        XCTAssertGreaterThan(checked, 0, "No greys were checked under \(sources.path)")
        XCTAssertTrue(tinted.isEmpty, "Use HostStyle.Chrome.secondary, HostStyle.Settings.fill or black at an opacity: "
            + tinted.sorted().joined(separator: ", "))
    }

    func testPluginContentTakesTheHostsGreys() {
        XCTAssertEqual(PluginUIStyle.List.secondary, HostStyle.Chrome.secondary)
        XCTAssertEqual(PluginUIStyle.List.accessory, HostStyle.Chrome.secondary)
        for fill in [PluginUIStyle.codeFill, PluginUIStyle.Grid.tile, PluginUIStyle.List.placeholder] {
            XCTAssertEqual(fill, HostStyle.Settings.fill)
        }
    }
}
