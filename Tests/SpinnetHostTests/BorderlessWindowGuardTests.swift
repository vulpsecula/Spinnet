import XCTest

/// A borderless window that its content fills has shown a black frame, a square
/// shadow or shaded square corners each time one was added. This keeps the list
/// of them closed, so that a new one is made the way that avoids all three.
final class BorderlessWindowGuardTests: XCTestCase {
    private static let borderless: Set<String> = [
        "SpinnetHost/Application/HostUI/HostWindowShadow.swift",
        "SpinnetHost/Application/UIPreviewRenderer.swift",
        "SpinnetHost/Menu/MenuPresentationController.swift",
        "SpinnetHost/Services/CapturedWindowPicture.swift",
        "SpinnetHost/Settings/AppList/AppListPresenter.swift",
        "SpinnetWindowing/HostWindows.swift"
    ]
    /// Stands in for another App's window, whose shadow is the system's.
    private static let systemShadow: Set<String> = ["SpinnetHost/Services/CapturedWindowPicture.swift"]

    private static let borderlessStyle = try! NSRegularExpression(pattern: #"(?<!\bself)\.borderless\b"#)
    private static let shadowOn = try! NSRegularExpression(pattern: #"\bhasShadow\s*=(?!=)(?!\s*false\b)"#)

    private static func lines(in source: String, matching pattern: NSRegularExpression) -> [Int] {
        source.components(separatedBy: .newlines).enumerated().compactMap { index, fullLine in
            let line = fullLine.range(of: "//").map { String(fullLine[..<$0.lowerBound]) } ?? fullLine
            return pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) == nil ? nil : index + 1
        }
    }

    func testBorderlessWindowsAreRoundAllTheWayOut() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var checked = 0
        var withBorderless: Set<String> = []
        var found: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            checked += 1
            let path = String(file.path.dropFirst(sources.path.count + 1))
            let source = try String(contentsOf: file, encoding: .utf8)
            let styles = Self.lines(in: source, matching: Self.borderlessStyle)
            if !styles.isEmpty { withBorderless.insert(path) }
            if !Self.borderless.contains(path) { found += styles.map { "Sources/\(path):\($0): borderless window" } }
            if !Self.systemShadow.contains(path) {
                found += Self.lines(in: source, matching: Self.shadowOn).map { "Sources/\(path):\($0): system shadow" }
            }
        }
        XCTAssertGreaterThan(checked, 100, "Too few Swift files were checked under \(sources.path)")
        XCTAssertEqual(Self.borderless.subtracting(withBorderless), [], "No longer borderless: take them off the list")
        XCTAssertTrue(found.isEmpty, """
            The system's shadow draws a black line around a borderless window, and glass shades the window's square corners. \
            Clip the content view to the corner radius, set hasShadow = false and cast the shadow with HostWindowShadow, \
            as AppListPanel does. Look at it on a real screen in Light and Dark, then add the file to this test's list \
            (DESIGN.md, Elevation & Depth):
            \(found.sorted().joined(separator: "\n"))
            """)
    }

    func testGuardReportsBorderlessWindowsAndSystemShadows() {
        for sample in ["styleMask: [.borderless, .nonactivatingPanel],", "styleMask: .borderless, backing: .buffered"] {
            XCTAssertEqual(Self.lines(in: sample, matching: Self.borderlessStyle), [1], sample)
        }
        for sample in ["PluginSheetButton(\"\", borderless: true)", "// .borderless", "self.borderless = borderless", "styleMask: [.titled]"] {
            XCTAssertEqual(Self.lines(in: sample, matching: Self.borderlessStyle), [], sample)
        }
        for sample in ["hasShadow = true", "panel.hasShadow = takesClicks"] {
            XCTAssertEqual(Self.lines(in: sample, matching: Self.shadowOn), [1], sample)
        }
        for sample in ["panel.hasShadow = false", "if panel.hasShadow != takesClicks {", "if panel.hasShadow == true {"] {
            XCTAssertEqual(Self.lines(in: sample, matching: Self.shadowOn), [], sample)
        }
    }
}
