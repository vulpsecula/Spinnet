import AppKit
import XCTest
@testable import SpinnetHost

/// DESIGN.md's front matter and `HostStyle.Settings` state the same tokens; a
/// difference between them is a bug in one, so change both together.
final class DesignTokensTests: XCTestCase {
    func testRadiiMatchDesign() throws {
        let radius = try numbers(in: "radius")
        XCTAssertEqual(radius, ["xs": HostStyle.Settings.Radius.xs, "sm": HostStyle.Settings.Radius.sm,
                                "md": HostStyle.Settings.Radius.md, "lg": HostStyle.Settings.Radius.lg,
                                "xl": HostStyle.Settings.Radius.xl, "x2l": HostStyle.Settings.Radius.x2l,
                                "x3l": HostStyle.Settings.Radius.x3l])
    }

    func testControlHeightsAndSpacingMatchDesign() throws {
        XCTAssertEqual(try list(in: "controlHeight"), [HostStyle.Settings.Control.xs, HostStyle.Settings.Control.sm,
                                                      HostStyle.Settings.Control.md, HostStyle.Settings.Control.lg])
        let space = HostStyle.Settings.Space.self
        XCTAssertEqual(try list(in: "space"), [space.s1, space.s2, space.s2_5, space.s3, space.s4, space.s5, space.s6, space.s8])
    }

    func testSettingsWindowMatchesDesign() throws {
        let window = try numbers(in: "settingsWindow")
        XCTAssertEqual(window["sidebar"], HostStyle.Settings.sidebarWidth)
        XCTAssertEqual(window["header"], HostStyle.Settings.headerHeight)
        XCTAssertEqual(window["column"], HostStyle.Settings.columnWidth)
        XCTAssertEqual(window["sideColumn"], HostStyle.Settings.sideColumnWidth)
        XCTAssertEqual(window["stageInset"], HostStyle.Settings.stageInset)
    }

    func testTypeScaleMatchesDesign() throws {
        let font = HostStyle.Settings.Font.self
        let styles: [String: HostTextStyle] = ["micro": font.micro, "caption": font.caption, "bodySm": font.bodySm,
                                               "body": font.body, "cta": font.cta, "pageTitle": font.pageTitle,
                                               "titleSm": font.titleSm]
        for (name, style) in styles {
            let line = try XCTUnwrap(frontMatter().first { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\(name):") },
                                     "DESIGN.md has no type entry \(name)")
            let size = line.split(separator: ":")[1].split(separator: " ").first.flatMap { Double($0) }
            XCTAssertEqual(size.map { CGFloat($0) }, style.size, name)
        }
    }

    func testDisclosureMotionMatchesDesign() throws {
        let line = try XCTUnwrap(frontMatter().first { $0.trimmingCharacters(in: .whitespaces).hasPrefix("disclosure:") })
        let start = try XCTUnwrap(line.firstIndex(of: "("))
        let end = try XCTUnwrap(line.firstIndex(of: ")"))
        let points = line[line.index(after: start)..<end].split(separator: ",").compactMap {
            Float($0.trimmingCharacters(in: .whitespaces))
        }
        let duration = Double(line[line.index(after: end)...].trimmingCharacters(in: CharacterSet(charactersIn: " s")))
        XCTAssertEqual(HostStyle.Settings.Disclosure.controlPoints, points)
        XCTAssertEqual(HostStyle.Settings.Disclosure.duration, duration)
    }

    /// Spinnet's mark is the Status Item's own drawing wherever it appears.
    func testTheMenuPageShowsTheStatusItemDrawing() throws {
        XCTAssertNotNil(SpinnetMark.templateImage(side: 17), "StatusItemTemplate.pdf is in the bundle")
        func icons(_ page: SettingsPage) -> [HostIconView] {
            let button = SettingsNavigationButton(page: page) {}
            func walk(_ view: NSView) -> [HostIconView] { (view as? HostIconView).map { [$0] } ?? view.subviews.flatMap(walk) }
            return walk(button)
        }
        XCTAssertEqual(icons(.menu).compactMap(\.templateImage).count, 1)
        XCTAssertTrue(icons(.general).allSatisfy { $0.templateImage == nil })
    }

    // MARK: - DESIGN.md

    private func frontMatter() throws -> [String] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("DESIGN.md"), encoding: .utf8)
        let parts = text.components(separatedBy: "---\n")
        XCTAssertGreaterThanOrEqual(parts.count, 3, "DESIGN.md starts with a front matter block")
        return parts[1].split(separator: "\n").map { line in
            String(line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
        }
    }

    /// `key: { a: 1, b: 2 }` as a dictionary.
    private func numbers(in key: String) throws -> [String: CGFloat] {
        let body = try braced(key, open: "{", close: "}")
        var result: [String: CGFloat] = [:]
        for pair in body.split(separator: ",") {
            let parts = pair.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, let value = Double(parts[1]) else { continue }
            result[parts[0]] = CGFloat(value)
        }
        return result
    }

    /// `key: [1, 2, 3]` as a list.
    private func list(in key: String) throws -> [CGFloat] {
        try braced(key, open: "[", close: "]").split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)).map { CGFloat($0) } }
    }

    private func braced(_ key: String, open: Character, close: Character) throws -> Substring {
        let line = try XCTUnwrap(frontMatter().first { $0.hasPrefix("\(key):") }, "DESIGN.md has no \(key)")
        let start = try XCTUnwrap(line.firstIndex(of: open)), end = try XCTUnwrap(line.lastIndex(of: close))
        return line[line.index(after: start)..<end]
    }
}
