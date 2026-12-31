import SpinnetTestSupport
import AppKit
import XCTest
@testable import SpinnetHost

@MainActor
final class HostFocusTests: XCTestCase {
    func testAPlainFieldShowsTheCaretAlone() throws {
        let catalog = AppCatalog(defaults: TestDefaults.open(), running: { [] },
                                 installed: { [ListedApp(name: "Notes", bundleID: "com.apple.Notes", url: nil)] },
                                 runInBackground: { $0() }, deliver: { $0() })
        catalog.refresh {}
        let surfaces: [NSView] = [
            AppListView(model: AppListModel(catalog: catalog) { AppListContent() }, listHeight: 208),
            PluginLibrarySearchRowView(),
            MenuSizeControlView(appearance: MenuAppearanceModel(defaults: TestDefaults.open())),
            ClipboardHistoryHeaderView()
        ]
        var shown: Set<String> = ["PluginViewPlainTextField", "PageNSTextField"] // In a Plugin View, whose box has a ring.
        for surface in surfaces {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let root = mount(surface, appearance: appearance)
                defer { root.window?.close() }
                try assertFocusFitsEachControl(in: root, "\(type(of: surface)), \(appearance.rawValue)")
            }
            shown.formUnion(fields(in: surface).map { String(describing: type(of: $0)) })
        }
        XCTAssertEqual(try names(#"class (\w+): HostPlainTextField\b"#), shown, "Show a new kind of field in one of the surfaces")
    }

    func testCheckingFocusRestoresTheSharedFieldEditorsReplacementSetting() throws {
        let field = ConfigurationTextFieldView(text: "First line", placeholder: "") { _ in }
        let root = mount(field, appearance: .aqua)
        let window = try XCTUnwrap(root.window)
        defer { window.close() }
        let editor = try XCTUnwrap(window.fieldEditor(true, for: field) as? NSTextView)
        for enabled in [true, false] {
            editor.isAutomaticTextReplacementEnabled = enabled
            try assertFocusFitsEachControl(in: root, "Field Editor")
            XCTAssertNil(field.currentEditor())
            XCTAssertEqual(editor.isAutomaticTextReplacementEnabled, enabled)

            var replacementAtCommit: Bool?
            field.onCommit = { replacementAtCommit = editor.isAutomaticTextReplacementEnabled }
            XCTAssertTrue(window.makeFirstResponder(field))
            editor.insertText("x", replacementRange: NSRange(location: 0, length: 0))
            XCTAssertTrue(window.finishTestEditing())
            XCTAssertEqual(replacementAtCommit, false)
            XCTAssertEqual(editor.isAutomaticTextReplacementEnabled, enabled)
            field.onCommit = {}
        }
    }

    func testTheCheckSeesBothKindsOfBorder() throws {
        let row = SettingsSearchRow(prompt: "Search")
        row.layer?.borderWidth = 2
        row.layer?.borderColor = HostStyle.accent.withAlphaComponent(0.55).cgColor
        let system = NSTextField(string: "")
        system.isBezeled = false
        let plain = NSButton(title: "Edit", target: nil, action: nil)
        plain.isBordered = false
        for (view, expected) in [(row as NSView, "coloured border"), (system, "system's ring"), (plain, "system's ring")] {
            let root = mount(view, appearance: .aqua)
            defer { root.window?.close() }
            let problems = try focusRingProblems(in: root, "\(type(of: view))")
            XCTAssertEqual(problems.count, 1, "\(type(of: view)) should show one \(expected)")
            XCTAssertTrue(problems.first?.contains(expected) == true, "\(problems)")
        }
        let checkbox = mount(NSButton(checkboxWithTitle: "Command", target: nil, action: nil), appearance: .aqua)
        defer { checkbox.window?.close() }
        try assertFocusFitsEachControl(in: checkbox, "checkbox")
    }

    func testEveryEditableFieldIsOneOfTheSharedKinds() throws {
        XCTAssertEqual(try names(#"class (\w+): NSTextField\b"#), ["HostPlainTextField", "ConfigurationTextFieldView", "LabelField", "PageCellLabel"],
                       "Make a search or entry field a HostPlainTextField")
        XCTAssertEqual(try names(#"class (\w+): NS(?:Search|SecureText|Token)Field\b"#), ["CredentialSecureTextField"])
        XCTAssertEqual(try names(#"\b(NS(?:Search|SecureText|Token)Field|NSTextField\((?:string|frame))\b"#, except: "CredentialSecureTextField"), [],
                       "Make a search or entry field a HostPlainTextField")
    }

    func testARingIsOnlyAmongSeveralFields() throws {
        func field() -> ConfigurationTextFieldView { ConfigurationTextFieldView(text: "", placeholder: "") { _ in } }
        let key = CredentialFieldView(secret: "", placeholder: nil) { _ in }
        for (views, ring) in [([field()], NSFocusRingType.none), ([key], .none), ([field(), key], .exterior)] {
            let stack = NSStackView(views: views)
            let root = mount(stack, appearance: .aqua)
            defer { root.window?.close() }
            for field in fields(in: root) {
                XCTAssertTrue(try XCTUnwrap(root.window).makeFirstResponder(field))
                XCTAssertEqual(field.focusRingType, ring, "\(type(of: field)) of \(views.count)")
            }
        }
    }

    private func mount(_ view: NSView, appearance: NSAppearance.Name) -> NSView {
        let window = makeKeyboardWindow(size: NSSize(width: 480, height: 480))
        window.appearance = NSAppearance(named: appearance)
        let root = NSView()
        window.contentView = root
        root.addSubview(view)
        let fitting = view.fittingSize
        view.frame = NSRect(x: 40, y: 40, width: 400, height: max(view.intrinsicContentSize.height, fitting.height, 28))
        root.layoutSubtreeIfNeeded()
        return root
    }

    private func fields(in view: NSView) -> [NSTextField] {
        guard !view.isHidden else { return [] }
        return [view as? NSTextField].compactMap { $0 }.filter(\.isEditable) + view.subviews.flatMap(fields)
    }

    private func names(_ pattern: String, except: String? = nil) throws -> Set<String> {
        let expression = try NSRegularExpression(pattern: pattern)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SpinnetHost", isDirectory: true)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var names: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            for line in try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines) {
                let code = line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
                if let except, code.contains(except) { continue }
                for match in expression.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                    if let range = Range(match.range(at: 1), in: code) { names.insert(String(code[range])) }
                }
            }
        }
        return names
    }
}
