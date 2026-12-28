import Foundation
import XCTest

/// These tests pin the budgets Spinnet publishes to Plugin authors against the
/// documents that promise them. Every expected value below is a literal copied
/// from the cited document, never a reference to the constant under test, so
/// editing a budget fails here until the document is updated to match.
///
/// A failure is not a bug report. It means a published contract moved, and the
/// fix is to update the document and this expectation together.
///
/// The pages under `PluginAPI/` are committed, so each quote from them is also
/// checked against the page itself. The ADRs in the git-ignored `docs/` are
/// cited only.
public func XCTAssertPublished(_ quote: String, in page: String, file: StaticString = #filePath, line: UInt = #line) {
    let url = TestRepository.root
        .appendingPathComponent("PluginAPI").appendingPathComponent(page)
    func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
        return XCTFail("PluginAPI/\(page) cannot be read", file: file, line: line)
    }
    XCTAssertTrue(normalized(text).contains(normalized(quote)),
                  "PluginAPI/\(page) no longer says: \(quote)", file: file, line: line)
}
