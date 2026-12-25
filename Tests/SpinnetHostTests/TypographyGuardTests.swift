import XCTest
@testable import SpinnetHost

/// The system font spaces its letters for each size by itself. Titles that
/// added the design tool's value on top were set twice as tight (typography
/// review, 2026-12-25), so no source sets letter spacing.
final class TypographyGuardTests: XCTestCase {
    /// Kerning there makes room for the inline code's fill.
    private static let exempt = "SpinnetHost/PluginViews/Kit/PluginMarkdownTextView.swift"
    // A bad pattern is a bug in this file, found by the first run.
    private static let spacing = try! NSRegularExpression(pattern: #"(?<![A-Za-z])\.(?:kern|tracking)\b"#)
    private static let size = try! NSRegularExpression(pattern: #"(?:ofSize|HostTextStyle\(size|\blibrary\(.*?\bsize): (\d+(?:\.\d+)?)\b"#)
    /// AppKit's way to ask for a font's own default size.
    private static let systemDefault = "0"
    /// DESIGN.md's type scale; anything else a view needs is computed.
    private static let scale: Set<String> = ["10", "11", "12", "13", "14", "16", "20", systemDefault]

    func testTextUsesTheSystemsLetterSpacingAndTheTypeScale() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var found: [String] = [], sizes = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let path = String(file.path.dropFirst(sources.path.count + 1))
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines).enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                if path != Self.exempt, Self.spacing.firstMatch(in: line, range: range) != nil {
                    found.append("\(path):\(index + 1): sets letter spacing; the system font does that by itself")
                }
                for match in Self.size.matches(in: line, range: range) {
                    sizes += 1
                    let value = String(line[Range(match.range(at: 1), in: line)!])
                    if !Self.scale.contains(value) {
                        found.append("\(path):\(index + 1): \(value) pt is off DESIGN.md's type scale")
                    }
                }
            }
        }
        XCTAssertGreaterThan(sizes, 40, "the pattern no longer finds text sizes")
        XCTAssertEqual(found, [], found.joined(separator: "\n"))
    }
}
