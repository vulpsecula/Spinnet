import AppKit
import SpinnetCore
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginViewBehaviorTests: XCTestCase {
    // MARK: - Sizing, filling, minimum height, and no SwiftUI hosting

    // Regression: the insertion target line's divider was one pixel thick,
    // half a point thinner than SwiftUI's Divider on a 2x screen.
    func testTargetLineIsAsTallAsSwiftUIsAtTheScreensScale() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 100), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let original = NSHostingView(rootView: PluginFrameTargetLine(line: "Inserts into Notes").frame(width: 440))
        let line = PluginFrameTargetLineView()
        line.text = "Inserts into Notes"
        window.contentView?.addSubview(original)
        window.contentView?.addSubview(line)
        XCTAssertEqual(line.size(forWidth: 440).height, original.fittingSize.height,
                       "at \(window.backingScaleFactor)x")
    }

    func testPanelFollowsSizeUntilUserSizesThenDetailFillsAndMinimumHeightMatchesSwiftUI() throws {
        let descriptions: [JSONValue] = [
            PluginViewHarness.form(title: "Simple", fields: [
                .object(["key": .string("a"), "kind": .string("text"), "title": .string("A")])
            ]),
            PluginViewHarness.detail(sections: [
                .object(["id": .string("s1"), "title": .string("One"), "text": .string("Short text.")]),
                .object(["id": .string("s2"), "title": .string("Two"), "text": .string("More text.")])
            ], actions: [.object(["id": .string("go"), "title": .string("Go")])])
        ]

        for description in descriptions {
            let swiftHarness = try PluginViewHarness()
            try swiftHarness.present(description)
            let swiftModel = try XCTUnwrap(swiftHarness.windows.model(for: swiftHarness.pluginID))
            let swiftFill = PluginPanelFill()
            var swiftMinimum: CGFloat = 0
            swiftFill.onMinimumHeight = { swiftMinimum = $0 }
            let original = NSHostingController(rootView: PluginPanelRoot(fill: swiftFill, content: PluginViewContent(model: swiftModel)))
            original.stopSizingWindow()
            let oldWindow = window(containing: original.view)
            defer { oldWindow.close() }
            original.view.layoutSubtreeIfNeeded()
            settle()

            let harness = try PluginViewHarness()
            try harness.present(description)
            let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
            let fill = PluginPanelFill()
            var reportedSizes: [NSSize] = []
            var reportedMinimum: CGFloat = 0
            fill.onContentSize = { reportedSizes.append($0) }
            fill.onMinimumHeight = { reportedMinimum = $0 }
            let controller = PluginViewViewController(model: model, fill: fill)
            let newWindow = window(containing: controller.view)
            defer { newWindow.close() }
            controller.view.layoutSubtreeIfNeeded()
            settle()

            XCTAssertFalse(descendants(controller.view).contains { String(describing: type(of: $0)).contains("NSHosting") })
            XCTAssertEqual(reportedMinimum, swiftMinimum, accuracy: 0.5)
            XCTAssertEqual(reportedMinimum, 0)
            XCTAssertEqual(try XCTUnwrap(reportedSizes.last).width, PluginViewPanelWindow.width, accuracy: 0.5)

            reportedSizes.removeAll()
            fill.fillsPanel = true
            newWindow.setContentSize(NSSize(width: 620, height: 520))
            controller.view.layoutSubtreeIfNeeded()
            settle()
            XCTAssertTrue(reportedSizes.isEmpty, "Filling panel stops reporting natural content sizes")

            let root = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginViewComponentView }.first)
            XCTAssertEqual(root.frame.size, controller.view.bounds.size)
            if let detail = descendants(controller.view).compactMap({ $0 as? PluginViewDetailView }).first, !detail.isHidden {
                XCTAssertGreaterThan(detail.frame.height, 200, "Detail expands to take the height left")
            }
        }
    }

    func testRealPanelFollowsContentChangesUntilResized() throws {
        let harness = try PluginViewHarness()
        let short = PluginViewHarness.detail(sections: [
            .object(["id": .string("preview"), "title": .string("Preview"), "text": .string("Ready.")])
        ])
        let longer = PluginViewHarness.detail(sections: [
            .object(["id": .string("preview"), "title": .string("Preview"),
                     "text": .string(String(repeating: "A preview long enough to grow the Detail. ", count: 20))])
        ])
        try harness.present(short)
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let window = PluginViewPanelWindow(model: model)
        window.resizing = PluginPageResizing(minimumWidth: 440, minimumHeight: 120)
        let screen = NSRect(x: -1440, y: -900, width: 2880, height: 1800)
        window.screens = { [PluginPanelScreen(frame: screen, visible: screen)] }
        window.show(near: NSPoint(x: 500, y: 700))
        defer { window.close() }

        let content = try XCTUnwrap(window.contentView)
        // Without a screen, AppKit clamps shown windows to their minimum.
        // Ordering out keeps the same real panel and lets frame changes apply.
        content.window?.orderOut(nil)
        settle()
        let initial = window.geometry.frame
        let detail = try XCTUnwrap(descendants(content).compactMap { $0 as? PluginViewDetailView }.first)
        XCTAssertFalse(window.panelSnapshot.fills)
        try harness.present(longer)
        settle()
        XCTAssertGreaterThan(window.geometry.frame.height, initial.height)
        XCTAssertEqual(window.geometry.frame.maxY, initial.maxY, accuracy: 0.5)

        let resized = NSRect(x: initial.minX, y: initial.maxY - 420, width: 600, height: 420)
        window.simulateUserResize(to: resized)
        settle()
        content.layoutSubtreeIfNeeded()
        XCTAssertTrue(window.panelSnapshot.fills)
        XCTAssertEqual(window.geometry.frame, resized)
        XCTAssertGreaterThan(detail.frame.height, 250)
        XCTAssertEqual(detail.frame.width, resized.width - 28, accuracy: 0.5)

        try harness.present(short)
        settle()
        XCTAssertTrue(descendants(content).contains { $0 === detail })
        XCTAssertEqual(window.geometry.frame, resized)

        // Presenting a taller form must not override the user's chosen height.
        let tallForm = PluginViewHarness.form(title: "Tall", fields: (0..<8).map {
            .object(["key": .string("f\($0)"), "kind": .string("text"), "title": .string("Field \($0)")])
        })
        try harness.present(tallForm)
        settle()
        XCTAssertEqual(window.geometry.frame, resized)
    }

    func testChoiceKeepsDistinctValuesWithTheSameTitle() throws {
        let harness = try PluginViewHarness()
        try harness.present(PluginViewHarness.form(title: "Format", fields: [
            .object(["key": .string("format"), "kind": .string("choice"), "title": .string("Format"),
                     "choices": .array([.string("first"), .string("second")]),
                     "choice_titles": .array([.string("Same title"), .string("Same title")])])
        ]))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let controller = PluginViewViewController(model: model, fill: PluginPanelFill())
        let host = window(containing: controller.view)
        defer { host.close() }
        let popUp = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginViewPopUpButton }.first)
        XCTAssertEqual(popUp.itemTitles, ["Same title", "Same title"])
        popUp.selectItem(at: 1)
        popUp.sendAction(popUp.action, to: popUp.target)
        XCTAssertEqual(model.values["format"], .string("second"))
    }

    // MARK: - Focus and Tab

    func testInitialFocusAndTabNavigationThroughTextAndMultilineFields() throws {
        let harness = try PluginViewHarness()
        try harness.present(.object([
            "title": .string("Fields"),
            "form": .object([
                "fields": .array([
                    .object(["key": .string("flag"), "kind": .string("toggle"), "title": .string("Flag")]),
                    .object(["key": .string("pick"), "kind": .string("choice"), "title": .string("Pick"),
                             "choices": .array([.string("a"), .string("b")])]),
                    .object(["key": .string("first"), "kind": .string("text"), "title": .string("First")]),
                    .object(["key": .string("notes"), "kind": .string("multiline_text"), "title": .string("Notes")]),
                    .object(["key": .string("last"), "kind": .string("text"), "title": .string("Last")])
                ])
            ])
        ]))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let fill = PluginPanelFill()
        let controller = PluginViewViewController(model: model, fill: fill)
        let host = window(containing: controller.view)
        defer { host.close() }
        controller.view.layoutSubtreeIfNeeded()

        let textBoxes = descendants(controller.view).compactMap { $0 as? PluginViewTextFieldBoxView }
        let multiline = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? ConfigurationTextEditorView }.first)
        XCTAssertEqual(textBoxes.count, 2)
        XCTAssertTrue(isFocused(textBoxes[0].textField, in: host), "First non-toggle, non-choice field is focused on open")

        let firstEditor = try XCTUnwrap(textBoxes[0].textField.currentEditor() as? NSTextView)
        XCTAssertTrue(textBoxes[0].control(textBoxes[0].textField, textView: firstEditor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        XCTAssertTrue(host.firstResponder === multiline.textView, "Tab moves to the multi-line editor, got \(String(describing: host.firstResponder))")

        // Tab inside the multi-line editor moves focus instead of inserting a tab.
        multiline.textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(multiline.textView.string, "")
        XCTAssertTrue(isFocused(textBoxes[1].textField, in: host), "Tab in multi-line editor moves to next field, got \(String(describing: host.firstResponder))")
    }

    // MARK: - Return and Command-Return submission

    func testReturnAndCommandReturnSubmitAndSubmitButtonIsNotDefault() throws {
        let harness = try PluginViewHarness()
        func formView(submitsOnReturn: Bool) -> JSONValue {
            var form: [String: JSONValue] = [
                "fields": .array([
                    .object(["key": .string("line"), "kind": .string("text"), "title": .string("Line")]),
                    .object(["key": .string("body"), "kind": .string("multiline_text"), "title": .string("Body")])
                ]),
                "submit_on_return": .bool(submitsOnReturn)
            ]
            if !submitsOnReturn { form["submit_title"] = .string("Send") }
            return .object(["title": .string("Form"), "form": .object(form)])
        }

        // Case 1: submits_on_return = false (has submit button)
        try harness.present(formView(submitsOnReturn: false))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let fill = PluginPanelFill()
        let controller = PluginViewViewController(model: model, fill: fill)
        let host = window(containing: controller.view)
        defer { host.close() }
        controller.view.layoutSubtreeIfNeeded()

        let submitButton = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginActionButton }
            .first { $0.title == "Send" })
        XCTAssertEqual(submitButton.keyEquivalent, "", "Submit button must never be the window default button")

        let textBox = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginViewTextFieldBoxView }.first)
        let editor = try XCTUnwrap(textBox.textField.currentEditor() as? NSTextView)
        XCTAssertTrue(textBox.control(textBox.textField, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(harness.events.count, 1)
        guard case .submitted = harness.events.last?.event else { return XCTFail("Expected submitted") }
        harness.finishEvent(with: .null)

        // Multi-line Return inserts a newline when submitsOnReturn is false.
        let multiline = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? ConfigurationTextEditorView }.first)
        XCTAssertTrue(host.makeFirstResponder(multiline.textView))
        multiline.textView.insertNewline(nil)
        XCTAssertEqual(multiline.textView.string, "\n")

        // ⌘↩ submits even when submitsOnReturn is false.
        let submittedBefore = harness.events.filter {
            if case .submitted = $0.event { return true }
            return false
        }.count
        let cmdReturn = try keyEvent("\r", modifiers: .command, in: host)
        XCTAssertTrue(controller.view.performKeyEquivalent(with: cmdReturn))
        harness.finishEvent(with: .null) // finish coalesced fieldChanged if any
        let submittedAfter = harness.events.filter {
            if case .submitted = $0.event { return true }
            return false
        }.count
        XCTAssertEqual(submittedAfter, submittedBefore + 1)

        // Case 2: submits_on_return = true (no submit button, multi-line Return submits, ⌘↩ submits)
        let harness2 = try PluginViewHarness()
        try harness2.present(formView(submitsOnReturn: true))
        let model2 = try XCTUnwrap(harness2.windows.model(for: harness2.pluginID))
        let controller2 = PluginViewViewController(model: model2, fill: PluginPanelFill())
        let host2 = window(containing: controller2.view)
        defer { host2.close() }
        controller2.view.layoutSubtreeIfNeeded()

        XCTAssertTrue(descendants(controller2.view).compactMap { $0 as? PluginActionButton }.isEmpty)
        let multiline2 = try XCTUnwrap(descendants(controller2.view).compactMap { $0 as? ConfigurationTextEditorView }.first)
        XCTAssertTrue(host2.makeFirstResponder(multiline2.textView))
        multiline2.textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(harness2.events.count, 1)
        guard case .submitted = harness2.events.last?.event else { return XCTFail("Expected submitted from multiline Return") }
        harness2.finishEvent(with: .null)

        XCTAssertTrue(controller2.view.performKeyEquivalent(with: try keyEvent("\r", modifiers: .command, in: host2)))
        XCTAssertEqual(harness2.events.count, 2)
        guard case .submitted = harness2.events.last?.event else { return XCTFail("Expected submitted from ⌘↩") }
    }

    // MARK: - Actions, settings, swap, copy, link

    func testActionsShortcutsSettingsSwapCopyAndLinksReachModel() throws {
        let harness = try PluginViewHarness()
        try harness.present(.object([
            "title": .string("Workspace"),
            "settings": .array([
                .object(["key": .string("shout")]),
                .object(["key": .string("from"), "swap_with": .string("into")]),
                .object(["key": .string("into")])
            ]),
            "detail": .object(["sections": .array([
                .object(["id": .string("s1"), "title": .string("Guide"),
                         "text": .string("Open [docs](https://example.com/docs)")])
            ])]),
            "actions": .array([
                .object(["id": .string("primary"), "title": .string("Primary")]),
                .object(["id": .string("secondary"), "title": .string("Secondary"), "shortcut": .string("cmd+k")])
            ])
        ]))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let controller = PluginViewViewController(model: model, fill: PluginPanelFill())
        let host = window(containing: controller.view)
        defer { host.close() }
        controller.view.layoutSubtreeIfNeeded()

        // First action without a form is the default button (Return).
        let buttons = descendants(controller.view).compactMap { $0 as? PluginActionButton }
        XCTAssertEqual(buttons.count, 2)
        XCTAssertEqual(buttons[0].keyEquivalent, "\r")
        XCTAssertEqual(buttons[1].keyEquivalent, "")

        XCTAssertTrue(controller.view.performKeyEquivalent(with: try keyEvent("\r", modifiers: [], in: host)))
        XCTAssertEqual(harness.events.last?.event, .actionChosen("primary"))
        harness.finishEvent(with: .null)

        XCTAssertTrue(controller.view.performKeyEquivalent(with: try keyEvent("k", modifiers: .command, in: host)))
        XCTAssertEqual(harness.events.last?.event, .actionChosen("secondary"))
        harness.finishEvent(with: .null)

        // Setting toggle change.
        let toggle = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? NSButton }
            .first { $0.title == "Shout" })
        toggle.performClick(nil)
        XCTAssertEqual(harness.stored["shout"], .bool(true))
        harness.finishEvent(with: .null)

        // Setting choice change.
        let popUps = descendants(controller.view).compactMap { $0 as? PluginViewPopUpButton }
        XCTAssertEqual(popUps.count, 2)
        popUps[0].selectItem(at: 2) // French ("fr")
        popUps[0].sendAction(popUps[0].action, to: popUps[0].target)
        XCTAssertEqual(harness.stored["from"], .string("fr"))
        harness.finishEvent(with: .null)

        // Swap button.
        let swap = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginViewSymbolButton }
            .first { $0.accessibilityLabel() == "Swap From and Into" })
        swap.performClick(nil)
        XCTAssertEqual(harness.stored["from"], .string("de"))
        XCTAssertEqual(harness.stored["into"], .string("fr"))
        harness.finishEvent(with: .null)

        // Section copy button.
        let copy = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginViewSymbolButton }
            .first { $0.accessibilityLabel() == "Copy Guide" })
        copy.performClick(nil)
        XCTAssertEqual(harness.copied, ["Open docs"])

        // Markdown link opens through model.open(_:).
        let link = try XCTUnwrap(descendants(controller.view).flatMap { $0.accessibilityChildren() ?? [] }
            .compactMap { $0 as? NSAccessibilityElement }.first { $0.accessibilityRole() == .link })
        XCTAssertTrue(link.accessibilityPerformPress())
        XCTAssertEqual(harness.opened, [URL(string: "https://example.com/docs")])
    }

    // MARK: - Accent preservation and editing / marked text protection

    func testAccentChangeKeepsFieldFocusCaretAndProtectsTypedOrMarkedText() throws {
        let harness = try PluginViewHarness()
        func view(value: String, accent: String?, status: String?) -> JSONValue {
            var field: [String: JSONValue] = [
                "key": .string("query"), "kind": .string("text"), "title": .string("Query"), "value": .string(value)
            ]
            if let accent { field["accent"] = .string(accent) }
            if let status { field["status"] = .string(status) }
            return PluginViewHarness.form(title: "Check", fields: [.object(field)])
        }

        try harness.present(view(value: "hello", accent: nil, status: nil))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        let controller = PluginViewViewController(model: model, fill: PluginPanelFill())
        let host = window(containing: controller.view)
        defer { host.close() }
        controller.view.layoutSubtreeIfNeeded()

        let box = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginViewTextFieldBoxView }.first)
        let field = box.textField
        XCTAssertTrue(isFocused(field, in: host))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.string = "hello world"
        editor.selectedRange = NSRange(location: 5, length: 0)

        // Accent change + model update with different text while editing keeps identity, text, focus, and caret.
        try harness.present(view(value: "server-reset", accent: "green", status: "Looks good"))
        settle()
        let boxAfter = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginViewTextFieldBoxView }.first)
        XCTAssertTrue(boxAfter === box, "Accent change must not replace the field container")
        XCTAssertTrue(boxAfter.textField === field, "Accent change must not replace the NSTextField")
        XCTAssertTrue(isFocused(field, in: host), "Accent change keeps focus")
        XCTAssertEqual(editor.string, "hello world", "Text being edited is never overwritten")
        XCTAssertEqual(editor.selectedRange, NSRange(location: 5, length: 0), "Caret position is preserved")
        XCTAssertEqual(box.box.accent, .green)

        // Marked text (IME composition) is also never overwritten.
        editor.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0), replacementRange: NSRange(location: 5, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        try harness.present(view(value: "another", accent: "orange", status: "Composing"))
        settle()
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(editor.string, "hellonihao world")

        // Clicking the status line focuses the field.
        controller.view.layoutSubtreeIfNeeded()
        XCTAssertTrue(host.makeFirstResponder(nil))
        XCTAssertFalse(isFocused(field, in: host))
        let status = try XCTUnwrap(box.subviews.compactMap { $0 as? HostLabel }.first)
        XCTAssertFalse(status.isHidden)
        XCTAssertGreaterThan(status.frame.height, 0)
        let statusCenter = status.convert(NSPoint(x: status.bounds.midX, y: status.bounds.midY), to: nil)
        let down = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: statusCenter, modifierFlags: [],
                                                    timestamp: 0, windowNumber: host.windowNumber, context: nil,
                                                    eventNumber: 1, clickCount: 1, pressure: 1))
        let hit = try XCTUnwrap(host.contentView?.superview?.hitTest(statusCenter))
        XCTAssertTrue(hit === box, "Expected status click to hit field box, got \(hit)")
        hit.mouseDown(with: down)
        XCTAssertTrue(isFocused(field, in: host), "Clicking the status line focuses the text field")
    }

    // MARK: - Announcements and toast settle motion

    func testToastAndInsertionErrorsAreAnnouncedAndToastUsesSettleMotion() throws {
        let tracker = InsertionTargetTracker(environment: .init(
            frontmost: { InsertionTargetApp(processIdentifier: 99, bundleIdentifier: "com.apple.Notes", launchDate: nil, name: "Notes") },
            ownProcessIdentifier: 1,
            focusedElement: { _ in nil },
            isRunning: { _ in true },
            observeActivation: { _ in NSObject() }
        ))
        let harness = try PluginViewHarness(insertionTargets: tracker, declaresHostOperations: true)
        harness.grants = []
        try harness.present(.object([
            "title": .string("Insert"),
            "shows_insertion_target": .bool(true),
            "actions": .array([
                .object(["title": .string("Insert"), "perform": .string("selection.replace"), "text": .string("hi")])
            ])
        ]))
        let model = try XCTUnwrap(harness.windows.model(for: harness.pluginID))
        var announcements: [String] = []
        let view = PluginViewComponentView(model: model, fill: PluginPanelFill()) { announcements.append($0) }
        let host = window(containing: view)
        defer { host.close() }
        view.layoutSubtreeIfNeeded()

        let toastView = try XCTUnwrap(descendants(view).compactMap { $0 as? PluginFrameToastView }.first)
        let chip = try XCTUnwrap(toastView.subviews.first)

        model.showToast("Saved")
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(announcements, ["Saved"])
        XCTAssertEqual(toastView.text, "Saved")
        XCTAssertNotNil(chip.layer?.animation(forKey: "visibility"))

        // Dismiss toast with settle motion.
        harness.scheduled.last?.1()
        view.layoutSubtreeIfNeeded()
        XCTAssertNil(toastView.text)
        XCTAssertEqual(announcements, ["Saved"])
        XCTAssertNotNil(chip.layer?.animation(forKey: "visibility"))

        // Error while showing insertion targets is announced.
        model.choose(model.description.actions[0])
        settle()
        XCTAssertEqual(announcements.count, 2)
        XCTAssertEqual(announcements.last, model.error?.message)
    }

    // MARK: - Helpers

    private func isFocused(_ field: NSTextField, in window: NSWindow) -> Bool {
        if window.firstResponder === field { return true }
        if let editor = window.firstResponder as? NSTextView, editor.delegate as? NSTextField === field { return true }
        return false
    }

    private func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private func window(containing view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: PluginViewPanelWindow.width, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        return window
    }

    private func keyEvent(_ characters: String, modifiers: NSEvent.ModifierFlags, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: characters,
                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 36))
    }

    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
}
