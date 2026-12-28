import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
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

    func testPagingControlsKeepTheEntryCountInsideTheCard() throws {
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
            XCTAssertLessThanOrEqual(cell.bounds.width, HostStyle.confirmationWidth(for: confirmation) - 40)
            if entries.frame.minY > next.frame.maxY {
                XCTAssertEqual(entries.frame.minX, previous.frame.minX)
            } else {
                XCTAssertGreaterThanOrEqual(entries.frame.minX, next.frame.maxX)
            }
            XCTAssertLessThanOrEqual(next.frame.maxX, cell.bounds.maxX)
            XCTAssertLessThanOrEqual(entries.frame.maxX, cell.bounds.maxX)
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
                    let presenter = HostConfirmationPanel(keyWindow: { nil })
                    let dismiss = presenter.confirm(confirmation, for: action) { _ in XCTFail("Unexpected answer") }
                    defer { dismiss() }
                    let native = try activePanel()
                    let content = try XCTUnwrap(native.contentView)
                    content.layoutSubtreeIfNeeded()
                    let sheet = try XCTUnwrap(views(HostConfirmationSheetView.self, in: content).first)
                    XCTAssertEqual(sheet.frame.minY, 0, accuracy: 0.5)
                    XCTAssertGreaterThan(content.fittingSize.height, 0)
                    XCTAssertEqual(native.accessibilityLabel(), confirmation.localizedTitle)
                    try assertConfirmation(confirmation, in: content, id: "\(name)/\(mode)")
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
        let fresh = HostConfirmationOverlayView(confirmation: confirmation, requester: nil, respond: { _ in })
        let window = mount(fresh, size: size, appearance: dark)
        defer { window.close() }
        let difference = try BoardPixelDifference(render(fresh), render(overlay))
        XCTAssertTrue(difference.passes)
        XCTAssertEqual(BoardAccessibilityDifference.compare(accessibilityDump(of: fresh), accessibilityDump(of: overlay)), [])
    }

    func testFloatingButtonsAndKeysAnswerOnce() throws {
        let action = try PluginViewHarness().action()
        let presenter = HostConfirmationPanel(keyWindow: { nil })
        let undoable = HostConfirmation(title: .verbatim("Quit Notes?"), message: [], confirmTitle: .verbatim("Continue"),
                                        isDestructive: true, usesRefusedFill: false)
        let presses: [(HostConfirmation, HostConfirmationAnswer?, (ConfirmationNSPanel) throws -> Void)] = [
            (simple, nil, { try self.sendKey("\r", code: 36, to: $0) }),
            (undoable, .confirmed, { try self.sendKey("\r", code: 36, to: $0) }),
            (simple, .declined, { try self.sendKey("\u{1B}", code: 53, to: $0) }),
            (undoable, .declined, { try self.sendKey("\u{1B}", code: 53, to: $0) }),
            (simple, .declined, { try self.button("Cancel", in: XCTUnwrap($0.contentView)).performClick(nil) }),
            (simple, .confirmed, { try self.button("Continue", in: XCTUnwrap($0.contentView)).performClick(nil) }),
            (simple, nil, { panel in
                let confirm = try self.button("Continue", in: XCTUnwrap(panel.contentView))
                XCTAssertTrue(panel.makeFirstResponder(confirm))
                XCTAssertTrue(panel.firstResponder === confirm)
                try self.sendKey("\r", code: 36, to: panel)
            })
        ]
        for (confirmation, answer, press) in presses {
            var answers: [HostConfirmationAnswer] = []
            let dismiss = presenter.confirm(confirmation, for: action) { answers.append($0) }
            defer { dismiss() }
            let panel = try activePanel()
            try press(panel)
            XCTAssertEqual(answers, answer.map { [$0] } ?? [])
            XCTAssertEqual(panel.isVisible, answer == nil)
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

    func testChangingPageShowsTheFirstEntryClearOfTheFade() throws {
        let overlay = HostConfirmationOverlayView(confirmation: try paged(actions: 250), requester: nil, respond: { _ in })
        let window = mount(overlay, size: NSSize(width: 640, height: 520))
        defer { window.close() }
        let outline = try XCTUnwrap(views(NSOutlineView.self, in: overlay).first)
        let list = try XCTUnwrap(outline.enclosingScrollView as? HostScrollView)
        let last = outline.numberOfRows - 1
        outline.scrollRowToVisible(last)
        XCTAssertGreaterThan(list.documentVisibleRect.minY, outline.rect(ofRow: 1).maxY)
        try button("Next", in: pager(at: last, in: outline)).performClick(nil)
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 101"))
        let shown = list.documentVisibleRect
        XCTAssertTrue(shown.minY <= 0 || shown.minY + list.fadeLength <= outline.rect(ofRow: 1).minY, "\(shown)")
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
                XCTAssertTrue(editor.writeSelection(to: pasteboard, types: editor.writablePasteboardTypes))
                XCTAssertEqual(pasteboard.string(forType: .string), text)
            }
        }
        let item = try XCTUnwrap(outline.item(atRow: 1))
        XCTAssertEqual(outline.delegate?.outlineView?(outline, shouldSelectItem: item), false)
        try XCTSkipUnless(pasteboardAvailable, "Text selected in all three fields. The sandbox cannot open a pasteboard to verify copying.")
    }

    func testTheSheetIs372WideAnd480WithDetails() throws {
        let plain = HostConfirmation(title: "Quit Notes?", message: "", confirmTitle: "Quit", isDestructive: true)
        XCTAssertEqual(HostStyle.confirmationWidth(for: plain), 372)
        let detailed = try paged(actions: 3)
        XCTAssertNotNil(detailed.details)
        XCTAssertEqual(HostStyle.confirmationWidth(for: detailed), 480)
        let native = HostConfirmationOverlayView(confirmation: detailed, requester: nil, respond: { _ in })
        let window = mount(native, size: NSSize(width: 800, height: 600))
        defer { window.close() }
        native.layoutSubtreeIfNeeded()
        XCTAssertEqual(try XCTUnwrap(views(HostConfirmationSheetView.self, in: native).first).frame.width, 480)
    }

    func testResizeAddsDisclosureScrollAndKeepsButtonsVisible() throws {
        let native = HostConfirmationOverlayView(confirmation: try paged(actions: 150), requester: nil, respond: { _ in })
        let window = mount(native, size: NSSize(width: 640, height: 520))
        defer { window.close() }
        XCTAssertEqual(views(NSScrollView.self, in: native).count, 2)
        window.setContentSize(NSSize(width: 440, height: 300))
        native.layoutSubtreeIfNeeded()
        let sheet = try XCTUnwrap(views(HostConfirmationSheetView.self, in: native).first)
        XCTAssertEqual(sheet.frame.width, 440 - 24, "480 with details, inside the narrower panel")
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
        next.scrollToVisible(next.bounds)
        list.scrollToVisible(list.convert(next.bounds, from: next))
        native.layoutSubtreeIfNeeded()
        XCTAssertTrue(next.visibleRect.contains(next.bounds),
                      "Next: \(next.visibleRect), \(next.bounds), list: \(list.contentView.bounds), disclosure: \(disclosure.contentView.bounds)")
        next.performClick(nil)
        XCTAssertTrue(try rowText(1, in: outline).contains("Target 101"))
    }

    private func compareOverlay(_ name: String, _ confirmation: HostConfirmation,
                                requester: HostConfirmationRequester? = nil, size: NSSize) throws {
        try eachAppearance { appearance, mode in
            let native = HostConfirmationOverlayView(confirmation: confirmation, requester: requester, respond: { _ in })
            let window = mount(native, size: size, appearance: appearance)
            defer { window.close() }
            native.layoutSubtreeIfNeeded()
            XCTAssertEqual(native.bounds.size, size)
            assertLayoutIsDeterminate(native)
            try assertConfirmation(confirmation, in: native, id: "overlay/\(name)/\(mode)")
            if let requester {
                XCTAssertTrue(accessibilityDump(of: native).contains(requester.name))
            }
        }
    }

    private func assertConfirmation(_ confirmation: HostConfirmation, in view: NSView, id: String) throws {
        let dump = accessibilityDump(of: view)
        assertControlsAreNamed(in: view, "Host Confirmation")
        XCTAssertTrue(dump.contains(confirmation.localizedTitle), id)
        XCTAssertTrue(dump.contains(String(confirmation.localizedMessage.prefix(90))), id)
        XCTAssertTrue(views(HostLabel.self, in: view).contains { $0.text == confirmation.localizedMessage }, id)
        for name in [localized("Cancel"), confirmation.localizedConfirmTitle] {
            let button = try button(name, in: view)
            XCTAssertTrue(view.bounds.contains(view.convert(button.bounds, from: button)), id)
            XCTAssertTrue(dump.contains(name), id)
        }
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

    private func mount(_ view: NSView, size: NSSize, appearance: NSAppearance? = nil) -> NSWindow {
        let rect = NSRect(origin: .zero, size: size)
        view.frame = rect
        let window = HostWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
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
