import AppKit
import SpinnetCore
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class HostConfirmationViewTests: XCTestCase {
    private let requester = HostConfirmationRequester(name: "Fixture", icon: .neutral)
    private let simple = HostConfirmation(title: "Confirm concrete removal", message: "Complete authenticated plan",
                                          confirmTitle: "Continue", isDestructive: true)

    private func paged(actions: Int, verification: Int = 0) throws -> HostConfirmation {
        let rows = (0..<(actions + verification)).map { index in
            HostConfirmationDetails.Row(id: "target_\(index)", title: "Target \(index + 1)", detail: "/Library/Verified/\(index + 1)",
                                        presentation: index < actions ? .action : .verification)
        }
        return simple.with(details: try HostConfirmationDetails(title: "Concrete actions", summary: "The full plan has several pages.", rows: rows))
    }

    private func boardConfirmation() throws -> HostConfirmation {
        let details = try HostConfirmationDetails(title: "Packages and Changes", summary: "3 packages",
            rows: [.init(id: "formula/node", title: "Upgrade node", detail: "22.1.0 → 22.3.0"),
                   .init(id: "formula/ripgrep", title: "Upgrade ripgrep", detail: "14.0 → 14.1"),
                   .init(id: "formula/wget", title: "Upgrade wget", detail: "1.24.4 → 1.24.5")])
        return HostConfirmation(title: "Upgrade 3 packages?",
                                message: "Homebrew runs as you. If macOS needs your password, it asks for it directly; Spinnet never sees it.",
                                confirmTitle: "Upgrade", isDestructive: false, details: details)
    }

    private func referencePanel(_ confirmation: HostConfirmation, requester: HostConfirmationRequester?) -> ConfirmationNSPanel {
        let panel = ConfirmationNSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 140),
                                        styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame.size ?? NSSize(width: 800, height: 600)
        let width = min(confirmation.details == nil ? 340 : 620, max(240, visible.width - 32))
        let height = min(640, max(240, visible.height - 32))
        let hosting = NSHostingController(rootView: HostConfirmationContent(confirmation: confirmation,
            requester: requester, contentWidth: width, maximumHeight: height, respond: { _ in })
            .background(HostGlassBackground(glass: .sheet, cornerRadius: 0).ignoresSafeArea()))
        hosting.sizingOptions = [.preferredContentSize]
        panel.contentViewController = hosting
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior.insert(.transient)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.setAccessibilityLabel(confirmation.localizedTitle)
        panel.setFrame(NSRect(origin: .zero, size: hosting.view.fittingSize), display: true)
        panel.makeKeyAndOrderFront(nil)
        return panel
    }

    func testBoardOverlay() throws {
        try compareOverlay("board", try boardConfirmation(), size: NSSize(width: 640, height: 520))
    }

    func testRequesterOverlay() throws {
        try compareOverlay("requester", simple, requester: requester, size: NSSize(width: 440, height: 400))
    }

    func testPagedOverlays() throws {
        let confirmation = try paged(actions: 150)
        try compareOverlay("paged-wide", confirmation, size: NSSize(width: 640, height: 520))
        try compareOverlay("paged-narrow", confirmation, size: NSSize(width: 440, height: 520))
    }

    func testPagingControlsFitAcrossAndStackAtNarrowerWidths() throws {
        let confirmation = try paged(actions: 150)
        for width: CGFloat in [640, 440, 360] {
            let native = HostConfirmationOverlayView(confirmation: confirmation, requester: nil, respond: { _ in })
            let window = mount(native, size: NSSize(width: width, height: 520))
            defer { window.close() }
            let outline = try XCTUnwrap(views(NSOutlineView.self, in: native).first)
            let cell = try pager(at: outline.numberOfRows - 1, in: outline)
            let previous = try button("Previous", in: cell)
            let next = try button("Next", in: cell)
            let popup = try XCTUnwrap(views(NSPopUpButton.self, in: cell).first)
            let entries = try XCTUnwrap(views(HostLabel.self, in: cell).first { $0.text == "150 entries" })
            XCTAssertEqual(previous.frame.midY, next.frame.midY)
            XCTAssertLessThanOrEqual(popup.frame.width, 170)
            if width == 360 {
                XCTAssertGreaterThan(entries.frame.minY, next.frame.maxY)
                XCTAssertEqual(entries.frame.minX, previous.frame.minX)
            } else {
                XCTAssertEqual(entries.frame.midY, next.frame.midY)
                XCTAssertEqual(entries.frame.maxX, cell.bounds.maxX)
            }
        }
    }

    func testCollapsedVerificationOverlay() throws {
        try compareOverlay("verification", try paged(actions: 3, verification: 2), size: NSSize(width: 640, height: 520))
    }

    func testShortOverlay() throws {
        try compareOverlay("short", try paged(actions: 150), size: NSSize(width: 440, height: 120))
    }

    func testFloatingPanels() throws {
        let action = try PluginViewHarness().action()
        for details in [nil, try boardConfirmation().details] {
            for destructive in [false, true] {
                let confirmation = HostConfirmation(title: simple.title, message: simple.message,
                                                    confirmTitle: simple.confirmTitle, isDestructive: destructive, details: details)
                let name = "floating-\(details == nil ? "plain" : "details")-\(destructive ? "destructive" : "quiet")"
                try eachAppearance { _, mode in
                    let reference = referencePanel(confirmation, requester: nil)
                    defer { reference.close() }
                    let presenter = HostConfirmationPanel(keyWindow: { nil })
                    let dismiss = presenter.confirm(confirmation, for: action) { _ in XCTFail("Unexpected answer") }
                    defer { dismiss() }
                    let native = try activePanel(excluding: reference)
                    let originalView = try XCTUnwrap(reference.contentView)
                    let nativeView = try XCTUnwrap(native.contentView)
                    nativeView.layoutSubtreeIfNeeded()
                    let sheet = try XCTUnwrap(views(HostConfirmationSheetView.self, in: nativeView).first)
                    XCTAssertEqual(sheet.frame.minY, originalView.safeAreaInsets.top, accuracy: 0.5)
                    XCTAssertEqual(nativeView.fittingSize.height, originalView.fittingSize.height, accuracy: 0.5)
                    XCTAssertEqual(native.contentMinSize, reference.contentMinSize)
                    try compare("\(name)/\(mode)", original: originalView, native: nativeView)
                }
            }
        }
    }

    func testDisplayedOverlayRedrawsOnAppearanceChange() throws {
        let previous = NSApplication.shared.appearance
        defer { NSApp.appearance = previous }
        let light = try XCTUnwrap(NSAppearance(named: .aqua))
        let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))
        NSApp.appearance = light
        enableAccessibility()
        let confirmation = try boardConfirmation()
        let size = NSSize(width: 640, height: 520)
        let overlay = HostConfirmationOverlayView(confirmation: confirmation, requester: nil, respond: { _ in })
        let live = mount(overlay, size: size, appearance: light)
        defer { live.close() }
        live.contentMinSize = size
        live.orderFront(nil)
        XCTAssertTrue(live.isVisible)
        overlay.layoutSubtreeIfNeeded()
        _ = try render(overlay)

        NSApp.appearance = dark
        live.appearance = dark
        let original = referenceOverlay(confirmation, requester: nil, size: size)
        let window = mount(original, size: size, appearance: dark)
        defer { window.close() }
        try compare("overlay/live-dark", original: original, native: overlay)
    }

    func testFloatingButtonsAndKeysAnswerOnce() throws {
        let action = try PluginViewHarness().action()
        let presenter = HostConfirmationPanel(keyWindow: { nil })
        let presses: [(HostConfirmationAnswer, (ConfirmationNSPanel) throws -> Void)] = [
            (.declined, { try self.sendKey("\r", code: 36, to: $0) }),
            (.declined, { try self.sendKey("\u{1B}", code: 53, to: $0) }),
            (.declined, { try self.button("Cancel", in: XCTUnwrap($0.contentView)).performClick(nil) }),
            (.confirmed, { try self.button("Continue", in: XCTUnwrap($0.contentView)).performClick(nil) }),
            (.declined, { panel in
                let confirm = try self.button("Continue", in: XCTUnwrap(panel.contentView))
                XCTAssertTrue(panel.makeFirstResponder(confirm))
                XCTAssertTrue(panel.firstResponder === confirm)
                try self.sendKey("\r", code: 36, to: panel)
            })
        ]
        for (answer, press) in presses {
            var answers: [HostConfirmationAnswer] = []
            let dismiss = presenter.confirm(simple, for: action) { answers.append($0) }
            defer { dismiss() }
            let panel = try activePanel()
            try press(panel)
            XCTAssertEqual(answers, [answer])
            XCTAssertFalse(panel.isVisible)
        }
    }

    func testPagingAndVerificationKeepIndependentPages() throws {
        let overlay = HostConfirmationOverlayView(confirmation: try paged(actions: 250, verification: 150),
                                                  requester: nil, respond: { _ in })
        let window = mount(overlay, size: NSSize(width: 640, height: 520))
        defer { window.close() }
        let outline = try XCTUnwrap(views(NSOutlineView.self, in: overlay).first)
        XCTAssertEqual(outline.numberOfRows, 103)
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 1"))
        let first = try pager(at: 101, in: outline)
        XCTAssertFalse(try button("Previous", in: first).isEnabled)
        XCTAssertTrue(views(HostLabel.self, in: first).contains { $0.text == "250 entries" })
        try button("Next", in: first).performClick(nil)
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 101"))
        try button("Previous", in: pager(at: 101, in: outline)).performClick(nil)
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 1"))

        let selector = try XCTUnwrap(views(NSPopUpButton.self, in: pager(at: 101, in: outline)).first)
        XCTAssertEqual((selector.accessibilityTitleUIElement() as? HostLabel)?.text, localized("Page"))
        selector.selectItem(at: 2)
        XCTAssertTrue(selector.sendAction(selector.action, to: selector.target))
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 201"))
        XCTAssertFalse(try button("Next", in: pager(at: 51, in: outline)).isEnabled)

        let verification = try XCTUnwrap(outline.item(atRow: 52))
        let toggle = try disclosureButton(at: 52, in: outline)
        toggle.performClick(nil)
        XCTAssertEqual(outline.numberOfRows, 154)
        XCTAssertTrue(try rowText(53, in: outline).contains("Target 251"))
        let evidence = try pager(at: 153, in: outline)
        XCTAssertFalse(try button("Previous", in: evidence).isEnabled)
        XCTAssertTrue(views(HostLabel.self, in: evidence).contains { $0.text == "150 entries" })
        try button("Next", in: evidence).performClick(nil)
        XCTAssertTrue(try rowText(53, in: outline).contains("Target 351"))
        XCTAssertFalse(try button("Next", in: pager(at: 103, in: outline)).isEnabled)
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 201"))
        try disclosureButton(at: 52, in: outline).performClick(nil)
        XCTAssertEqual(outline.numberOfRows, 53)
        XCTAssertFalse(outline.isItemExpanded(verification))
        XCTAssertEqual(outline.selectedRow, -1)
    }

    func testSelectableTextCanBeCopiedWithoutSelectingRows() throws {
        let overlay = HostConfirmationOverlayView(confirmation: try boardConfirmation(), requester: nil, respond: { _ in })
        let size = NSSize(width: 640, height: 520)
        let window = mount(overlay, size: size)
        defer { window.close() }
        window.contentMinSize = size
        window.makeKeyAndOrderFront(nil)
        overlay.layoutSubtreeIfNeeded()
        let outline = try XCTUnwrap(views(NSOutlineView.self, in: overlay).first)
        let board = try boardConfirmation()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let pasteboardAvailable = pasteboard.clearContents() > 0
        for text in ["3 packages", board.localizedMessage, "22.1.0 → 22.3.0"] {
            let label = try XCTUnwrap(views(HostLabel.self, in: overlay).first { $0.text == text })
            XCTAssertTrue(label.isSelectable)
            let field = try XCTUnwrap(label.subviews.first as? NSTextField)
            field.selectText(nil)
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: (text as NSString).length))
            XCTAssertEqual(outline.selectedRow, -1)
            if pasteboardAvailable {
                pasteboard.clearContents()
                // As Copy does: the field editor writes the legacy string type.
                XCTAssertTrue(editor.writeSelection(to: pasteboard, types: editor.writablePasteboardTypes))
                XCTAssertEqual(pasteboard.string(forType: .string), text)
            }
        }
        let item = try XCTUnwrap(outline.item(atRow: 1))
        XCTAssertEqual(outline.delegate?.outlineView?(outline, shouldSelectItem: item), false)
        try XCTSkipUnless(pasteboardAvailable, "Text selected in all three fields. The sandbox cannot open a pasteboard to verify copying.")
    }

    func testResizeAddsDisclosureScrollAndKeepsButtonsVisible() throws {
        let native = HostConfirmationOverlayView(confirmation: try paged(actions: 150), requester: nil, respond: { _ in })
        let window = mount(native, size: NSSize(width: 640, height: 520))
        defer { window.close() }
        XCTAssertEqual(views(NSScrollView.self, in: native).count, 2)
        window.setContentSize(NSSize(width: 440, height: 300))
        native.layoutSubtreeIfNeeded()
        let sheet = try XCTUnwrap(views(HostConfirmationSheetView.self, in: native).first)
        XCTAssertEqual(sheet.frame.width, 416)
        XCTAssertEqual(views(NSScrollView.self, in: native).count, 3)
        for name in ["Cancel", "Continue"] {
            let button = try button(name, in: native)
            XCTAssertTrue(native.bounds.contains(native.convert(button.bounds, from: button)))
        }
        assertLayoutIsDeterminate(native)
    }

    func testScrollingInShortOverlayReachesPagingControls() throws {
        let native = HostConfirmationOverlayView(confirmation: try paged(actions: 150), requester: nil, respond: { _ in })
        let window = mount(native, size: NSSize(width: 440, height: 120))
        defer { window.close() }
        let outline = try XCTUnwrap(views(NSOutlineView.self, in: native).first)
        let list = try XCTUnwrap(outline.enclosingScrollView)
        let disclosure = try XCTUnwrap(list.enclosingScrollView)
        let document = try XCTUnwrap(disclosure.documentView)
        XCTAssertGreaterThanOrEqual(disclosure.contentSize.height, 24)
        XCTAssertFalse(disclosure.contentView.documentVisibleRect.intersects(document.convert(list.bounds, from: list)))

        let listFrame = document.convert(list.bounds, from: list)
        disclosure.contentView.scroll(to: NSPoint(x: 0, y: listFrame.maxY - disclosure.contentSize.height))
        disclosure.reflectScrolledClipView(disclosure.contentView)
        let last = outline.numberOfRows - 1
        let rowFrame = outline.rect(ofRow: last)
        list.contentView.scroll(to: NSPoint(x: 0, y: rowFrame.maxY - list.contentSize.height))
        list.reflectScrolledClipView(list.contentView)
        native.layoutSubtreeIfNeeded()
        let controls = try XCTUnwrap(outline.view(atColumn: 0, row: last, makeIfNecessary: true))
        let next = try button("Next", in: controls)
        XCTAssertTrue(next.visibleRect.contains(next.bounds),
                      "Next: \(next.visibleRect), \(next.bounds), list: \(list.contentView.bounds), disclosure: \(disclosure.contentView.bounds)")
        next.performClick(nil)
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 101"))
    }

    private func compareOverlay(_ name: String, _ confirmation: HostConfirmation,
                                requester: HostConfirmationRequester? = nil, size: NSSize) throws {
        try eachAppearance { appearance, mode in
            let original = referenceOverlay(confirmation, requester: requester, size: size)
            let native = HostConfirmationOverlayView(confirmation: confirmation, requester: requester, respond: { _ in })
            let reference = mount(original, size: size, appearance: appearance)
            let window = mount(native, size: size, appearance: appearance)
            defer { reference.close(); window.close() }
            // Let SwiftUI finish configuring the outline column for disclosure rows.
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            original.layoutSubtreeIfNeeded()
            native.layoutSubtreeIfNeeded()
            let glass = try XCTUnwrap(views(HostGlassView.self, in: original).first)
            let sheet = try XCTUnwrap(views(HostConfirmationSheetView.self, in: native).first)
            assertEqual(native.convert(sheet.bounds, from: sheet), original.convert(glass.bounds, from: glass),
                        flipped: !original.isFlipped, height: size.height)
            for name in [localized("Cancel"), confirmation.localizedConfirmTitle] {
                let lhs = try button(name, in: original)
                let rhs = try button(name, in: native)
                assertEqual(native.convert(rhs.bounds, from: rhs), original.convert(lhs.bounds, from: lhs),
                            flipped: !original.isFlipped, height: size.height)
            }
            try compare("overlay/\(name)/\(mode)", original: original, native: native)
            assertLayoutIsDeterminate(native)
        }
    }

    private func referenceOverlay(_ confirmation: HostConfirmation, requester: HostConfirmationRequester?,
                                  size: NSSize) -> NSView {
        NSHostingView(rootView: HostConfirmationOverlay(confirmation: confirmation, requester: requester, respond: { _ in })
            .frame(width: size.width, height: size.height))
    }

    private func eachAppearance(_ run: (NSAppearance, String) throws -> Void) throws {
        let previous = NSApplication.shared.appearance
        defer { NSApp.appearance = previous }
        enableAccessibility()
        for (mode, name): (String, NSAppearance.Name) in [("light", .aqua), ("dark", .darkAqua)] {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            NSApp.appearance = appearance
            try run(appearance, mode)
        }
    }

    private func enableAccessibility() {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
    }

    private func compare(_ id: String, original: NSView, native: NSView) throws {
        original.layoutSubtreeIfNeeded()
        native.layoutSubtreeIfNeeded()
        let delta = NSSize(width: abs(original.bounds.width - native.bounds.width),
                           height: abs(original.bounds.height - native.bounds.height))
        XCTAssertLessThanOrEqual(delta.width, 0.5, id)
        XCTAssertLessThanOrEqual(delta.height, 0.5, id)
        let images = try [render(original), render(native)]
        let pixels = try BoardPixelDifference(images[0], images[1])
        let metrics = String(format: "TWIN %@ Δ %.2f×%.2f pt, %.3f%% changed, largest %.0f pt\n",
                             id, delta.width, delta.height, pixels.changedRatio * 100, pixels.largestRegion)
        FileHandle.standardOutput.write(Data(metrics.utf8))
        XCTAssertTrue(pixels.passes, id)
        let dumps = [accessibilityDump(of: original), accessibilityDump(of: native)]
        let differences = BoardAccessibilityDifference.compare(
            comparisonDump(dumps[0], root: original), comparisonDump(dumps[1], root: native)
        )
        XCTAssertTrue(differences.isEmpty, "\(id): \(differences.prefix(20).joined(separator: "; "))")
        if let path = ProcessInfo.processInfo.environment["SPINNET_TWIN_ARTIFACT_DIR"] {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let stem = id.replacingOccurrences(of: "/", with: "-")
            for (index, kind) in ["swiftui", "appkit"].enumerated() {
                try images[index].representation(using: .png, properties: [:])?
                    .write(to: directory.appendingPathComponent("\(stem)-\(kind).png"))
                try dumps[index].write(to: directory.appendingPathComponent("\(stem)-\(kind).ax.txt"),
                                       atomically: true, encoding: .utf8)
            }
        }
    }

    /// SwiftUI estimates the unmeasured outline rows at 24 points each.
    /// Check all their roles and words, and compare frames of rendered rows.
    private func comparisonDump(_ dump: String, root: NSView) -> String {
        guard let outline = views(NSOutlineView.self, in: root).first else { return dump }
        let rect = outline.visibleRect
        let detailsClipped = root.bounds.height == 120 && rect.isEmpty
        let bounds = root.convert(rect, from: outline)
        let top = root.isFlipped ? bounds.minY : root.bounds.maxY - bounds.maxY
        let bottom = top + bounds.height
        var inRows = false
        return dump.split(separator: "\n").map { line in
            if line.hasPrefix("AXOutline") { inRows = true }
            if line.hasPrefix("AXColumn") { inRows = false }
            guard let suffix = line.range(of: " @", options: .backwards) else { return String(line) }
            // The minimum-height overlay clips the whole disclosure at rest.
            if detailsClipped, line.hasPrefix("AXStaticText"), !line.contains(localized("Spinnet asks")) {
                return String(line[..<suffix.lowerBound])
            }
            guard inRows else { return String(line) }
            let coords = line[suffix.upperBound...].split(separator: ",").compactMap { Double($0) }
            guard coords.count == 4, bounds.isEmpty || coords[1] >= bottom || coords[1] + coords[3] <= top else {
                return String(line)
            }
            return String(line[..<suffix.lowerBound])
        }.joined(separator: "\n")
    }

    private func mount(_ view: NSView, size: NSSize, appearance: NSAppearance? = nil) -> NSWindow {
        let rect = NSRect(origin: .zero, size: size)
        view.frame = rect
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func assertEqual(_ native: NSRect, _ original: NSRect, flipped: Bool, height: CGFloat,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(native.minX, original.minX, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(native.minY, flipped ? height - original.maxY : original.minY, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(native.width, original.width, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(native.height, original.height, accuracy: 0.5, file: file, line: line)
    }

    private func assertLayoutIsDeterminate(_ view: NSView) {
        if view is HostView || view is HostLabel || view is NSControl {
            XCTAssertFalse(view.hasAmbiguousLayout, "\(type(of: view))")
        }
        view.subviews.forEach(assertLayoutIsDeterminate)
    }

    private func views<View: NSView>(_ type: View.Type, in root: NSView) -> [View] {
        ((root as? View).map { [$0] } ?? []) + root.subviews.flatMap { views(type, in: $0) }
    }

    private func button(_ title: String, in root: NSView) throws -> NSButton {
        try XCTUnwrap(views(NSButton.self, in: root).first { $0.title == title })
    }

    private func activePanel(excluding reference: NSPanel? = nil) throws -> ConfirmationNSPanel {
        try XCTUnwrap(NSApp.windows.compactMap { $0 as? ConfirmationNSPanel }.first { $0 !== reference && $0.isVisible })
    }

    private func rowText(_ row: Int, in outline: NSOutlineView) throws -> [String] {
        let cell = try XCTUnwrap(outline.view(atColumn: 0, row: row, makeIfNecessary: true))
        return views(HostLabel.self, in: cell).map(\.text)
    }

    private func pager(at row: Int, in outline: NSOutlineView) throws -> NSView {
        outline.scrollRowToVisible(row)
        outline.layoutSubtreeIfNeeded()
        return try XCTUnwrap(outline.view(atColumn: 0, row: row, makeIfNecessary: true))
    }

    private func disclosureButton(at row: Int, in outline: NSOutlineView) throws -> NSButton {
        outline.scrollRowToVisible(row)
        outline.layoutSubtreeIfNeeded()
        let view = try XCTUnwrap(outline.rowView(atRow: row, makeIfNecessary: true))
        return try XCTUnwrap(views(NSButton.self, in: view).first)
    }

    private func sendKey(_ characters: String, code: UInt16, to panel: NSPanel) throws {
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: panel.windowNumber, context: nil, characters: characters,
                                                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        panel.sendEvent(key)
    }
}
