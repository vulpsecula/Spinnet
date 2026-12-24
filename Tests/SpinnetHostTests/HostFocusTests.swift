import AppKit
import SpinnetWindowing
import XCTest
@testable import SpinnetHost

/// Search Apps once had a blue border, and macOS ringed the text inside the
/// pill of others (user report, 2026-12-24). Every surface that is pictured is
/// checked as well, by `checkAppearance`.
@MainActor
final class HostFocusTests: XCTestCase {
    /// Every kind of plain field, where the Host shows it. A new kind has to
    /// be shown here.
    func testAPlainFieldShowsTheCaretAlone() throws {
        let catalog = AppCatalog(defaults: UserDefaults(suiteName: UUID().uuidString)!, running: { [] },
                                 installed: { [ListedApp(name: "Notes", bundleID: "com.apple.Notes", url: nil)] },
                                 runInBackground: { $0() }, deliver: { $0() })
        catalog.refresh {}
        let surfaces: [NSView] = [
            AppListView(model: AppListModel(catalog: catalog) { AppListContent() }, listHeight: 208),
            PluginLibrarySearchRowView(),
            MenuSizeControlView(appearance: MenuAppearanceModel(defaults: UserDefaults(suiteName: UUID().uuidString)!)),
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

    func testTheCheckSeesBothKindsOfBorder() throws {
        let row = SettingsSearchRow(prompt: "Search")
        row.layer?.borderWidth = 2
        row.layer?.borderColor = HostStyle.accent.withAlphaComponent(0.55).cgColor
        let system = NSTextField(string: "")
        system.isBezeled = false
        let plain = NSButton(title: "Edit", target: nil, action: nil)
        plain.isBordered = false
        for view in [row, system, plain] {
            let root = mount(view, appearance: .aqua)
            defer { root.window?.close() }
            XCTExpectFailure("\(type(of: view)) has a border") { try? assertFocusFitsEachControl(in: root, "") }
        }
        // macOS rings the mark of its own checkbox, not the title.
        let checkbox = mount(NSButton(checkboxWithTitle: "Command", target: nil, action: nil), appearance: .aqua)
        defer { checkbox.window?.close() }
        try assertFocusFitsEachControl(in: checkbox, "checkbox")
    }

    /// The other editable fields draw a box, and ring it in its own shape.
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

    /// What the first group of `pattern` matches in the Host's sources.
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
