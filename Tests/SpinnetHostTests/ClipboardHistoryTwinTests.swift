import AppKit
import SwiftUI
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class ClipboardHistoryTwinTests: XCTestCase {
    func testListConfiguration() throws {
        let snapshot = try ClipboardHistoryTestFixture.snapshot()
        let model = ClipboardHistoryWindowModel { _ in snapshot }
        let controller = makeController(model)
        let original = ClipboardHistoryTestWindow(NSHostingView(rootView: makeOriginal(model)))
        let candidate = ClipboardHistoryTestWindow(controller.view)
        defer { original.close(); candidate.close() }
        model.refresh()
        ClipboardHistoryTestFixture.wait { model.snapshot != nil }
        original.settle()
        candidate.settle()

        let reference = try original.table()
        let table = try candidate.table()
        let referenceScroll = try XCTUnwrap(reference.enclosingScrollView)
        let scroll = try XCTUnwrap(table.enclosingScrollView)
        XCTAssertEqual(table.style, reference.style)
        XCTAssertEqual(table.rowSizeStyle, reference.rowSizeStyle)
        XCTAssertEqual(table.intercellSpacing, reference.intercellSpacing)
        XCTAssertEqual(table.gridStyleMask, reference.gridStyleMask)
        XCTAssertEqual(table.backgroundColor, reference.backgroundColor)
        XCTAssertEqual(table.selectionHighlightStyle, reference.selectionHighlightStyle)
        XCTAssertTrue(NSEdgeInsetsEqual(scroll.contentInsets, referenceScroll.contentInsets))
        XCTAssertEqual(scroll.automaticallyAdjustsContentInsets, referenceScroll.automaticallyAdjustsContentInsets)
        XCTAssertEqual(scroll.scrollerStyle, referenceScroll.scrollerStyle)
        XCTAssertEqual(scroll.borderType, referenceScroll.borderType)
        XCTAssertEqual(scroll.drawsBackground, referenceScroll.drawsBackground)
        XCTAssertEqual(table.rowHeight, reference.rowHeight)
        XCTAssertEqual(table.usesAlternatingRowBackgroundColors, reference.usesAlternatingRowBackgroundColors)
        XCTAssertEqual(table.rect(ofRow: 0), reference.rect(ofRow: 0))
    }

    func testLoading() throws {
        let release = DispatchSemaphore(value: 0)
        let snapshot = try ClipboardHistoryTestFixture.snapshot()
        let model = ClipboardHistoryWindowModel { _ in
            release.wait()
            return snapshot
        }
        defer { release.signal() }
        model.refresh()
        try compareHistory("loading", model: model, maskLoadingSpinner: true)
    }

    func testSearchAndNoMatches() throws {
        let snapshot = try ClipboardHistoryTestFixture.snapshot()
        try compareHistory("search", model: loaded(snapshot), width: 640,
                           prepare: { try $0.search(for: "First", leaveFocused: false) })
        try compareHistory("no-matches", model: loaded(snapshot), width: 640,
                           prepare: { try $0.search(for: "Nothing", leaveFocused: false) })
    }

    func testTwoSelected() throws {
        let snapshot = try ClipboardHistoryTestFixture.snapshot()
        try compareHistory("two-selected", model: loaded(snapshot), prepare: { fixture in
            let table = try fixture.table()
            table.selectRowIndexes(IndexSet(integersIn: 0..<2), byExtendingSelection: false)
        })
    }

    func testAccessDenied() throws {
        let model = ClipboardHistoryWindowModel { _ in throw PluginHostServiceError.capabilityDenied(.readClipboardHistory) }
        model.refresh()
        ClipboardHistoryTestFixture.wait { model.accessDenied }
        try compareHistory("access-denied", model: model)
    }

    func testManagementError() throws {
        let snapshot = try ClipboardHistoryTestFixture.snapshot()
        let model = loaded(snapshot)
        let failure = "Could not delete the selected entry."
        let delete: (Set<UUID>, @escaping (String?) -> Void) -> Void = { $1(failure) }
        try compareHistory("management-error", model: model, delete: delete, prepare: { fixture in
            try fixture.press("Delete")
            ClipboardHistoryTestFixture.wait { model.snapshot != nil }
        })
    }

    func testEachCopyKindSelectedAndUnselected() throws {
        for kind in ClipboardHistoryTestFixture.Kind.allCases {
            let snapshot = try ClipboardHistoryTestFixture.snapshot(kinds: [kind])
            try compareHistory("row-\(kind)-selected", model: loaded(snapshot))
            try compareHistory("row-\(kind)-unselected", model: loaded(snapshot),
                               prepare: { try $0.table().deselectAll(nil) })
        }
    }

    func testTextDetailSavingAndError() throws {
        let text = "A first line.\nA second line."
        let source = "Notes"
        let save: (String, Bool, @escaping (String?) -> Void) -> Void = { _, _, _ in }
        try compare("text-detail-saving", size: NSSize(width: 640, height: 476), appKit: {
            ClipboardHistoryTextDetailContentView(original: text, dropsOtherFormats: false, source: source,
                                                  restore: { _, _ in }, save: save)
        }, swiftUI: {
            ClipboardHistoryTextDetailView(original: text, dropsOtherFormats: false, source: source,
                                           restore: { _, _ in }, save: save)
        }) { try $0.press("Save as New") }

        let fail: (String, Bool, @escaping (String?) -> Void) -> Void = { _, _, completion in completion("Save failed.") }
        try compare("text-detail-error", size: NSSize(width: 640, height: 476), appKit: {
            ClipboardHistoryTextDetailContentView(original: text, dropsOtherFormats: false, source: source,
                                                  restore: { _, _ in }, save: fail)
        }, swiftUI: {
            ClipboardHistoryTextDetailView(original: text, dropsOtherFormats: false, source: source,
                                           restore: { _, _ in }, save: fail)
        }) { try $0.press("Save as New") }
    }

    private func loaded(_ snapshot: ClipboardHistorySnapshot) -> ClipboardHistoryWindowModel {
        let model = ClipboardHistoryWindowModel { _ in snapshot }
        model.refresh()
        ClipboardHistoryTestFixture.wait { model.snapshot != nil }
        return model
    }

    private func makeController(_ model: ClipboardHistoryWindowModel,
                                delete: @escaping (Set<UUID>, @escaping (String?) -> Void) -> Void = { $1(nil) })
        -> ClipboardHistoryViewController {
        ClipboardHistoryViewController(model: model, actions: .init(openPrivacy: {}, openPluginSettings: {},
            openIgnoredApplications: {}, clearHistory: { $0(nil) }, deleteCopies: delete))
    }

    private func makeOriginal(_ model: ClipboardHistoryWindowModel,
                              delete: @escaping (Set<UUID>, @escaping (String?) -> Void) -> Void = { $1(nil) })
        -> ClipboardHistoryView {
        ClipboardHistoryView(model: model, openPrivacy: {}, openPluginSettings: {}, openIgnoredApplications: {},
                             clearHistory: { $0(nil) }, deleteCopies: delete)
    }

    private func compareHistory(_ name: String, model: ClipboardHistoryWindowModel, width: CGFloat = 560,
                                maskLoadingSpinner: Bool = false,
                                delete: @escaping (Set<UUID>, @escaping (String?) -> Void) -> Void = { $1(nil) },
                                prepare: (ClipboardHistoryTestWindow) throws -> Void = { _ in }) throws {
        var controller: ClipboardHistoryViewController?
        try compare(name, size: NSSize(width: width, height: 420), fixedHeight: false, maskLoadingSpinner: maskLoadingSpinner, appKit: {
            let candidate = self.makeController(model, delete: delete)
            controller = candidate
            return candidate.view
        }, swiftUI: {
            self.makeOriginal(model, delete: delete)
        }, prepare: prepare)
        withExtendedLifetime(controller) {}
    }

    /// Uses the shared comparator with mounted controls so both implementations
    /// receive the same input before the comparison.
    private func compare<Original: View>(_ name: String, size: NSSize, fixedHeight: Bool = true, maskLoadingSpinner: Bool = false,
                                         appKit: () -> NSView, swiftUI: () -> Original,
                                         prepare: (ClipboardHistoryTestWindow) throws -> Void) throws {
        let oldAppearance = NSApplication.shared.appearance
        defer { NSApp.appearance = oldAppearance }
        ClipboardHistoryTestFixture.enableAccessibility()
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: mode))
            NSApp.appearance = appearance
            let original = ClipboardHistoryTestWindow(NSHostingView(rootView: swiftUI().frame(width: size.width, height: size.height, alignment: .topLeading)),
                                                      size: size, appearance: appearance)
            let candidate = ClipboardHistoryTestWindow(appKit(), size: size, appearance: appearance)
            defer { original.close(); candidate.close() }
            original.settle()
            candidate.settle()
            try prepare(original)
            original.settle()
            try prepare(candidate)
            candidate.settle()
            original.settle()
            original.window.makeFirstResponder(nil)
            candidate.window.makeFirstResponder(nil)
            original.content.layoutSubtreeIfNeeded()
            candidate.content.layoutSubtreeIfNeeded()

            let id = "clipboard-history/\(name)/\(mode == .aqua ? "light" : "dark")"
            let referenceSize = original.content.fittingSize
            var proposal = [candidate.content.widthAnchor.constraint(equalToConstant: size.width)]
            if fixedHeight {
                // The window proposes a height to the detail's flexible editor.
                proposal.append(candidate.content.heightAnchor.constraint(equalToConstant: size.height))
            }
            NSLayoutConstraint.activate(proposal)
            let candidateSize = candidate.content.fittingSize
            NSLayoutConstraint.deactivate(proposal)
            let delta = NSSize(width: abs(referenceSize.width - candidateSize.width), height: abs(referenceSize.height - candidateSize.height))
            XCTAssertLessThanOrEqual(delta.width, 0.5, id)
            XCTAssertLessThanOrEqual(delta.height, 0.5, id)
            for view in ClipboardHistoryTestFixture.descendants(of: candidate.content)
            where !view.isHiddenOrHasHiddenAncestor && String(reflecting: type(of: view)).hasPrefix("SpinnetHost.") {
                XCTAssertFalse(view.hasAmbiguousLayout, "\(id) \(type(of: view))")
            }

            let reference = try render(original.renderView)
            let pixels = try render(candidate.renderView)
            if maskLoadingSpinner {
                let spinner = try XCTUnwrap(ClipboardHistoryTestFixture.descendants(of: candidate.content)
                    .compactMap { $0 as? NSProgressIndicator }.first { !$0.isHiddenOrHasHiddenAncestor })
                let frame = spinner.convert(spinner.bounds, to: candidate.content).integral
                for y in Int(frame.minY)..<Int(frame.maxY) {
                    for x in Int(frame.minX)..<Int(frame.maxX) {
                        if let color = reference.colorAt(x: x, y: y) { pixels.setColor(color, atX: x, y: y) }
                    }
                }
            }
            let difference = try BoardPixelDifference(reference, pixels)
            let originalAX = accessibilityDump(of: original.content)
            let candidateAX = accessibilityDump(of: candidate.content)
            let ax = BoardAccessibilityDifference.compare(originalAX, candidateAX)
            let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                                 id, delta.width, delta.height, difference.changedRatio * 100, difference.largestRegion)
            FileHandle.standardOutput.write(Data(metrics.utf8))
            XCTAssertTrue(difference.passes, id)
            XCTAssertTrue(ax.isEmpty, "\(id): \(ax.joined(separator: "; "))")
            if (!difference.passes || !ax.isEmpty),
               let output = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
                let directory = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let stem = id.replacingOccurrences(of: "/", with: "-")
                for (kind, bitmap, dump) in [("swiftui", reference, originalAX), ("appkit", pixels, candidateAX)] {
                    try bitmap.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
                    try dump.write(to: directory.appendingPathComponent("\(stem)-\(kind).ax.txt"), atomically: true, encoding: .utf8)
                }
            }
        }
    }
}

@MainActor
final class ClipboardHistoryTestWindow {
    let content: NSView
    let window: NSWindow
    let renderView: NSView

    init(_ content: NSView, size: NSSize = NSSize(width: 560, height: 420), appearance: NSAppearance? = nil) {
        _ = NSApplication.shared
        self.content = content
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        if let appearance {
            let background = ClipboardHistoryTestBackdrop(frame: NSRect(origin: .zero, size: size))
            background.color = HostStyle.rgb(appearance.isDark ? 0x292B30 : 0xE5EAF4)
            content.frame = background.bounds
            content.autoresizingMask = [.width, .height]
            background.addSubview(content)
            renderView = background
        } else {
            renderView = content
        }
        window.contentView = renderView
        window.setContentSize(size)
    }

    func close() { window.close() }

    func settle() {
        content.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.04))
        content.layoutSubtreeIfNeeded()
    }

    func table() throws -> NSTableView {
        try XCTUnwrap(ClipboardHistoryTestFixture.descendants(of: content).first { $0 is NSTableView } as? NSTableView)
    }

    func search(for text: String, leaveFocused: Bool = true) throws {
        let field = try XCTUnwrap(ClipboardHistoryTestFixture.descendants(of: content).compactMap { $0 as? NSTextField }
            .first { $0.isEditable && $0.placeholderString == "Search" })
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        if !leaveFocused { window.makeFirstResponder(nil) }
    }

    func press(_ title: String) throws {
        let role = NSSelectorFromString("accessibilityRole")
        let label = NSSelectorFromString("accessibilityLabel")
        let name = NSSelectorFromString("accessibilityTitle")
        let press = NSSelectorFromString("accessibilityPerformPress")
        let button = try XCTUnwrap(ClipboardHistoryTestFixture.accessibleElements(of: content).first { object in
            func string(_ selector: Selector) -> String? {
                guard object.responds(to: selector) else { return nil }
                return object.perform(selector)?.takeUnretainedValue() as? String
            }
            return object.responds(to: press) && string(role) == NSAccessibility.Role.button.rawValue
                && (string(label) == title || string(name) == title)
        })
        let invoke = unsafeBitCast(button.method(for: press), to: (@convention(c) (NSObject, Selector) -> Bool).self)
        XCTAssertTrue(invoke(button, press))
    }
}

private final class ClipboardHistoryTestBackdrop: NSView {
    var color: NSColor = .windowBackgroundColor

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.fill()
    }
}

enum ClipboardHistoryTestFixture {
    enum Kind: String, CaseIterable { case text, longText, image, files, richText, link, binary }

    @MainActor static func wait(until ready: () -> Bool) {
        let deadline = Date().addingTimeInterval(2)
        while !ready(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(ready())
    }

    @MainActor static func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants(of: $0) }
    }

    @MainActor static func enableAccessibility() {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
    }

    @MainActor static func accessibleElements(of root: NSView) -> [NSObject] {
        let children = NSSelectorFromString("accessibilityChildren")
        let attribute = NSSelectorFromString("accessibilityAttributeValue:")
        var elements: [NSObject] = []
        var seen = Set<ObjectIdentifier>()
        func visit(_ element: NSObject) {
            guard seen.insert(ObjectIdentifier(element)).inserted else { return }
            if let view = element as? NSView, view.isHiddenOrHasHiddenAncestor { return }
            elements.append(element)
            if element.responds(to: children), let descendants = element.perform(children)?.takeUnretainedValue() as? [NSObject] {
                descendants.forEach(visit)
            }
            if element.responds(to: attribute),
               let descendants = element.perform(attribute, with: "AXChildren" as NSString)?.takeUnretainedValue() as? [NSObject] {
                descendants.forEach(visit)
            }
            (element as? NSView)?.subviews.forEach(visit)
        }
        visit(root)
        return elements
    }

    static func id(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!
    }

    static func snapshot(kinds: [Kind] = [.text, .text], start: Int = 0, next: Int? = nil) throws -> ClipboardHistorySnapshot {
        var entries: [[String: Any]] = []
        for (index, kind) in kinds.enumerated() {
            let number = index + start
            var entry: [String: Any] = ["id": id(number).uuidString, "contentType": "text",
                "sourceApplicationName": "Notes", "sourceBundleIdentifier": "com.apple.Notes",
                "copiedAt": Date().timeIntervalSinceReferenceDate]
            switch kind {
            case .text: entry["text"] = number == 0 ? "First entry" : "Entry \(number + 1)"
            case .longText:
                entry["text"] = String(repeating: "Ship the launch checklist before Friday. ", count: 16)
            case .image:
                entry["contentType"] = "image"
                entry["text"] = "Image"
                entry["imagePreview"] = ["pixelWidth": 1280, "pixelHeight": 720, "thumbnail": try image().base64EncodedString()]
            case .files:
                let copy = id(number).uuidString
                entry["contentType"] = "file_reference"
                entry["copyID"] = copy
                for (offset, name) in ["Proposal.pdf", "Notes.txt"].enumerated() {
                    entry["id"] = id(number + 10_000 + offset).uuidString
                    entry["itemIndex"] = offset
                    entry["text"] = name
                    entry["fileReference"] = ["name": name, "typeIdentifier": "public.data", "previewIcon": "doc"]
                    entries.append(entry)
                }
                continue
            case .richText:
                entry["contentType"] = "rich_text"
                entry["text"] = "A bold message"
            case .link:
                entry["contentType"] = "url"
                entry["text"] = "https://example.com"
            case .binary:
                entry["contentType"] = "binary"
                entry["text"] = "Binary content"
            }
            entries.append(entry)
        }
        var data: [String: Any] = ["state": "collecting", "entries": entries]
        if let next { data["nextOffset"] = next }
        return try JSONDecoder().decode(ClipboardHistorySnapshot.self, from: JSONSerialization.data(withJSONObject: data))
    }

    static func image() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 54, bitsPerSample: 8,
            samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                let pixel = bytes + y * bitmap.bytesPerRow + 3 * x
                (pixel[0], pixel[1], pixel[2]) = (UInt8(x * 2), 128, UInt8(y * 4))
            }
        }
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
