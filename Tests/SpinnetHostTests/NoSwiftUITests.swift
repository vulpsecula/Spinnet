import Foundation
import XCTest

final class NoSwiftUITests: XCTestCase {
    func testSourcesDoNotUseSwiftUI() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let forbidden = try NSRegularExpression(
            pattern: #"\b(?:import[ \t]+SwiftUI|NSHostingView|NSHostingController|NSViewRepresentable|NSViewControllerRepresentable|PreviewProvider)\b"#
        )
        var checkedFiles = 0
        var violations: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            checkedFiles += 1
            let source = try String(contentsOf: file, encoding: .utf8)
            let path = String(file.path.dropFirst(sources.path.count + 1))
            for (index, line) in source.components(separatedBy: .newlines).enumerated() {
                guard let match = forbidden.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let range = Range(match.range, in: line) else { continue }
                violations.append("Sources/\(path):\(index + 1): \(line[range])")
            }
        }
        XCTAssertGreaterThan(checkedFiles, 0, "No Swift files were checked under \(sources.path)")
        XCTAssertTrue(violations.isEmpty, violations.sorted().joined(separator: "\n"))
    }
}
