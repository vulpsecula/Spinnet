import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

/// AppKit never tells a tracking area that was removed that the pointer left.
/// Views that put a new area in place of the old one, as AppKit had them do at
/// every step of a scroll, kept their hover look. `trackPointer()` adds one for
/// each stay in a window, and this keeps every other way out of the sources.
@MainActor
final class PointerTrackingGuardTests: XCTestCase {
    private static let ownFile = "SpinnetHost/Application/HostUI/HostPointerTracking.swift"
    // A bad pattern is a bug in this file, found by the first run.
    private static let ways = try! NSRegularExpression(
        pattern: #"\bfunc\s+updateTrackingAreas\b|\bNSTrackingArea\s*\(|\b(?:add|remove)Tracking(?:Area|Rect)\b"#)

    private static func violations(in source: String, path: String) -> [String] {
        source.components(separatedBy: .newlines).enumerated().flatMap { index, fullLine -> [String] in
            // Comments may name the calls they explain.
            let line = fullLine.range(of: "//").map { String(fullLine[..<$0.lowerBound]) } ?? fullLine
            return ways.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
                Range(match.range, in: line).map { "\(path):\(index + 1): `\(line[$0])`" }
            }
        }
    }

    func testOnlyTrackPointerAddsTrackingAreas() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var checked = 0
        var found: [String] = []
        var foundInOwnFile: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            checked += 1
            let path = String(file.path.dropFirst(sources.path.count + 1))
            let inFile = Self.violations(in: try String(contentsOf: file, encoding: .utf8), path: "Sources/" + path)
            if path == Self.ownFile { foundInOwnFile += inFile } else { found += inFile }
        }
        XCTAssertGreaterThan(checked, 100, "Too few Swift files were checked under \(sources.path)")
        XCTAssertFalse(foundInOwnFile.isEmpty, "trackPointer() is no longer in Sources/\(Self.ownFile)")
        XCTAssertTrue(found.isEmpty, """
            A tracking area that is removed never tells its view that the pointer left, so the view keeps its hover look. \
            Call trackPointer() from the view's viewDidMoveToWindow() instead (Sources/\(Self.ownFile)):
            \(found.sorted().joined(separator: "\n"))
            """)
    }

    func testGuardReportsEachWayAroundTrackPointer() {
        for sample in ["    override func updateTrackingAreas() {",
                       "let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect], owner: self)",
                       "addTrackingArea(area)",
                       "if let hoverArea { removeTrackingArea(hoverArea) }",
                       "trackingAreas.forEach(removeTrackingArea)",
                       "tag = addTrackingRect(bounds, owner: self, userData: nil, assumeInside: false)",
                       "removeTrackingRect(tag)"] {
            XCTAssertEqual(Self.violations(in: sample, path: "sample").count, 1, sample)
        }
        for sample in ["trackPointer()",
                       "trackPointer(.mouseMoved)",
                       "func trackPointer(_ options: NSTrackingArea.Options = []) {",
                       "// AppKit calls updateTrackingAreas() here; removeTrackingArea(_:) is never called."] {
            XCTAssertEqual(Self.violations(in: sample, path: "sample"), [], sample)
        }
    }

    func testEveryViewThatFollowsThePointerHasOneAreaForEachStayInAWindow() throws {
        let fixture = OpenMenuFixture()
        let openMenu = fixture.panel()
        let toast = SlotRemovalToastView(undo: {})
        let views: [(view: NSView, alsoAsksFor: NSTrackingArea.Options)] = [
            (HostScroller(), []),
            (HostCapsuleButton(title: "Save", action: {}), []),
            (HostCircleButton(icon: .plus, label: "Add", action: {}), []),
            (ClipboardHistoryCopyCellView(), []),
            (LibraryRowCardView(content: PluginLibraryLine([NSView()], spacing: 0, flexible: 0), label: "Card"), []),
            (PluginLibraryToolButton(icon: .plus, label: "Add"), []),
            (RadialMenuView(items: []), .mouseMoved),
            (SettingsPaletteButton(icon: .plus, iconSize: 20, diameter: 36, label: "Add", action: {}), []),
            (try XCTUnwrap(descendant(OpenMenuColumnView.self, in: openMenu)), []),
            (openMenu, .enabledDuringMouseDrag),
            (SettingsNavigationButton(page: .general, onSelect: {}), []),
            (try XCTUnwrap(descendant(NSButton.self, in: toast)), []),
            (AppListRowView(title: "Finder"), .mouseMoved)
        ]
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: [.titled],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        for (view, alsoAsksFor) in views {
            let options = alsoAsksFor.union([.mouseEnteredAndExited, .activeAlways, .inVisibleRect])
            func areas() -> [NSTrackingArea] { view.trackingAreas.filter { $0.owner === view && $0.options == options } }
            let root = try XCTUnwrap(Array(sequence(first: view, next: \.superview)).last)
            content.addSubview(root)
            let first = areas()
            XCTAssertEqual(first.count, 1, "\(type(of: view)) does not track the pointer in a window")
            view.updateTrackingAreas()
            XCTAssertTrue(areas().elementsEqual(first, by: ===), "\(type(of: view)) did not keep its area in the window")
            root.removeFromSuperview()
            content.addSubview(root)
            XCTAssertEqual(areas().count, 1, "\(type(of: view)) is back in the window")
            XCTAssertFalse(areas().elementsEqual(first, by: ===), "\(type(of: view)) came back with the area it left with")
            root.removeFromSuperview()
        }
    }

    private func descendant<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        if let result = view as? View { return result }
        return view.subviews.lazy.compactMap { self.descendant(type, in: $0) }.first
    }
}
