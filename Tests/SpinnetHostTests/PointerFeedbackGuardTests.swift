import XCTest

final class PointerFeedbackGuardTests: XCTestCase {
    private static let system = "AppKit draws its states"
    private static let exceptions: [String: String] = [
        "PluginSheetPopUp": system, "PluginSheetCheckBox": system, "PanelPillButton": system,
        "WelcomeGuidePluginCheckBox": system, "SmallModifierCheckBox": system, "PluginViewFormCheckBox": system,
        "PageCheckbox": system, "PluginViewSettingCheckBox": system, "AppearanceMotionSwitch": system, "SheetSwitch": system,
        "GeneralSettingsToggle": system, "TrackingSlider": system,
        "SettingsTriggerPanelButton": "SettingsTriggerStatusBarView installs its cell and feedback",
        "KeyboardShortcutCaptureView": "shows that it records", "MouseButtonCaptureView": "shows that it records",
        "ShortcutCaptureView": "shows that it records", "OpenMenuColumnView": "raises its key under the pointer",
        "OpenMenuPanelView": "keeps clicks from what lies behind it", "SettingsOpenMenuPanelLayer": "closes the panel for a click outside it",
        "MenuSizeSliderView": "holds TrackingSlider",
        "ClipboardHistoryTable": "its rows answer", "PageCellView": "its collection view items install the feedback",
        "PinnedWindowPictureView": "a pinned picture without controls",
        "AppListRowView": "a list row highlighted by the pointer", "HostMenuRow": "a menu row highlighted by the pointer",
        "RadialMenuView": "the Menu highlights its own Slots", "PluginCardPressRecognizer": "the press look of a Plugin card",
        "PageNSCollectionView": "its cells answer",
        "ClipboardHistoryRowIconView": "a picture in a row that answers", "PluginViewTextFieldBoxView": "a click puts the caret in the field"
    ]

    private struct Kind {
        let name: String
        let parent: String
        let body: String
    }

    private static func kinds(in source: String) -> [Kind] {
        let code = source.components(separatedBy: .newlines)
            .map { line in line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line }.joined(separator: "\n")
        let declaration = try! NSRegularExpression(pattern: #"\bclass\s+(\w+)\s*(?::\s*([\w.]+))?[^{]*\{"#)
        return declaration.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let whole = Range(match.range, in: code), let name = Range(match.range(at: 1), in: code) else { return nil }
            var depth = 1
            var end = whole.upperBound
            while depth > 0, end < code.endIndex {
                if code[end] == "{" { depth += 1 } else if code[end] == "}" { depth -= 1 }
                end = code.index(after: end)
            }
            return Kind(name: String(code[name]), parent: Range(match.range(at: 2), in: code).map { String(code[$0]) } ?? "",
                        body: String(code[whole.upperBound..<end]))
        }
    }

    private static func silent(_ kinds: [Kind], except listed: Set<String> = []) -> [String] {
        let byName = Dictionary(kinds.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let buttons: Set = ["NSButton", "NSPopUpButton", "NSControl", "NSSwitch", "NSSlider", "NSSegmentedControl"]
        return kinds.filter { kind in
            let line = Array(sequence(first: kind, next: { byName[$0.parent] }))
            let isControl = line.contains { buttons.contains($0.parent) }
            let takesClicks = isControl
                || kind.body.range(of: #"override func mouse(Down|Up)\("#, options: .regularExpression) != nil
            guard takesClicks else { return false }
            if !isControl, kind.body.contains("override func mouseDragged("),
               kind.body.contains("override func resetCursorRects("), kind.body.contains("addDragCursorRect(") { return false }
            let answers = line.contains { $0.body.contains("answerPointer(") || $0.body.contains("installSettingsCell(") }
            return !answers && !line.dropFirst().contains { listed.contains($0.name) }
        }.map(\.name)
    }

    private func sources() throws -> [(path: String, text: String)] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SpinnetHost", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { (String($0.path.dropFirst(root.path.count + 1)), try String(contentsOf: $0, encoding: .utf8)) }
    }

    func testEveryClickableClassAnswersThePointer() throws {
        let sources = try sources()
        XCTAssertGreaterThan(sources.count, 100)
        let silent = Set(Self.silent(sources.flatMap { Self.kinds(in: $0.text) }, except: Set(Self.exceptions.keys)))
            .subtracting(["HostFeedbackButton"]) // The base itself; its subclasses are not excused.
        XCTAssertEqual(silent.subtracting(Self.exceptions.keys).sorted(), [], """
            These take clicks and show nothing under the pointer. Call answerPointer(_:) as the control is made \
            (Sources/SpinnetHost/Application/HostUI/HostPointerFeedback.swift), use addDragCursorRect() in \
            resetCursorRects() for a drag surface, or list the class here with the reason.
            """)
        XCTAssertEqual(Set(Self.exceptions.keys).subtracting(silent).sorted(), [], "No longer needed in the list")
    }

    /// AppKit gives a button whose cell draws nothing no ring at all.
    func testEveryButtonThatAnswersHasAFocusRing() throws {
        let kinds = try sources().flatMap { Self.kinds(in: $0.text) }
        let missing = kinds.filter { kind in
            ["NSButton", "NSPopUpButton", "NSControl"].contains(kind.parent) && !kind.body.contains("drawFocusRingMask()")
                && (kind.body.contains("answerPointer(") || kind.body.contains("installSettingsCell("))
        }.map(\.name)
        XCTAssertEqual(missing.sorted(), [], "Make it a HostFeedbackButton")
    }

    func testPlainSystemButtonsAreNotMadeInPlace() throws {
        let known = ["Settings/SlotActionSelectionView.swift", "Settings/OpenMenuToggleRowView.swift", "Application/LifecycleTestWindow.swift"]
        let made = try sources().filter {
            $0.text.range(of: #"\b(NSButton|NSPopUpButton|NSSwitch|NSSegmentedControl)\("#, options: .regularExpression) != nil
        }.map(\.path)
        XCTAssertEqual(made.sorted(), known.sorted(), "Use a shared button, which answers the pointer")
    }

    func testTheGuardSeesASilentControl() {
        let source = """
            class Loud: NSButton { init() { answerPointer(.quiet()) } }
            final class Child: Loud { func a() { if true { } } }
            final class Mute: NSButton { func draw() { if true { } } }
            final class Row: NSView { override func mouseUp(with event: NSEvent) { } }
            final class Plain: NSView { // answerPointer( in a comment
            }
            """
        XCTAssertEqual(Self.silent(Self.kinds(in: source)), ["Mute", "Row"])
    }

    func testAHandCursorAnswersADragButCannotReplaceButtonFeedback() {
        let source = """
            class Pan: NSView {
                override func mouseDown(with event: NSEvent) {}
                override func mouseDragged(with event: NSEvent) {}
                override func resetCursorRects() { addDragCursorRect(isDragging: true) }
            }
            class Inert: NSView {
                override func mouseDown(with event: NSEvent) {}
                override func resetCursorRects() { addDragCursorRect() }
            }
            class SilentDrag: NSView {
                override func mouseDown(with event: NSEvent) {}
                override func mouseDragged(with event: NSEvent) {}
            }
            class Button: NSButton {
                override func mouseDragged(with event: NSEvent) {}
                override func resetCursorRects() { addDragCursorRect() }
            }
            """
        XCTAssertEqual(Self.silent(Self.kinds(in: source)), ["Inert", "SilentDrag", "Button"])
    }
}
