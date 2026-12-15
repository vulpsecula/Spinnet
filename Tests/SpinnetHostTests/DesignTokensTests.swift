import AppKit
import XCTest
@testable import SpinnetHost

/// DESIGN.md's front matter and `HostStyle.Settings` state the same tokens; a
/// difference between them is a bug in one, so change both together.
final class DesignTokensTests: XCTestCase {
    func testRadiiMatchDesign() throws {
        let radius = try points(try map(at: ["rounded"]))
        XCTAssertEqual(radius, ["xs": HostStyle.Settings.Radius.xs, "sm": HostStyle.Settings.Radius.sm,
                                "md": HostStyle.Settings.Radius.md, "lg": HostStyle.Settings.Radius.lg,
                                "xl": HostStyle.Settings.Radius.xl, "x2l": HostStyle.Settings.Radius.x2l,
                                "x3l": HostStyle.Settings.Radius.x3l])
    }

    func testHostSurfacesReuseTheDesignRadiiAndControls() throws {
        let radii = try points(try map(at: ["rounded"]))
        XCTAssertEqual(HostStyle.Radius.sheet, radii["x2l"])
        XCTAssertEqual(HostStyle.Radius.panel, radii["x2l"])
        XCTAssertEqual(HostStyle.Radius.card, radii["md"])
        XCTAssertEqual(HostStyle.Radius.chip, radii["md"])
        XCTAssertEqual(HostStyle.Radius.field, radii["sm"])
        let controls = try points(try map(at: ["spacing", "control"]))
        XCTAssertEqual(HostStyle.buttonHeight, controls["sm"])
        XCTAssertEqual(HostStyle.titleBarButton, controls["sm"])
        XCTAssertEqual(HostStyle.titleBarHeight, controls["lg"])
        let title = try map(at: ["typography", "pageTitle"])
        XCTAssertEqual(HostStyle.TextStyle.sheetTitle.size, try points(title.filter { $0.key == "fontSize" })["fontSize"])
    }

    func testControlHeightsAndSpacingMatchDesign() throws {
        let control = try points(try map(at: ["spacing", "control"]))
        XCTAssertEqual(control, ["xs": HostStyle.Settings.Control.xs, "sm": HostStyle.Settings.Control.sm,
                                 "md": HostStyle.Settings.Control.md, "lg": HostStyle.Settings.Control.lg])
        let space = HostStyle.Settings.Space.self
        let spacing = try points(try map(at: ["spacing"]).filter { $0.key.hasPrefix("s") })
        XCTAssertEqual(spacing, ["s1": space.s1, "s2": space.s2, "s2_5": space.s2_5, "s3": space.s3,
                                 "s4": space.s4, "s5": space.s5, "s6": space.s6, "s8": space.s8])
    }

    func testSettingsWindowMatchesDesign() throws {
        let window = try points(try map(at: ["spacing", "window"]))
        XCTAssertEqual(window["sidebar"], HostStyle.Settings.sidebarWidth)
        XCTAssertEqual(window["header"], HostStyle.Settings.headerHeight)
        XCTAssertEqual(window["column"], HostStyle.Settings.columnWidth)
        XCTAssertEqual(window["sideColumn"], HostStyle.Settings.sideColumnWidth)
        XCTAssertEqual(window["stageInset"], HostStyle.Settings.stageInset)
    }

    func testTypeScaleMatchesDesign() throws {
        let font = HostStyle.Settings.Font.self
        let styles: [String: HostTextStyle] = ["micro": font.micro, "caption": font.caption, "bodySm": font.bodySm,
                                               "body": font.body, "bodyStrong": font.bodyStrong, "cta": font.cta,
                                               "pageTitle": font.pageTitle, "titleSm": font.titleSm]
        let title = try map(at: ["typography", "pageTitle"])
        XCTAssertEqual(try points(title.filter { $0.key == "letterSpacing" })["letterSpacing"],
                       HostStyle.Settings.pageTitleTracking)
        let weights: [String: NSFont.Weight] = ["400": .regular, "500": .medium, "600": .semibold, "700": .bold]
        for (name, style) in styles {
            let entry = try map(at: ["typography", name])
            XCTAssertEqual(try points(entry.filter { $0.key == "fontSize" })["fontSize"], style.size, name)
            XCTAssertEqual(entry["fontWeight"].flatMap { weights[$0] }, style.weight ?? .regular, name)
        }
    }

    func testDisclosureMotionMatchesDesign() throws {
        let disclosure = try map(at: ["motion", "disclosure"])
        let duration = try XCTUnwrap(disclosure["duration"].flatMap { Double($0.replacingOccurrences(of: "ms", with: "")) })
        XCTAssertEqual(HostStyle.Settings.Disclosure.duration, duration / 1000, accuracy: 0.0001)
        let curve = try XCTUnwrap(disclosure["timingFunction"])
        let start = try XCTUnwrap(curve.firstIndex(of: "(")), end = try XCTUnwrap(curve.lastIndex(of: ")"))
        let points = curve[curve.index(after: start)..<end].split(separator: ",")
            .compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }
        XCTAssertEqual(HostStyle.Settings.Disclosure.controlPoints, points)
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

    /// The front matter's lines, without comments (a `#` after white space;
    /// colours such as `"#0A6CF0"` stay).
    private func frontMatter() throws -> [String] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("DESIGN.md"), encoding: .utf8)
        let parts = text.components(separatedBy: "---\n")
        XCTAssertGreaterThanOrEqual(parts.count, 3, "DESIGN.md starts with a front matter block")
        return parts[1].split(separator: "\n").map { line in
            let line = String(line)
            guard let comment = line.range(of: #"(^|\s)#"#, options: .regularExpression) else { return line }
            return String(line[..<comment.lowerBound])
        }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// The flat map at `path`: a block of `key: value` lines indented under
    /// it, or an inline `{ key: value, … }`. Nested entries are left out.
    private func map(at path: [String]) throws -> [String: String] {
        var lines = try frontMatter()[...]
        var indent = -1
        for (depth, key) in path.enumerated() {
            guard let index = lines.firstIndex(where: { line in
                let level = line.prefix { $0 == " " }.count
                return level > indent && line.trimmingCharacters(in: .whitespaces).hasPrefix(key + ":")
            }) else { XCTFail("DESIGN.md has no \(path[...depth].joined(separator: "."))"); return [:] }
            let line = lines[index]
            indent = line.prefix { $0 == " " }.count
            let rest = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)[1]
                .trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix("{") {
                guard depth == path.count - 1 else { XCTFail("\(key) is inline"); return [:] }
                return inline(rest)
            }
            let after = lines[lines.index(after: index)...]
            let end = after.firstIndex { $0.prefix { $0 == " " }.count <= indent } ?? after.endIndex
            lines = after[..<end]
        }
        let level = lines.first.map { $0.prefix { $0 == " " }.count } ?? 0
        var result: [String: String] = [:]
        for line in lines where line.prefix(while: { $0 == " " }).count == level {
            let pair = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, !pair[1].isEmpty, !pair[1].hasPrefix("{") else { continue }
            result[pair[0]] = pair[1]
        }
        return result
    }

    /// `{ a: 1px, b: "x, y" }` as a dictionary.
    private func inline(_ text: String) -> [String: String] {
        var body = text.trimmingCharacters(in: .whitespaces)
        body = String(body.dropFirst().dropLast())
        var result: [String: String] = [:], part = "", quoted = false, depth = 0
        func flush() {
            let pair = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2 { result[pair[0]] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            part = ""
        }
        for character in body {
            if character == "\"" { quoted.toggle() }
            if !quoted, character == "(" { depth += 1 }
            if !quoted, character == ")" { depth -= 1 }
            if character == ",", !quoted, depth == 0 { flush() } else { part.append(character) }
        }
        flush()
        return result
    }

    /// Point values such as `8px` as numbers.
    private func points(_ map: [String: String]) throws -> [String: CGFloat] {
        try map.mapValues { value in
            let number = try XCTUnwrap(Double(value.replacingOccurrences(of: "px", with: "")), "\(value) is not a dimension")
            return CGFloat(number)
        }
    }
}
