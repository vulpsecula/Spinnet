import AppKit
import SpinnetCore
import XCTest
import SpinnetTestSupport
@testable import SpinnetHost

final class PluginPagePanelTests: XCTestCase {
    private var harness: PageHarness!
    private var window: PluginViewPanelWindow!

    override func setUpWithError() throws {
        _ = NSApplication.shared
        harness = try PageHarness()
    }

    override func tearDown() {
        window?.close()
        window = nil
    }

    private var model: PluginPageModel { harness.windows.pageModel(for: PageHarness.pluginID)! }

    private func show(_ page: JSONValue, appKitInitialFocus: String? = nil) throws {
        try harness.open(page)
        window = PluginViewPanelWindow(pageModel: model)
        let model = self.model
        window.onUserClose = { model.close() }
        if let appKitInitialFocus {
            window.contentView?.layoutSubtreeIfNeeded()
            panel.initialFirstResponder = try XCTUnwrap(model.focusTarget(appKitInitialFocus))
        }
        window.show(near: NSPoint(x: 500, y: 700))
        settle()
    }

    private func settle(_ seconds: TimeInterval = 0.15) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The real collection's first layout may request a different window
    /// than the opening page carries. Answer it before testing user input.
    private func settleInitialRanges(marked: Set<Int> = []) throws {
        let deadline = Date().addingTimeInterval(2)
        repeat {
            try harness.answerRanges(marked: marked)
            settle(0.02)
            if !model.session.isPending(where: { if case .loadRange = $0 { return true }; return false }) { return }
        } while Date() < deadline
        XCTFail("Initial collection range did not settle")
    }

    private var panel: NSWindow { window.contentView!.window! }

    private func keyEvent(_ code: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                      windowNumber: panel.windowNumber, context: nil, characters: characters,
                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    private func key(_ code: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags = []) throws {
        panel.press(key: try keyEvent(code, characters, modifiers: modifiers))
        settle(0.02)
    }

    private func type(_ text: String) throws {
        for character in text { try key(0, String(character)) }
    }

    private func firstResponderComponent() -> String? {
        var responder = panel.firstResponder
        if let text = responder as? NSText, let owner = text.delegate as? NSResponder { responder = owner }
        return (responder as? PluginPageFocusTarget)?.component
    }

    func testMissingAppIconUsesItsFallbackInThePanelAndCollectionCells() throws {
        let missing = "example.spinnet.missing." + UUID().uuidString
        let source: JSONValue = .object(["app": .string(missing), "symbol": .string("shippingbox")])
        try show(.object([
            "id": .string("icons"), "title": .string("Icons"),
            "content": .array([.object(["kind": .string("icon"), "id": .string("hero"), "source": source])])
        ]))
        let componentIcon = try XCTUnwrap(iconImageViews(in: window.contentView!).first)
        XCTAssertTrue(componentIcon.image?.isTemplate == true)

        let fallback = PluginPageItem(id: "fallback", title: "Package",
                                      icon: .app(bundleIdentifier: missing, fallbackSymbol: "shippingbox"))
        let blank = PluginPageItem(id: "blank", title: "Package",
                                   icon: .app(bundleIdentifier: missing, fallbackSymbol: nil))
        for cell in [PageListCell(), PageGridCell()] as [PageCell] {
            let view = try XCTUnwrap(iconImageViews(in: cell.view).first)
            cell.show(fallback, isSelected: true, isFocused: true, label: "Package", actions: [])
            XCTAssertTrue(view.image?.isTemplate == true)
            cell.show(blank, isSelected: false, isFocused: false, label: "Package", actions: [])
            XCTAssertNil(view.image)
        }
    }

    func testResolvedAppIconUsesAnUntintedImageSharedAtTheSameSize() throws {
        let identifier = "com.apple.finder"
        try XCTSkipUnless(NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) != nil,
                          "Launch Services cannot resolve Finder")
        let source = PluginPageIconSource.app(bundleIdentifier: identifier, fallbackSymbol: "shippingbox")
        let first = PageIconImageView()
        let configuration = NSImage.SymbolConfiguration(pointSize: 21, weight: .regular)
        first.show(source, side: 21, tint: .systemRed, symbolConfiguration: configuration)
        let image = try loadedAppIcon(first.image)
        XCTAssertNil(first.contentTintColor)
        XCTAssertEqual(image.representations.first?.pixelsWide, 42)

        let second = PageIconImageView()
        second.show(source, side: 21, tint: .systemBlue, symbolConfiguration: configuration)
        XCTAssertTrue(second.image === image)
        second.show(source, side: 24, tint: .systemBlue, symbolConfiguration: configuration)
        XCTAssertFalse(second.image === image)
    }

    private func loadedAppIcon(_ image: @autoclosure () -> NSImage?,
                               file: StaticString = #filePath, line: UInt = #line) throws -> NSImage {
        let deadline = Date().addingTimeInterval(5)
        while image()?.isTemplate != false, Date() < deadline { settle(0.02) }
        let icon = try XCTUnwrap(image(), file: file, line: line)
        XCTAssertFalse(icon.isTemplate, "The App icon must replace its fallback symbol", file: file, line: line)
        return icon
    }

    private func iconImageViews(in view: NSView) -> [PageIconImageView] {
        (view as? PageIconImageView).map { [$0] } ?? view.subviews.flatMap { iconImageViews(in: $0) }
    }

    func testAButtonOnlyPageOpensWithoutFocusingAControl() throws {
        try show(.object([
            "id": .string("coffee"), "title": .string("Coffee"),
            "content": .array([.object([
                "kind": .string("actions"), "id": .string("start"),
                "actions": .array([.object(["id": .string("manual"), "title": .string("Until stopped")])])
            ])])
        ]))

        XCTAssertTrue(panel.firstResponder === panel, "Opening must leave the keyboard on the panel, with no focused button")
        try key(49, " ")
        try key(36, "\r")
        XCTAssertFalse(model.isPinned, "Space before keyboard navigation must not toggle Pin")
        XCTAssertTrue(harness.events.isEmpty, "Space or Return before keyboard navigation must not choose a page action")
        try key(53, "\u{1B}")
        XCTAssertNil(harness.sessions.session(for: PageHarness.pluginID), "Escape still closes a panel with no control focused")
    }

    private func tabToButton(_ button: NSButton, backwards: Bool = false) throws {
        try key(48, backwards ? "\u{19}" : "\t", modifiers: backwards ? .shift : [])
        if !NSApp.isFullKeyboardAccessEnabled && !button.canBecomeKeyView {
            // With keyboard navigation off, AppKit omits buttons from the Tab order.
            XCTAssertTrue(button.acceptsFirstResponder)
            XCTAssertTrue(panel.makeFirstResponder(button))
        }
        try pressSpace(on: button)
    }

    private func pressSpace(on button: NSButton) throws {
        guard panel.firstResponder === button else {
            return XCTFail("Expected \(button) before Space, got \(String(describing: panel.firstResponder))")
        }
        try key(49, " ")
    }

    private func pinButton() throws -> HostCircleButton {
        let bar = try XCTUnwrap(descendants(HostTitleBar.self, in: panel.contentView!).first)
        return try XCTUnwrap(bar.subviews.compactMap { $0 as? HostCircleButton }.first(where: \.acceptsFirstResponder))
    }

    func testButtonFocusSurvivesARefreshAndPinRemainsKeyboardReachable() throws {
        let page: JSONValue = .object([
            "id": .string("coffee"), "title": .string("Coffee"),
            "content": .array([.object([
                "kind": .string("actions"), "id": .string("start"),
                "actions": .array([
                    .object(["id": .string("manual"), "title": .string("Until stopped")]),
                    .object(["id": .string("timed"), "title": .string("For 5 seconds")])
                ])
            ])])
        ])
        try show(page)
        try tabToButton(pinButton())
        XCTAssertTrue(model.isPinned, "Tab must enter the normal keyboard order, including Pin")
        let timed = try XCTUnwrap(descendants(PluginActionButton.self, in: panel.contentView!).first { $0.title == "For 5 seconds" })
        try tabToButton(timed, backwards: true)
        guard case .pageActionChosen("coffee", "timed", _, _)? = harness.events.last?.event else {
            return XCTFail("Shift-Tab should reach the last page action")
        }
        try harness.answer(page)
        settle()
        try pressSpace(on: timed)
        guard case .pageActionChosen("coffee", "timed", _, _)? = harness.events.last?.event else {
            return XCTFail("A same-page answer must not steal the keyboard back to the first action")
        }
        try harness.answer(nil)
        try tabToButton(pinButton())
        XCTAssertFalse(model.isPinned, "Pin must remain reachable through the normal Tab order")
    }

    func testAChoiceOnlyPageLeavesInitialFocusOnThePanelAndPinReachableByTab() throws {
        try show(.object([
            "id": .string("choose"), "title": .string("Choose duration"),
            "content": .array([
                .object(["kind": .string("choice_field"), "id": .string("mode"),
                    "title": .string("Mode"), "choices": .array([.string("manual"), .string("duration")]),
                    "value": .string("manual")]),
                .object(["kind": .string("actions"), "id": .string("controls"),
                    "actions": .array([.object(["id": .string("start"), "title": .string("Start")])])])
            ])
        ]))
        guard panel.firstResponder === panel else {
            return XCTFail("A page without an initial focus target must leave focus on the panel")
        }
        try key(49, " ")
        XCTAssertFalse(model.isPinned, "Space on opening must not toggle Pin")
        try key(36, "\r")
        XCTAssertTrue(harness.events.isEmpty, "Return on opening must not choose an action")
        try tabToButton(pinButton())
        XCTAssertTrue(model.isPinned, "Tab must still make Pin reachable")
    }

    func testAppKitCannotGiveAnUnrequestedChoiceFieldInitialFocus() throws {
        try show(.object([
            "id": .string("choose"), "title": .string("Choose duration"),
            "content": .array([.object([
                "kind": .string("choice_field"), "id": .string("mode"), "title": .string("Mode"),
                "choices": .array([.string("manual"), .string("duration")]), "value": .string("manual")
            ])])
        ]), appKitInitialFocus: "mode")
        XCTAssertTrue(panel.firstResponder === panel)
        XCTAssertNil(model.focused, "Opening the window must not save AppKit's automatic selection as a user choice")
    }

    func testAChoiceFieldKeepsItsExplicitInitialFocus() throws {
        try show(.object([
            "id": .string("choose"), "title": .string("Choose duration"), "focus": .string("mode"),
            "content": .array([.object([
                "kind": .string("choice_field"), "id": .string("mode"), "title": .string("Mode"),
                "choices": .array([.string("manual"), .string("duration")]), "value": .string("manual")
            ])])
        ]))
        XCTAssertEqual(firstResponderComponent(), "mode", "The panel must honor a declared choice-field focus")
        XCTAssertFalse(model.isPinned)
    }

    func testTheSearchFieldTypesAndDrivesTheGrid() throws {
        try show(PageHarness.search(items: (0..<20).map { "i\($0)" }))
        XCTAssertEqual(firstResponderComponent(), "query", "The search field has the keyboard when the page opens")

        try type("cat")
        XCTAssertEqual(model.text(of: "query"), "cat")
        try key(124, "\u{F703}") // Right: one grid item, not the caret (2026-10-08)
        XCTAssertEqual(model.selectedItem, "i1")
        try key(123, "\u{F702}") // Left
        XCTAssertEqual(model.selectedItem, "i0")
        try key(125, "\u{F701}") // Down: one grid row, focus stays
        XCTAssertEqual(model.selectedItem, "i8")
        XCTAssertEqual(firstResponderComponent(), "query")
        try key(123, "\u{F702}", modifiers: [.option, .function]) // Option-Left: the caret, by a word
        XCTAssertEqual(model.selectedItem, "i8")
        try type("s")
        XCTAssertEqual(model.text(of: "query"), "scat", "Typing went in at the caret, after Option-Left")

        try key(36, "\r") // Return: the typing first, then the default item action (C1)
        XCTAssertEqual(harness.events.last?.event?.typeName, "field_changed")
        try harness.answer(PageHarness.search(items: (0..<20).map { "i\($0)" }))
        guard case .itemAction(_, _, "insert", let item, let values, _)? = harness.events.last?.event else {
            return XCTFail("Return performed \(String(describing: harness.events.last?.event))")
        }
        XCTAssertEqual(item.id, "i8")
        XCTAssertEqual(values, .object(["query": .string("scat"), "category": .string("all")]))
    }

    func testTabArrowsReturnAndATypedKeyInTheCollection() throws {
        try show(PageHarness.search(items: (0..<20).map { "i\($0)" }))
        try key(48, "\t")
        XCTAssertEqual(firstResponderComponent(), "category")
        try key(48, "\t")
        XCTAssertEqual(firstResponderComponent(), "results")
        try key(124, "\u{F703}") // Right
        XCTAssertEqual(model.selectedItem, "i1")
        try key(125, "\u{F701}") // Down
        XCTAssertEqual(model.selectedItem, "i9")
        try key(119, "\u{F72B}") // End
        XCTAssertEqual(model.selectedItem, "i19")
        try key(36, "\r")
        guard case .itemAction(_, _, _, let item, _, _)? = harness.events.last?.event else { return XCTFail("No item action") }
        XCTAssertEqual(item.id, "i19")
        try harness.answer(nil)

        model.inputMethodIsSelected = { false }
        try key(0, "a")
        settle()
        XCTAssertEqual(firstResponderComponent(), "query", "A typed key goes back to the search field (C3)")
        XCTAssertEqual(model.text(of: "query"), "a", "and is typed there")

        try key(48, "\u{19}", modifiers: .shift)
        XCTAssertEqual(firstResponderComponent(), "results", "Shift-Tab wraps backwards")
        try key(53, "\u{1B}")
        XCTAssertTrue(harness.sessions.session(for: PageHarness.pluginID) == nil, "Escape closes the view")
    }

    func testCommandCInTheCollectionCopiesTheSelectedItem() throws {
        try show(PageHarness.search())
        try key(48, "\t")
        try key(48, "\t")
        XCTAssertEqual(firstResponderComponent(), "results")
        XCTAssertTrue(try XCTUnwrap(panel.firstResponder).tryToPerform(#selector(PageNSCollectionView.copy(_:)), with: nil))
        XCTAssertEqual(harness.performer.performed.map(\.operation.perform), ["clipboard.write"])
    }

    func testCommandWClosesWithTextFieldFocused() throws {
        try show(PageHarness.search())
        XCTAssertEqual(firstResponderComponent(), "query")
        try assertCommandWCloses()
    }

    func testCommandWClosesWithCollectionFocused() throws {
        try show(PageHarness.search())
        try key(48, "\t")
        try key(48, "\t")
        XCTAssertEqual(firstResponderComponent(), "results")
        try assertCommandWCloses()
    }

    private func assertCommandWCloses() throws {
        try settleInitialRanges()
        let model = self.model
        let window = try XCTUnwrap(window)
        var userCloses = 0
        window.onUserClose = { [weak window] in
            userCloses += 1
            model.close()
            window?.close()
        }
        let eventCount = harness.events.count
        XCTAssertTrue(panel.isKeyWindow)
        NSApp.sendEvent(try keyEvent(13, "w", modifiers: .command))

        XCTAssertEqual(userCloses, 1)
        XCTAssertFalse(window.presentationSnapshot.isVisible)
        XCTAssertNil(harness.sessions.session(for: PageHarness.pluginID))
        XCTAssertEqual(harness.events.count, eventCount)
    }

    func testMultipleSelectionInTheRealPanel() throws {
        let items: [JSONValue] = (0..<5).map { .object(["id": .string("i\($0)"), "title": .string("item \($0)")]) }
        try show(PageHarness.page("clips", [.object([
            "kind": .string("list"), "id": .string("results"), "selection": .string("multiple"),
            "items": .array(items),
            "actions": .array([.object(["id": .string("open"), "title": .string("Open"), "default": .bool(true)]),
                               .object(["id": .string("rename"), "title": .string("Rename"), "single": .bool(true)])])
        ])]))
        let view = try collectionView
        func click(_ position: Int, _ modifiers: NSEvent.ModifierFlags) throws {
            let plain = try mouse(.leftMouseDown, at: position)
            view.mouseDown(with: try XCTUnwrap(NSEvent.mouseEvent(
                with: .leftMouseDown, location: plain.locationInWindow, modifierFlags: modifiers, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            settle(0.02)
        }
        try click(2, .command)
        XCTAssertEqual(model.selectedItems, ["i0", "i2"])
        try key(125, "\u{F701}", modifiers: .shift) // Shift-Down
        XCTAssertEqual(model.selectedItems, ["i2", "i3"])
        XCTAssertEqual(try (0..<5).map { try cell(at: $0)?.isAccessibilitySelected() }, [false, false, true, true, false])
        XCTAssertEqual(view.accessibilityValue() as? String, "2 items selected")
        XCTAssertEqual((view.accessibilitySelectedChildren() ?? []).count, 2)
        let menu = try XCTUnwrap(view.menu(for: try mouse(.rightMouseDown, at: 3)))
        XCTAssertEqual(menu.items.map(\.title), ["Open", "Rename"])
        XCTAssertEqual(menu.items.map(\.isEnabled), [true, false])
        XCTAssertTrue(try XCTUnwrap(panel.firstResponder).tryToPerform(#selector(NSResponder.selectAll(_:)), with: nil))
        XCTAssertEqual(model.selectedItems, ["i0", "i1", "i2", "i3", "i4"])
        XCTAssertEqual(try (0..<5).map { try cell(at: $0)?.isAccessibilitySelected() }, [true, true, true, true, true])
        try key(36, "\r")
        guard case .itemAction(_, _, "open", let item, _, let selected?)? = harness.events.last?.event else {
            return XCTFail("Return did not act on the selection")
        }
        XCTAssertEqual(item.id, "i3")
        XCTAssertEqual(selected.count, 5)
    }

    private var collectionView: PageNSCollectionView {
        get throws { try XCTUnwrap(model.focusTarget("results") as? PageNSCollectionView) }
    }

    private func cell(at position: Int) throws -> NSView? {
        let view = try collectionView
        guard let indexPath = view.indexPath(of: position) else { return nil }
        return view.item(at: indexPath)?.view
    }

    private func mouse(_ type: NSEvent.EventType, at position: Int, clicks: Int = 1) throws -> NSEvent {
        let view = try collectionView
        let indexPath = try XCTUnwrap(view.indexPath(of: position))
        let frame = try XCTUnwrap(view.collectionViewLayout?.layoutAttributesForItem(at: indexPath)?.frame)
        let point = view.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                                                clickCount: clicks, pressure: 1))
    }

    func testMeasuredGridMoveDisplaysTheSelectionWithoutRunningUnrelatedTimers() throws {
        try show(PageHarness.search(items: (0..<160).map { "i\($0)" }))
        let timer = Timer(fire: .distantPast, interval: 0, repeats: false) { _ in }
        RunLoop.main.add(timer, forMode: .default)
        defer { timer.invalidate() }

        _ = measureGridMove(.end, model: model, panel: panel)

        XCTAssertTrue(timer.isValid, "The measurement must not include other work on the main run loop")
        XCTAssertEqual(model.selectedPosition, 159)
        XCTAssertEqual(try cell(at: 159)?.isAccessibilitySelected(), true)
        XCTAssertNil(try cell(at: 0))
    }

    func testEndInAWindowedGridScrollsAsksAndFillsTheCells() throws {
        try show(PageHarness.windowed())
        try settleInitialRanges()
        XCTAssertEqual(try cell(at: 0)?.accessibilityLabel(), "item 0")
        try key(48, "\t")
        try key(48, "\t")
        XCTAssertEqual(firstResponderComponent(), "results")
        try key(119, "\u{F72B}") // End
        settle()
        XCTAssertEqual(model.selectedPosition, 1905)
        guard case .loadRange(_, _, let start, let count)? = harness.events.last?.event else {
            return XCTFail("End asked for nothing")
        }
        XCTAssertEqual(start + count, 1906)
        XCTAssertEqual(try cell(at: 1905)?.accessibilityLabel(), PluginPageModel.placeholderLabel, "A placeholder")
        XCTAssertNil(try cell(at: 0), "The first row is off screen")
        try harness.answerRanges()
        settle()
        XCTAssertEqual(try cell(at: 1905)?.accessibilityLabel(), "item 1905")
        XCTAssertEqual(try cell(at: 1905)?.isAccessibilitySelected(), true)
        XCTAssertEqual(model.selectedItem, "i1905")
    }

    func testItemActionsShowTheirIconsInTheMenu() throws {
        func action(_ id: String, _ icon: [String: JSONValue]?) -> JSONValue {
            var members: [String: JSONValue] = ["id": .string(id), "title": .string(id)]
            members["icon"] = icon.map(JSONValue.object)
            return .object(members)
        }
        try show(PageHarness.page("icons", [.object([
            "kind": .string("list"), "id": .string("results"),
            "actions": .array([action("Remove", ["symbol": .string("trash")]), action("Unknown", ["symbol": .string("no.such.symbol")]),
                               action("Finder", ["app": .string("com.apple.finder"), "symbol": .string("folder")]), action("Plain", nil)]),
            "items": .array([.object(["id": .string("i0"), "title": .string("Item")])])
        ])]))
        let menu = try XCTUnwrap(collectionView.menu(for: try mouse(.rightMouseDown, at: 0)))
        XCTAssertEqual(menu.items.map { $0.image != nil }, [true, false, true, false])
        if #available(macOS 27.0, *) { XCTAssertEqual(menu.items[0].preferredImageVisibility, .visible) }
        XCTAssertTrue(menu.items[0].image?.isTemplate == true, "Drawn in the menu's own colour")
        let icon = try loadedAppIcon(menu.items[2].image)
        XCTAssertEqual(icon.size, NSSize(width: 16, height: 16), "The App's icon, once read")
    }

    func testMenuIconResolvesAfterDisplayingItsFallback() throws {
        let item = NSMenuItem()
        item.showIcon(symbol: "folder")
        XCTAssertTrue(try XCTUnwrap(item.image).isTemplate)
        DispatchQueue.main.async {
            PageIconImageView.show(.app(bundleIdentifier: "com.apple.finder", fallbackSymbol: "folder"), on: item)
        }
        let icon = try loadedAppIcon(item.image)
        XCTAssertEqual(icon.size, NSSize(width: 16, height: 16))
    }

    func testMouseAndContextMenuOnTheCells() throws {
        try show(PageHarness.windowed(marked: [3]))
        try settleInitialRanges(marked: [3])
        let view = try collectionView
        let click = try mouse(.leftMouseDown, at: 2)
        let hit = try XCTUnwrap(panel.contentView?.superview?.hitTest(click.locationInWindow)
                                ?? panel.contentView?.hitTest(click.locationInWindow))
        XCTAssertTrue(hit is PageCellView, "\(hit)")
        hit.mouseDown(with: click)
        XCTAssertEqual(model.selectedItem, "i2")
        XCTAssertEqual(firstResponderComponent(), "results")
        hit.mouseDown(with: try mouse(.leftMouseDown, at: 2, clicks: 2))
        guard case .itemAction(_, _, "insert", let item, _, _)? = harness.events.last?.event else { return XCTFail("No insert") }
        XCTAssertEqual(item.id, "i2")
        try harness.answer(nil)

        let menu = try XCTUnwrap(view.menu(for: try mouse(.rightMouseDown, at: 3)))
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "-" : $0.title }, ["Insert", "Copy", "-", "Favourite"],
                       "A toggle stands apart from what does something")
        XCTAssertEqual(menu.items.map(\.state), [.off, .off, .off, .on])
        XCTAssertNil(view.menu(for: try mouse(.rightMouseDown, at: 3).withLocation(of: 1500, in: view)),
                     "Nothing for a placeholder")
        menu.performActionForItem(at: 3)
        guard case .itemAction(_, _, "favourite", let toggled, _, _)? = harness.events.last?.event else {
            return XCTFail("No toggle")
        }
        XCTAssertEqual(toggled.marks, ["favourite"])
        XCTAssertEqual(try cell(at: 3)?.accessibilityCustomActions()?.map(\.name),
                       ["Insert", "Copy", "Favourite, checked"])
    }

    private func toggleList(marked: Set<Int> = [], pinned: Bool = false) -> JSONValue {
        let items: [JSONValue] = (0..<3).map { position in
            .object(["id": .string("i\(position)"), "title": .string("package \(position)"),
                     "marks": .array(marked.contains(position) ? [.string("included")] : []),
                     "actions": .array(position == 2 && pinned ? [.string("upgrade")] : [.string("upgrade"), .string("include")])])
        }
        return .object(["id": .string("search"), "title": .string("Upgrades"), "content": .array([
            .object(["kind": .string("list"), "id": .string("results"), "rows": .number(3), "items": .array(items),
                     "actions": .array([
                        .object(["id": .string("upgrade"), "title": .string("Upgrade"), "default": .bool(true)]),
                        .object(["id": .string("include"), "title": .string("Include in Upgrade"), "toggle": .string("included")])])])])])
    }

    private func checkboxes(in view: NSView) -> [NSButton] {
        (view as? NSButton).map { [$0] } ?? view.subviews.flatMap { checkboxes(in: $0) }
    }

    func testListCheckboxesToggleIndependentRowsWithoutPerformingTheirDefaultAction() throws {
        try show(toggleList(marked: [0], pinned: true))
        let first = try XCTUnwrap(cell(at: 0)), second = try XCTUnwrap(cell(at: 1))
        let firstToggle = try XCTUnwrap(checkboxes(in: first).first)
        let secondToggle = try XCTUnwrap(checkboxes(in: second).first)
        XCTAssertEqual(firstToggle.state, .on); XCTAssertEqual(secondToggle.state, .off)
        XCTAssertEqual(firstToggle.accessibilityLabel(), "Include in Upgrade")
        XCTAssertTrue(checkboxes(in: try XCTUnwrap(cell(at: 2))).isEmpty)
        let point = firstToggle.convert(NSPoint(x: firstToggle.bounds.midX, y: firstToggle.bounds.midY), to: panel.contentView!)
        XCTAssertTrue(panel.contentView?.hitTest(point) is NSButton, "The leading checkbox must receive pointer input")
        firstToggle.performClick(nil)
        guard case .itemAction(_, _, "include", let oldFirst, _, _)? = harness.events.last?.event else { return XCTFail("Checkbox did not send include") }
        XCTAssertEqual(oldFirst.id, "i0"); XCTAssertEqual(oldFirst.marks, ["included"])
        XCTAssertEqual(firstToggle.state, .on, "Only the Plugin answer may change the displayed mark")
        try harness.answer(toggleList(marked: [], pinned: true)); settle()
        XCTAssertEqual(try checkboxes(in: XCTUnwrap(cell(at: 0))).first?.state, .off)
        let currentSecond = try XCTUnwrap(checkboxes(in: XCTUnwrap(cell(at: 1))).first)
        currentSecond.performClick(nil)
        guard case .itemAction(_, _, "include", let oldSecond, _, _)? = harness.events.last?.event else { return XCTFail("Second row did not send include") }
        XCTAssertEqual(oldSecond.id, "i1"); XCTAssertTrue(oldSecond.marks.isEmpty)
        try harness.answer(toggleList(marked: [1], pinned: true)); settle()
        XCTAssertEqual(try checkboxes(in: XCTUnwrap(cell(at: 0))).first?.state, .off)
        XCTAssertEqual(try checkboxes(in: XCTUnwrap(cell(at: 1))).first?.state, .on)
        let refused = try XCTUnwrap(checkboxes(in: XCTUnwrap(cell(at: 0))).first)
        refused.performClick(nil)
        try harness.answer(toggleList(marked: [1], pinned: true)); settle()
        XCTAssertEqual(try checkboxes(in: XCTUnwrap(cell(at: 0))).first?.state, .off,
                       "A Plugin refusal must leave the checkbox unchanged")
        XCTAssertTrue(harness.performer.performed.isEmpty)
        XCTAssertTrue(harness.events.allSatisfy { if case .itemAction(_, _, "include", _, _, _) = $0.event { return true }; return false })
        try harness.answer(toggleList(marked: [1], pinned: true)); settle()
        let reused = try XCTUnwrap(try collectionView.item(at: IndexPath(item: 0, section: 0)) as? PageListCell)
        try collectionView.configure(reused, at: 2)
        XCTAssertTrue(checkboxes(in: reused.view).isEmpty, "Reused pinned rows must not retain an old checkbox")
    }

    func testListFollowsTheListBoard() throws {
        XCTAssertEqual(PageCollectionMetrics.listRowHeight, 36)
        XCTAssertEqual(PageCollectionMetrics.listRowWithSubtitleHeight, 48)
        XCTAssertEqual(PageCollectionMetrics.headerHeight, 28)
        try show(toggleList(marked: [0], pinned: true))
        let scroll = try XCTUnwrap(collectionView.enclosingScrollView)
        let card = try XCTUnwrap(scroll.superview as? PageCollectionCardView)
        XCTAssertTrue(card.showsCard)
        XCTAssertEqual(card.layer?.cornerRadius, 14, "The List card is a surface: radius 14")
        XCTAssertEqual(scroll.frame.minX, 2); XCTAssertEqual(scroll.frame.minY, 2)
        XCTAssertEqual(scroll.frame.maxX, card.bounds.width - 2)
        XCTAssertEqual(card.convert(card.bounds, to: nil).minX, 8)
        let toggle = try XCTUnwrap(checkboxes(in: XCTUnwrap(cell(at: 0))).first)
        XCTAssertEqual(toggle.frame.size, NSSize(width: 16, height: 16))

        let header = PageSectionHeader(frame: NSRect(x: 0, y: 0, width: 300, height: 28))
        header.show("Favourites")
        XCTAssertEqual(header.label.stringValue, "Favourites", "A header keeps the case the Plugin wrote")
        XCTAssertNil(header.label.attributedStringValue.attribute(.kern, at: 0, effectiveRange: nil))
        XCTAssertEqual(header.accessibilityLabel(), "Favourites")
        XCTAssertEqual(PluginUIStyle.List.markRadius, 4, "DESIGN.md, Checkbox")

        let row = PageListCell()
        row.view.frame = NSRect(x: 0, y: 0, width: 300, height: 36)
        row.show(nil, isSelected: false, isFocused: false, label: PluginPageModel.placeholderLabel, actions: [])
        XCTAssertFalse(row.placeholder.isHidden, "A position the Host does not hold shows a placeholder row")
        row.show(PluginPageItem(id: "a", title: "notes.txt"), isSelected: true, isFocused: true, label: "notes.txt", actions: [])
        XCTAssertTrue(row.placeholder.isHidden)
        row.joinSelection(above: true, below: false)
        XCTAssertEqual(row.background.layer?.maskedCorners, [.layerMinXMinYCorner, .layerMaxXMinYCorner],
                       "A selected row below another rounds only its lower corners")
        row.joinSelection(above: true, below: true)
        XCTAssertEqual(row.background.layer?.cornerRadius, 0, "A row inside a selected run has no corners")
        row.joinSelection(above: false, below: false)
        XCTAssertEqual(row.background.layer?.cornerRadius, 12, "List card 14, 2 in → selection 12")
    }

    func testSearchGlyphGridGapsAndMarkStar() throws {
        try show(PageHarness.search())
        let box = try XCTUnwrap(descendants(PageFieldBoxComponentView.self, in: panel.contentView!).first)
        XCTAssertFalse(box.searchGlyph.isHidden, "A collection's search field shows a magnifying glass")
        XCTAssertGreaterThanOrEqual(box.searchGlyph.frame.maxX + 8, 33)

        XCTAssertEqual(PageGridCell.tileInset(side: 51), 4)
        XCTAssertEqual(PageGridCell.tileInset(side: 34), 2)
        let cell = PageGridCell()
        cell.view.frame = NSRect(x: 0, y: 0, width: 51, height: 51)
        cell.show(PluginPageItem(id: "a", title: "Coffee", symbol: "☕", marks: ["favourite"]),
                  isSelected: false, isFocused: false, label: "Coffee", actions: [])
        XCTAssertFalse(cell.markStar.isHidden, "A marked item shows a star")
        cell.show(PluginPageItem(id: "b", title: "Tea", symbol: "🍵"), isSelected: false, isFocused: false, label: "Tea", actions: [])
        XCTAssertTrue(cell.markStar.isHidden)
    }

    private func descendants<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { descendants(type, in: $0) }
    }

    private func alignedUpgradeList(marked: Set<Int> = [0, 1]) -> JSONValue {
        let names = ["short", "a-much-longer-package-name", "pinned-package"]
        let items: [JSONValue] = names.enumerated().map { position, name in
            .object(["id": .string("i\(position)"), "title": .string(name),
                     "subtitle": .string(position == 0 ? "1.0 → 2.0" : "A much longer version and package description"),
                     "icon": .object(["symbol": .string(position == 1 ? "app" : "shippingbox")]),
                     "accessory": .string(position == 2 ? "Unpin" : marked.contains(position) ? "Upgrade" : "Select"),
                     "marks": .array(marked.contains(position) ? [.string("included")] : []),
                     "actions": .array(position == 2 ? [.string("upgrade")] : [.string("upgrade"), .string("include")])])
        }
        return .object(["id": .string("search"), "title": .string("Upgrades"), "content": .array([
            .object(["kind": .string("list"), "id": .string("results"), "rows": .number(3), "items": .array(items),
                     "actions": .array([
                        .object(["id": .string("upgrade"), "title": .string("Upgrade"), "default": .bool(true)]),
                        .object(["id": .string("include"), "title": .string("Include in Upgrade"), "toggle": .string("included")])])])])])
    }

    private func labels(in view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap { labels(in: $0) }
    }

    func testListToggleColumnsKeepTitlesSubtitlesAndAccessoriesAlignedAcrossMarkChanges() throws {
        try show(alignedUpgradeList())
        func positions() throws -> [(CGFloat, CGFloat, CGFloat)] {
            try (0..<3).map { index in
                let root = try XCTUnwrap(cell(at: index))
                let title = try XCTUnwrap(labels(in: root).first { ["short", "a-much-longer-package-name", "pinned-package"].contains($0.stringValue) })
                let subtitle = try XCTUnwrap(labels(in: root).first { $0.stringValue.contains("→") || $0.stringValue.hasPrefix("A much") })
                let accessory = try XCTUnwrap(labels(in: root).first { ["Upgrade", "Select", "Unpin"].contains($0.stringValue) })
                XCTAssertGreaterThan(title.bounds.width, 10, "Title must retain drawable width")
                XCTAssertGreaterThan(subtitle.bounds.width, 10, "Subtitle must retain drawable width")
                XCTAssertFalse(title.isHiddenOrHasHiddenAncestor)
                return (title.convert(title.bounds, to: root).minX,
                        subtitle.convert(subtitle.bounds, to: root).minX,
                        accessory.convert(accessory.bounds, to: root).maxX)
            }
        }
        let before = try positions()
        for row in before {
            XCTAssertEqual(row.0, before[0].0, accuracy: 0.5, "Titles need a shared leading column, including rows without a toggle")
            XCTAssertEqual(row.1, row.0, accuracy: 0.5)
            XCTAssertEqual(row.2, before[0].2, accuracy: 0.5)
        }
        for marks: Set<Int> in [[1], [], [0], [0, 1]] {
            let toggle = try XCTUnwrap(checkboxes(in: XCTUnwrap(cell(at: 0))).first)
            toggle.performClick(nil)
            try harness.answer(alignedUpgradeList(marked: marks)); settle()
            let after = try positions()
            for index in 0..<3 {
                XCTAssertEqual(after[index].0, before[index].0, accuracy: 0.5, "Toggling must not move titles")
                XCTAssertEqual(after[index].1, before[index].1, accuracy: 0.5, "Toggling must not move subtitles")
                XCTAssertEqual(after[index].2, before[index].2, accuracy: 0.5, "Accessory trailing edge must stay fixed")
            }
        }
    }

    func testTheFieldIsWrittenOnlyWhenReset() throws {
        try show(PageHarness.search())
        try type("dog")
        let field = try XCTUnwrap(panel.firstResponder as? NSTextView)
        field.setSelectedRange(NSRange(location: 1, length: 0))
        harness.clock.advance(by: 0.2)
        try harness.answer(PageHarness.search(query: "ignored", items: ["X"], reset: ["results"]))
        settle()
        XCTAssertEqual(field.string, "dog")
        XCTAssertEqual(field.selectedRange(), NSRange(location: 1, length: 0), "The caret stayed where the user put it")
        try type("x")
        harness.clock.advance(by: 0.2)
        try harness.answer(PageHarness.search(query: "fresh", items: ["X"], reset: ["query"]))
        settle()
        XCTAssertEqual((panel.firstResponder as? NSTextView)?.string ?? (panel.firstResponder as? NSTextField)?.stringValue, "fresh")
    }
}

private func measureGridMove(_ move: PluginPageCollection.Move, model: PluginPageModel, panel: NSWindow) -> Double {
    let start = CACurrentMediaTime()
    model.moveSelection(move)
    // Commit the frame before stopping the clock without draining unrelated timers.
    panel.layoutIfNeeded()
    panel.displayIfNeeded()
    CATransaction.flush()
    return (CACurrentMediaTime() - start) * 1000
}

final class PluginPageRenderingMeasurementTests: XCTestCase {
    struct Figures {
        var firstDrawMs = 0.0, endMs = 0.0, shown = 0.0, after = 0.0, closed = 0.0, relieved = 0.0, again = 0.0
        var moves: [Double] = []
        var selected: String?
        var ranges = 0

        var p95: Double {
            let sorted = moves.sorted()
            return sorted[Int(Double(sorted.count) * 0.95)]
        }
    }

    private static let counts = (0..<9).map { $0 == 8 ? 2_000 - 8 * 222 : 222 }

    private static func item(_ position: Int) -> JSONValue {
        let section = min(position / 222, 8), index = position - section * 222
        return .object(["id": .string("\(section)-\(index)"), "title": .string("emoji \(section) \(index)"),
                        "symbol": .string(ProcessInfo.processInfo.environment["PAGE_MEASURE_ONE_SYMBOL"] != nil
                                          ? "★" : String(UnicodeScalar(0x1F300 + position)!))])
    }

    private static func page(window: Range<Int>? = nil) throws -> JSONValue {
        guard case .object(var page) = PageHarness.search(), case .array(var content) = page["content"],
              case .object(var grid) = content[1] else { throw CocoaError(.featureUnsupported) }
        grid["items"] = nil
        if let window {
            grid["total"] = .number(2_000)
            grid["start"] = .number(Double(window.lowerBound))
            grid["items"] = .array(window.map(item))
            grid["sections"] = .array(counts.enumerated().map {
                .object(["id": .string("s\($0.offset)"), "title": .string("Section \($0.offset)"), "count": .number(Double($0.element))])
            })
        } else {
            var start = 0
            grid["sections"] = .array(counts.enumerated().map { offset, count in
                defer { start += count }
                return .object(["id": .string("s\(offset)"), "title": .string("Section \(offset)"),
                                "items": .array((start..<start + count).map(item))])
            })
        }
        content[1] = .object(grid)
        page["content"] = .array(content)
        return .object(page)
    }

    private func vmmap(_ label: String) {
        guard let path = ProcessInfo.processInfo.environment["PAGE_MEASURE_VMMAP"] else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/vmmap")
        process.arguments = ["-summary", "\(getpid())"]
        let out = FileManager.default.createFile(atPath: "\(path)-\(label).txt", contents: nil)
        _ = out
        process.standardOutput = FileHandle(forWritingAtPath: "\(path)-\(label).txt")
        try? process.run()
        process.waitUntilExit()
        let heap = Process()
        heap.executableURL = URL(fileURLWithPath: "/usr/bin/heap")
        heap.arguments = ["-sortBySize", "\(getpid())"]
        FileManager.default.createFile(atPath: "\(path)-\(label)-heap.txt", contents: nil)
        heap.standardOutput = FileHandle(forWritingAtPath: "\(path)-\(label)-heap.txt")
        try? heap.run()
        heap.waitUntilExit()
    }

    private func footprint() -> Double {
        Double(PluginHelperResourceSampler.physFootprint(processID: getpid()) ?? 0) / 1_048_576
    }

    private func measure(windowed: Bool) throws -> Figures {
        _ = NSApplication.shared
        let harness = try PageHarness()
        let opening = try Self.page(window: windowed ? 0..<200 : nil)
        XCTAssertLessThan(try JSONEncoder().encode(opening).count, ScriptedActionBudgets.viewDescriptionBytes)
        let answerRanges = { () throws -> Int in
            try harness.answerRanges(page: { start, count in try? Self.page(window: start..<min(start + count, 2_000)) })
        }

        // A small page first, so the window, AppKit and the emoji font are
        // loaded before the baseline is read.
        let warm = try PageHarness()
        try warm.open(PageHarness.search())
        let warmWindow = PluginViewPanelWindow(pageModel: try XCTUnwrap(warm.windows.pageModel(for: PageHarness.pluginID)))
        warmWindow.show(near: NSPoint(x: 500, y: 800))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        warmWindow.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        var figures = Figures()
        let before = footprint()
        vmmap("before")
        weak var released: PluginPageModel?
        try autoreleasepool {
            let opened = Date()
            try harness.open(opening)
            let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
            released = model
            let window = PluginViewPanelWindow(pageModel: model)
            window.show(near: NSPoint(x: 500, y: 800))
            let panel = try XCTUnwrap(window.contentView?.window)
            panel.displayIfNeeded()
            figures.firstDrawMs = Date().timeIntervalSince(opened) * 1000
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            figures.shown = footprint() - before
            let collection = try XCTUnwrap(model.focusTarget("results") as? PageNSCollectionView)
            for index in 0..<60 {
                figures.moves.append(measureGridMove(index % 10 == 9 ? .pageDown : .down, model: model, panel: panel))
                let position = try XCTUnwrap(model.selectedPosition)
                let path = try XCTUnwrap(collection.indexPath(of: position))
                XCTAssertTrue(collection.indexPathsForVisibleItems().contains(path))
                XCTAssertEqual(collection.item(at: path)?.view.isAccessibilitySelected(), true)
                RunLoop.main.run(until: Date().addingTimeInterval(0.001))
                figures.ranges += try answerRanges()
            }
            let end = Date()
            model.moveSelection(.end)
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            figures.ranges += try answerRanges()
            panel.displayIfNeeded()
            figures.endMs = Date().timeIntervalSince(end) * 1000
            for _ in 0..<45 {
                model.moveSelection(.pageUp)
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                figures.ranges += try answerRanges()
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            figures.after = footprint() - before
            figures.selected = model.selectedItem
            if windowed {
                XCTAssertLessThanOrEqual(model.window?.heldCount ?? .max, CollectionsContract.maximumWindowItems)
            }
            window.close()
            harness.sessions.session(for: PageHarness.pluginID)?.close()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertNil(released, "Closing the page releases its model")
        figures.closed = footprint() - before
        malloc_zone_pressure_relief(nil, 0)
        figures.relieved = footprint() - before
        vmmap("closed")
        try autoreleasepool {
            try harness.open(opening)
            let model = try XCTUnwrap(harness.windows.pageModel(for: PageHarness.pluginID))
            let window = PluginViewPanelWindow(pageModel: model)
            window.show(near: NSPoint(x: 500, y: 800))
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            for _ in 0..<6 {
                model.moveSelection(.pageDown)
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                _ = try answerRanges()
            }
            model.moveSelection(.end)
            _ = try answerRanges()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            window.close()
            harness.sessions.session(for: PageHarness.pluginID)?.close()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        figures.again = footprint() - before - figures.relieved
        let sorted = figures.moves.sorted()
        print(String(format: "PAGE-MEASURE kind=%@ items=2000 first_draw_ms=%.1f move_p50_ms=%.1f move_p95_ms=%.1f "
                     + "move_max_ms=%.1f end_ms=%.1f ranges=%d host_mib_baseline=%.1f shown_growth_mib=%.2f "
                     + "after_scrolling_growth_mib=%.2f after_close_growth_mib=%.2f after_relief_growth_mib=%.2f "
                     + "second_session_growth_mib=%.2f",
                     windowed ? "windowed" : "whole", figures.firstDrawMs, sorted[sorted.count / 2], figures.p95,
                     sorted.last ?? 0, figures.endMs, figures.ranges, before, figures.shown, figures.after, figures.closed,
                     figures.relieved, figures.again))
        return figures
    }

    func testAGridOfTwoThousandItemsStaysWithinTheTypingBudget() throws {
        try XCTSkipIf(SlowTests.skipped, SlowTests.reason)
        let figures = try measure(windowed: false)
        XCTAssertEqual(figures.selected?.hasPrefix("0-"), true, "Back in the first section")
        XCTAssertEqual(figures.ranges, 0, "A whole collection asks for nothing")
        XCTAssertLessThan(figures.p95, ScriptedActionBudgets.viewUpdateAfterPauseWarm * 1000,
                          "A selection move redraws well within the typing budget")
    }

    func testAWindowedGridOfTwoThousandItemsAsksForRangesWithinTheBudget() throws {
        try XCTSkipIf(SlowTests.skipped, SlowTests.reason)
        let figures = try measure(windowed: true)
        XCTAssertEqual(figures.selected?.hasPrefix("0-"), true, "Back in the first section")
        XCTAssertGreaterThan(figures.ranges, 5, "The Host asked for ranges as the selection moved")
        XCTAssertLessThan(figures.p95, ScriptedActionBudgets.viewUpdateAfterPauseWarm * 1000,
                          "A selection move redraws well within the typing budget")
    }
}

private extension NSEvent {
    func withLocation(of position: Int, in view: PageNSCollectionView) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: -100, y: -100), modifierFlags: [], timestamp: 0,
                           windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: clickCount,
                           pressure: 1) ?? self
    }
}
