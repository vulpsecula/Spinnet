import AppKit
import Carbon
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class ClipboardHistoryAppKitBehaviorTests: XCTestCase {
    private typealias Fixture = ClipboardHistoryTestFixture

    func testRowHeightFollowsWidthAndAnEditWithTheSameCopyID() throws {
        let list = ClipboardHistoryListView()
        let window = ClipboardHistoryTestWindow(list, size: NSSize(width: 960, height: 300))
        defer { window.close() }
        var copy = try Fixture.snapshot(kinds: [.text]).copies[0]
        copy.representations[0].text = String(repeating: "A sentence. ", count: 5)
        list.update(copies: [copy], selection: [copy.id], loadingMore: false, mayLoadMore: false)
        window.settle()
        func height() throws -> CGFloat {
            let item = try XCTUnwrap(list.table.item(atRow: 0))
            return list.outlineView(list.table, heightOfRowByItem: item)
        }
        let wide = try height()
        window.window.setContentSize(NSSize(width: 320, height: 300))
        window.settle()
        let narrow = try height()
        XCTAssertGreaterThan(narrow, wide)
        copy.representations[0].text = "Short"
        list.update(copies: [copy], selection: [copy.id], loadingMore: false, mayLoadMore: false)
        XCTAssertEqual(try height(), wide)
        XCTAssertEqual(list.table.selectedRowIndexes, IndexSet(integer: 0))
    }

    func testAnImageRowGrowsWhenThePreviewArrivesAfterMeasurement() throws {
        let list = ClipboardHistoryListView()
        let window = ClipboardHistoryTestWindow(list)
        defer { window.close() }
        var copy = try Fixture.snapshot(kinds: [.image]).copies[0]
        copy.representations[0].imagePreview = nil
        list.loadPreview = { _ in NSImage(size: NSSize(width: 128, height: 72)) }
        list.update(copies: [copy], selection: [], loadingMore: false, mayLoadMore: false)
        let item = try XCTUnwrap(list.table.item(atRow: 0))
        func height() -> CGFloat { list.outlineView(list.table, heightOfRowByItem: item) }
        XCTAssertLessThan(height(), ClipboardHistoryCopyCellView.imageRowHeight)
        window.settle()
        Fixture.wait { height() == ClipboardHistoryCopyCellView.imageRowHeight }
    }

    func testPinAndViewLeaveRoomForImageMetadataAtMinimumWidth() throws {
        var snapshot = try Fixture.snapshot(kinds: [.image])
        snapshot.pinnedCopyIDs = [Fixture.id(0)]
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let table = try harness.window.table()
        let row = try XCTUnwrap(table.view(atColumn: 0, row: 0, makeIfNecessary: true))
        let view = try XCTUnwrap(button("View", in: row))
        let pin = try XCTUnwrap(row.subviews.compactMap { $0 as? ClipboardHistoryButton }.first { $0.image != nil })
        XCTAssertLessThanOrEqual(view.frame.maxX, pin.frame.minX)
        XCTAssertTrue(row.bounds.contains(pin.frame))
        let labels = row.subviews.compactMap { $0 as? HostLabel }.filter { !$0.isHidden }
        XCTAssertTrue(labels.contains { $0.text == "Notes" })
        XCTAssertTrue(labels.contains { $0.text == "Just now" })
        for label in labels {
            XCTAssertGreaterThanOrEqual(label.frame.width, label.intrinsicContentSize.width, label.text)
            XCTAssertLessThanOrEqual(label.frame.maxX, view.frame.minX)
            XCTAssertTrue(row.bounds.contains(label.frame), label.text)
        }
    }

    func testContextMenuUsesClickedRowOrCurrentSelection() throws {
        let snapshot = try Fixture.snapshot(kinds: [.text, .binary, .link])
        let ids = snapshot.copies.map(\.id)
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let table = try harness.window.table()
        let single = try menu(at: 0, table: table, window: harness.window.window)
        XCTAssertEqual(single.items.map(menuTitle), ["Edit", "—", "Paste", "Copy to Clipboard", "—", "Pin Item", "—", "Delete"])
        assertFollowsTheIconRule(single)
        send(try XCTUnwrap(single.items.first))
        XCTAssertEqual(harness.calls.opened, [ids[0]])

        table.selectRowIndexes(IndexSet([0, 2]), byExtendingSelection: false)
        let multiple = try menu(at: 2, table: table, window: harness.window.window)
        XCTAssertEqual(multiple.items.map(menuTitle), ["Pin Items", "—", "Delete 2 Entries"])
        let outside = try menu(at: 1, table: table, window: harness.window.window)
        XCTAssertEqual(outside.items.map(menuTitle), ["Paste", "Copy to Clipboard", "—", "Pin Item", "—", "Delete"])
        send(outside.items[1])
        XCTAssertEqual(harness.calls.restored.map(\.id), [ids[1]])
        XCTAssertEqual(harness.calls.restored.map(\.paste), [false])
        XCTAssertEqual(table.selectedRowIndexes, IndexSet([0, 2]))

        send(try XCTUnwrap(multiple.items.last))
        XCTAssertEqual(harness.calls.deleted, [Set([ids[0], ids[2]])])
    }

    func testPinMenuUsesTheClickedItemAndOnlyUnpinsWhenTheWholeSelectionIsPinned() throws {
        var snapshot = try Fixture.snapshot(kinds: [.image, .files, .binary])
        snapshot.pinnedCopyIDs = [Fixture.id(0), Fixture.id(1)]
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let table = try harness.window.table()
        let window = harness.window.window
        table.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
        let unpin = try XCTUnwrap(menu(at: 1, table: table, window: window).item(withTitle: "Unpin Items"))
        XCTAssertEqual(unpin.keyEquivalent, "p")
        send(unpin)
        XCTAssertEqual(harness.calls.pins.last?.ids, snapshot.pinnedCopyIDs)
        XCTAssertEqual(harness.calls.pins.last?.pinned, false)

        send(try XCTUnwrap(menu(at: 2, table: table, window: window).item(withTitle: "Pin Item")))
        XCTAssertEqual(harness.calls.pins.last?.ids, [Fixture.id(2)])
        XCTAssertEqual(harness.calls.pins.last?.pinned, true)
        table.selectRowIndexes(IndexSet([1, 2]), byExtendingSelection: false)
        send(try XCTUnwrap(menu(at: 2, table: table, window: window).item(withTitle: "Pin Items")))
        XCTAssertEqual(harness.calls.pins.last?.ids, [Fixture.id(1), Fixture.id(2)])
        XCTAssertEqual(harness.calls.pins.last?.pinned, true)
        XCTAssertTrue(harness.calls.deleted.isEmpty && harness.calls.restored.isEmpty)
    }

    func testPinnedImageKeepsItsPinWhileAnUnselectedRowShowsItOnlyOnHover() throws {
        var snapshot = try Fixture.snapshot(kinds: [.image, .binary, .text])
        snapshot.pinnedCopyIDs = [Fixture.id(0)]
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let table = try harness.window.table()
        table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        func cell(_ index: Int) throws -> ClipboardHistoryCopyCellView {
            try XCTUnwrap(table.view(atColumn: 0, row: index, makeIfNecessary: true) as? ClipboardHistoryCopyCellView)
        }
        func pin(in cell: NSView) throws -> ClipboardHistoryButton {
            try XCTUnwrap(cell.subviews.compactMap { $0 as? ClipboardHistoryButton }.first { $0.image != nil })
        }
        let pinned = try pin(in: cell(0))
        XCTAssertEqual(pinned.accessibilityLabel(), "Unpin Item")
        XCTAssertFalse(pinned.isHidden)
        XCTAssertTrue(pinned.accessibilityPerformPress())
        XCTAssertEqual(harness.calls.pins.last?.ids, [Fixture.id(0)])
        XCTAssertEqual(harness.calls.pins.last?.pinned, false)

        let row = try cell(1)
        let unpinned = try pin(in: row)
        XCTAssertTrue(unpinned.isHidden)
        let event = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: harness.window.window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        row.mouseEntered(with: event)
        XCTAssertFalse(unpinned.isHidden)
        XCTAssertEqual(unpinned.accessibilityLabel(), "Pin Item")
        unpinned.performClick(nil)
        XCTAssertEqual(harness.calls.pins.last?.ids, [Fixture.id(1)])
        XCTAssertEqual(harness.calls.pins.last?.pinned, true)
        row.mouseExited(with: event)
        XCTAssertTrue(unpinned.isHidden)
    }

    func testDoubleClickReturnSearchAndRefresh() throws {
        let snapshot = try Fixture.snapshot()
        let calls = Calls()
        let harness = makeHistory(calls: calls, query: { offset in
            calls.recordQuery(offset)
            return snapshot
        })
        defer { harness.window.close() }
        let table = try harness.window.table()
        let window = harness.window.window
        let clicked = ClickedTable()
        clicked.clicked = 0
        let doubleClick = try XCTUnwrap(table.doubleAction)
        XCTAssertTrue(NSApp.sendAction(doubleClick, to: table.target, from: clicked))
        table.keyDown(with: try key(kVK_Return, "\r", in: window))
        try harness.window.search(for: "First")
        let search = try XCTUnwrap(Fixture.descendants(of: harness.window.content).compactMap { $0 as? ClipboardHistorySearchField }.first)
        let editor = try XCTUnwrap(search.currentEditor() as? NSTextView)
        editor.keyDown(with: try key(kVK_Return, "\r", in: window))
        XCTAssertEqual(calls.restored.map(\.id), Array(repeating: snapshot.copies[0].id, count: 3))
        XCTAssertEqual(calls.restored.map(\.paste), [true, true, true])

        XCTAssertTrue(harness.window.content.performKeyEquivalent(with: try key(kVK_ANSI_R, "r", [.command], in: window)))
        Fixture.wait { calls.queries == [0, 0] && harness.model.snapshot != nil }
    }

    func testAnEmptyHistoryHasNoAppRow() throws {
        let empty = try Fixture.snapshot(kinds: []), full = try Fixture.snapshot(kinds: [.text])
        var snapshot = empty
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let header = try XCTUnwrap(harness.controller.view as? ClipboardHistoryContentView).header
        XCTAssertTrue(header.appChips.isHidden)
        XCTAssertLessThan(header.frame.height, header.search.frame.maxY + 24)
        snapshot = full
        harness.model.refresh()
        Fixture.wait { !header.appChips.isHidden }
        harness.window.settle()
        XCTAssertGreaterThanOrEqual(header.frame.height, header.appChips.frame.maxY)
    }

    func testAppChipsImageRowsAndEntryCount() throws {
        let snapshot = try Fixture.snapshot(kinds: [.text, .image])
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let content = try XCTUnwrap(harness.controller.view as? ClipboardHistoryContentView)
        let chips = content.header.appChips
        XCTAssertFalse(chips.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(chips.frame.height, 28)
        XCTAssertGreaterThan(chips.frame.minY, content.header.search.frame.maxY)
        XCTAssertEqual(chips.chipViews.map(\.name), [nil, "Notes"])
        XCTAssertTrue(chips.chipViews[0].isChosen)
        XCTAssertEqual(chips.chipViews[0].accessibilityLabel(), "All Apps")
        chips.chipViews[1].performClick(nil)
        Fixture.wait { chips.chosen == "Notes" }
        XCTAssertEqual(chips.chipViews.filter(\.isChosen).count, 1)
        assertControlsAreNamed(in: chips, "App filter")
        let spoken = chips.chipViews.compactMap(\.cell)
        XCTAssertEqual(spoken.map { $0.accessibilityLabel() }, ["All Apps", "Notes"])
        XCTAssertEqual(spoken.map { $0.accessibilityRole() }, [.radioButton, .radioButton])
        XCTAssertEqual(spoken.map { $0.accessibilityValue() as? Int }, [0, 1])

        XCTAssertEqual(ClipboardHistoryRowIconView.imageSize, NSSize(width: 216, height: 144))
        XCTAssertEqual(ClipboardHistoryCopyCellView.height(for: snapshot.copies[1], width: 600, hasPreview: true), 160)
        let tile = try XCTUnwrap(Fixture.descendants(of: content).compactMap { $0 as? ClipboardHistoryRowIconView }
            .first { $0.intrinsicContentSize == ClipboardHistoryRowIconView.imageSize })
        tile.frame = NSRect(origin: .zero, size: ClipboardHistoryRowIconView.imageSize)
        tile.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(Fixture.descendants(of: tile).compactMap { $0 as? NSImageView }.first { $0.image != nil })
        XCTAssertTrue(tile.bounds.insetBy(dx: -0.5, dy: -0.5).contains(picture.frame), "Fitted whole, never cropped")
        XCTAssertEqual(picture.frame.width / picture.frame.height, 1280.0 / 720.0, accuracy: 0.02)

        XCTAssertEqual(content.footer.summary.text, "2 of 2 entries", "Both copies come from Notes")
        chips.chipViews[0].performClick(nil)
        Fixture.wait { content.footer.summary.text == "2 entries" }
        XCTAssertEqual(content.footer.summary.text, "2 entries")
        content.list.onSelectionChange(Set(snapshot.copies.map(\.id)))
        XCTAssertEqual(content.footer.summary.text, "2 selected", "A selection of several takes the count's place")
    }

    func testMoreActionsAndClearHistoryAtTheFoot() throws {
        let snapshot = try Fixture.snapshot()
        let harness = makeHistory(query: { _ in snapshot }, delayClear: true)
        defer { harness.window.close() }
        let popup = try XCTUnwrap(Fixture.descendants(of: harness.window.content).compactMap { $0 as? NSPopUpButton }
            .first { $0.pullsDown })
        let menu = try XCTUnwrap(popup.menu)
        XCTAssertEqual(menu.items.dropFirst().map(menuTitle), [
            "Refresh", "—", "Never Collect From", "Plugin Settings"
        ])
        XCTAssertTrue(menu.items.dropFirst().allSatisfy { $0.isSeparatorItem || $0.image != nil })
        let clear = try XCTUnwrap(Fixture.descendants(of: harness.window.content)
            .compactMap { $0 as? HostCapsuleButton }.first { $0.title == "Clear History" })
        XCTAssertEqual(clear.role, .destructiveLink)
        XCTAssertEqual(clear.textStyle, HostStyle.Settings.Font.bodyStrong)
        clear.performClick(nil)
        XCTAssertEqual(harness.calls.more, ["ask"], "Nothing is cleared before the answer")
        XCTAssertTrue(clear.isEnabled, "Cancel leaves the list as it was")
        harness.calls.confirmed?()
        XCTAssertFalse(clear.isEnabled)
        for index in [3, 4] { send(menu.items[index]) }
        XCTAssertEqual(harness.calls.more, ["ask", "clear", "ignored", "plugin"])
        harness.calls.clearCompletion?(nil)
        Fixture.wait { harness.model.snapshot != nil && clear.isEnabled }
    }

    func testResetAppearsAndRemovesFilter() throws {
        let snapshot = try Fixture.snapshot()
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let table = try harness.window.table()
        XCTAssertNil(button("Reset", in: harness.window.content))
        try harness.window.search(for: "nothing")
        harness.window.settle()
        XCTAssertEqual(table.numberOfRows, 0)
        let reset = try XCTUnwrap(button("Reset", in: harness.window.content))
        let popup = try XCTUnwrap(reset.superview?.subviews.compactMap { $0 as? HostPopupButton }
            .min { $0.frame.minX < $1.frame.minX })
        XCTAssertTrue(reset.isBordered)
        XCTAssertNil(reset.contentTintColor)
        XCTAssertEqual(reset.frame.minY, popup.frame.minY)
        XCTAssertEqual(reset.frame.height, popup.frame.height)
        XCTAssertEqual(popup.frame.minX - reset.frame.maxX, 8)
        reset.performClick(nil)
        harness.window.settle()
        XCTAssertEqual(table.numberOfRows, 2)
        XCTAssertEqual(table.selectedRowIndexes, IndexSet(integer: 0))
        XCTAssertNil(button("Reset", in: harness.window.content))
    }

    func testPagingLoadsOnceAndShowsSpinner() throws {
        let first = try Fixture.snapshot(kinds: Array(repeating: .text, count: 24), next: 24)
        let next = try Fixture.snapshot(kinds: [.text], start: 24)
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let calls = Calls()
        let harness = makeHistory(calls: calls, query: { offset in
            calls.recordQuery(offset)
            if offset == 0 { return first }
            release.wait()
            return next
        })
        defer { harness.window.close() }
        let table = try harness.window.table()
        XCTAssertEqual(calls.queries, [0])
        table.scrollRowToVisible(23)
        Fixture.wait { harness.model.isLoadingMore && table.numberOfRows == 25 && calls.queries == [0, 24] }
        table.scrollRowToVisible(24)
        harness.window.settle()
        let pagingRow = try XCTUnwrap(table.view(atColumn: 0, row: 24, makeIfNecessary: false))
        XCTAssertTrue(Fixture.descendants(of: pagingRow).contains { $0 is NSProgressIndicator })
        XCTAssertEqual(calls.queries, [0, 24])
        release.signal()
        Fixture.wait { !harness.model.isLoadingMore && harness.model.snapshot?.copies.count == 25 }
        XCTAssertNil(harness.model.snapshot?.nextOffset)
        XCTAssertEqual(calls.queries, [0, 24])
    }

    func testHoverShowsViewAndImageTileOpensCopy() throws {
        let snapshot = try Fixture.snapshot(kinds: [.text, .image])
        let harness = makeHistory(query: { _ in snapshot })
        defer { harness.window.close() }
        let table = try harness.window.table()
        let row = try XCTUnwrap(table.view(atColumn: 0, row: 1, makeIfNecessary: false) as? ClipboardHistoryCopyCellView)
        XCTAssertNil(button("View", in: row))
        XCTAssertTrue(row.trackingAreas.contains { $0.options.contains(.activeAlways) })
        let nativeWindow = harness.window.window
        let event = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: nativeWindow.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        row.mouseEntered(with: event)
        XCTAssertEqual(button("View", in: row)?.toolTip, "View the image (Space)")
        row.mouseExited(with: event)
        XCTAssertNil(button("View", in: row))

        let tile = try XCTUnwrap(Fixture.descendants(of: row).compactMap { $0 as? ClipboardHistoryRowIconView }.first)
        let point = NSPoint(x: tile.frame.midX, y: tile.frame.midY)
        XCTAssertTrue(tile.hitTest(point) === tile)
        tile.mouseDown(with: try mouse(.leftMouseDown, point: row.convert(point, to: nil), in: nativeWindow))
        XCTAssertEqual(harness.calls.opened, [snapshot.copies[1].id])
    }

    func testCollectionOffIsSaidOnceWithTurnOn() throws {
        func shown(_ harness: History) -> [String] {
            Fixture.descendants(of: harness.controller.view).compactMap { $0 as? HostLabel }
                .filter { !$0.isHiddenOrHasHiddenAncestor && $0.text.contains("Collection is off") }.map(\.text)
        }
        let empty = makeHistory(query: { _ in ClipboardHistorySnapshot(state: .off, entries: [], nextOffset: nil, expiresAt: nil) })
        defer { empty.window.close() }
        XCTAssertEqual(shown(empty), ["Collection is off, so nothing you copy shows here."])
        try XCTUnwrap(button("Turn On", in: empty.controller.view)).performClick(nil)
        XCTAssertEqual(empty.calls.more, ["turn on"])

        let kept = try Fixture.snapshot(kinds: [.text])
        let entries = makeHistory(query: { _ in ClipboardHistorySnapshot(state: .paused, entries: kept.entries, nextOffset: nil, expiresAt: nil) })
        defer { entries.window.close() }
        XCTAssertEqual(shown(entries), ["Collection is off. Entries stay here until they expire."])
        XCTAssertNotNil(button("Turn On", in: entries.controller.view))

        let collecting = makeHistory(query: { _ in ClipboardHistorySnapshot(state: .collecting, entries: [], nextOffset: nil, expiresAt: nil) })
        defer { collecting.window.close() }
        XCTAssertNil(button("Turn On", in: collecting.controller.view))
    }

    func testDeleteSelectsTheCopyThatTakesItsPlace() throws {
        let first = try Fixture.snapshot(kinds: [.text, .text, .text])
        let retained = ClipboardHistorySnapshot(state: first.state, entries: first.entries.filter { $0.id != Fixture.id(1) }, nextOffset: nil, expiresAt: nil)
        let calls = Calls()
        let harness = makeHistory(calls: calls, query: { offset in
            calls.recordQuery(offset)
            return calls.queries.count == 1 ? first : retained
        })
        defer { harness.window.close() }
        let table = try harness.window.table()
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        table.keyDown(with: try key(kVK_Delete, "\u{7f}", in: harness.window.window))
        XCTAssertTrue(calls.deleted.isEmpty)
        table.keyDown(with: try key(kVK_Delete, "\u{7f}", [.command], in: harness.window.window))
        Fixture.wait { harness.model.snapshot == retained && table.numberOfRows == 2 }
        XCTAssertEqual(calls.deleted, [[Fixture.id(1)]])
        XCTAssertEqual(table.selectedRowIndexes, IndexSet(integer: 1))
        table.keyDown(with: try key(kVK_Return, "\r", in: harness.window.window))
        XCTAssertEqual(calls.restored.map(\.id), [Fixture.id(2)])
    }

    func testTextDetailCanCollapseAndExpandWithoutLosingItsSelection() throws {
        let detail = ClipboardHistoryTextDetailContentView(original: "hello", dropsOtherFormats: false, source: "Notes",
            restore: { _, _ in XCTFail("Layout must not copy") }, save: { _, _, _ in XCTFail("Layout must not save") })
        let fixture = ClipboardHistoryTestWindow(detail)
        defer { fixture.close() }
        fixture.settle()
        let editor = try XCTUnwrap(Fixture.descendants(of: detail).compactMap { $0 as? NSTextView }.first)
        let scroll = try XCTUnwrap(editor.enclosingScrollView)
        let original = detail.frame.size
        let height = scroll.frame.height
        editor.setSelectedRange(NSRange(location: 1, length: 3))
        XCTAssertGreaterThan(height, 0)
        XCTAssertEqual(scroll.contentView.fittingSize.height, 0)
        detail.setFrameSize(NSSize(width: original.width, height: 126))
        detail.layoutSubtreeIfNeeded()
        XCTAssertEqual(scroll.frame.height, 0)
        detail.setFrameSize(original)
        detail.layoutSubtreeIfNeeded()
        XCTAssertEqual(scroll.frame.height, height)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 3))
        XCTAssertEqual(editor.string, "hello")
    }

    func testTextDetailShortcutsAndLiveCharacterCount() throws {
        var restored: [(String, Bool)] = []
        var saved: [(String, Bool)] = []
        var completeSave: ((String?) -> Void)?
        let detail = ClipboardHistoryTextDetailContentView(original: "hello", dropsOtherFormats: true, source: "Notes",
            restore: { restored.append(($0, $1)) }, save: { value, asNew, completion in
                saved.append((value, asNew))
                completeSave = completion
            })
        let fixture = ClipboardHistoryTestWindow(detail)
        defer { fixture.close() }
        fixture.settle()
        let editor = try XCTUnwrap(Fixture.descendants(of: detail).compactMap { $0 as? NSTextView }.first)
        let save = try XCTUnwrap(button("Save", in: detail))
        XCTAssertFalse(save.isEnabled)
        XCTAssertFalse(detail.performKeyEquivalent(with: try key(kVK_ANSI_S, "s", [.command], in: fixture.window)))
        editor.insertText("!", replacementRange: NSRange(location: 5, length: 0))
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(Fixture.descendants(of: detail).compactMap { $0 as? HostLabel }.contains { $0.text == "6 characters, Notes" })
        XCTAssertTrue(detail.performKeyEquivalent(with: try key(kVK_ANSI_S, "s", [.command], in: fixture.window)))
        XCTAssertFalse(save.isEnabled)
        XCTAssertEqual(saved.map { $0.0 }, ["hello!"])
        XCTAssertEqual(saved.map { $0.1 }, [false])
        completeSave?("Could not save.")
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(detail.performKeyEquivalent(with: try key(kVK_ANSI_S, "S", [.command, .shift], in: fixture.window)))
        XCTAssertEqual(saved.map { $0.1 }, [false, true])
        XCTAssertTrue(detail.performKeyEquivalent(with: try key(kVK_Return, "\r", [.command], in: fixture.window)))
        XCTAssertEqual(restored.map { $0.0 }, ["hello!"])
        XCTAssertEqual(restored.map { $0.1 }, [true])
    }

    func testImageDetailShortcuts() throws {
        let image = try XCTUnwrap(NSImage(data: try Fixture.image()))
        var restored: [Bool] = []
        let detail = ClipboardHistoryImageDetailContentView(image: image, source: "Notes") { restored.append($0) }
        let fixture = ClipboardHistoryTestWindow(detail)
        defer { fixture.close() }
        fixture.settle()
        let scroll = try XCTUnwrap(Fixture.descendants(of: detail).compactMap { $0 as? NSScrollView }.first)
        let whole = min(scroll.frame.width / 96, scroll.frame.height / 54)
        XCTAssertGreaterThan(whole, 1)
        for (keyCode, characters, magnification) in [(kVK_ANSI_Minus, "-", 0.8), (kVK_ANSI_Equal, "=", 1.0),
                                                     (kVK_ANSI_9, "9", whole), (kVK_ANSI_Equal, "=", whole * 1.25),
                                                     (kVK_ANSI_0, "0", 1.0)] {
            XCTAssertTrue(detail.performKeyEquivalent(with: try key(keyCode, characters, [.command], in: fixture.window)))
            XCTAssertEqual(scroll.magnification, magnification, accuracy: 0.01)
        }
        XCTAssertTrue(detail.performKeyEquivalent(with: try key(kVK_Return, "\r", [.command], in: fixture.window)))
        XCTAssertEqual(restored, [true])
    }

    private final class ClickedTable: NSTableView {
        var clicked = -1
        override var clickedRow: Int { clicked }
    }

    private final class Calls {
        private let lock = NSLock()
        private var offsets: [Int] = []
        var restored: [(id: UUID, paste: Bool)] = []
        var opened: [UUID] = []
        var deleted: [Set<UUID>] = []
        var pins: [(pinned: Bool, ids: Set<UUID>)] = []
        var more: [String] = []
        var confirmed: (() -> Void)?
        var clearCompletion: ((String?) -> Void)?
        var queries: [Int] { lock.withLock { offsets } }

        func recordQuery(_ offset: Int) { lock.withLock { offsets.append(offset) } }
    }

    private struct History {
        let controller: ClipboardHistoryViewController
        let model: ClipboardHistoryWindowModel
        let window: ClipboardHistoryTestWindow
        let calls: Calls
    }

    private func makeHistory(calls: Calls = Calls(), query: @escaping (Int) throws -> ClipboardHistorySnapshot,
                             delayClear: Bool = false) -> History {
        let model = ClipboardHistoryWindowModel(query: query)
        let controller = ClipboardHistoryViewController(model: model, actions: .init(
            turnOnCollection: { calls.more.append("turn on") }, openPluginSettings: { calls.more.append("plugin") },
            openIgnoredApplications: { calls.more.append("ignored") }, confirmClearing: { clear in
                calls.more.append("ask")
                calls.confirmed = clear
            }, clearHistory: { completion in
                calls.more.append("clear")
                if delayClear { calls.clearCompletion = completion } else { completion(nil) }
            }, restore: { calls.restored.append(($0, $1)) }, open: { calls.opened.append($0.id) },
            deleteCopies: { ids, completion in calls.deleted.append(ids); completion(nil) },
            setPinned: { pinned, ids, completion in calls.pins.append((pinned, ids)); completion(nil) }))
        let window = ClipboardHistoryTestWindow(controller.view)
        model.refresh()
        Fixture.wait { model.snapshot != nil }
        window.settle()
        return History(controller: controller, model: model, window: window, calls: calls)
    }

    private func button(_ title: String, in view: NSView) -> NSButton? {
        Fixture.descendants(of: view).compactMap { $0 as? NSButton }.first { $0.title == title && !$0.isHiddenOrHasHiddenAncestor }
    }

    private func send(_ item: NSMenuItem) {
        guard let action = item.action else { XCTFail("Expected a menu action"); return }
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }

    private func menuTitle(_ item: NSMenuItem) -> String { item.isSeparatorItem ? "—" : item.title }

    private func menu(at row: Int, table: NSTableView, window: NSWindow) throws -> NSMenu {
        let rect = table.rect(ofRow: row)
        let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        return try XCTUnwrap(table.menu(for: try mouse(.rightMouseDown, point: point, in: window)))
    }

    private func mouse(_ kind: NSEvent.EventType, point: NSPoint, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }

    private func key(_ keyCode: Int, _ characters: String, _ modifiers: NSEvent.ModifierFlags = [],
                     in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(keyCode)))
    }
}
