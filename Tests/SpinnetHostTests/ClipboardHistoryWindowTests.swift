import SpinnetTestSupport
import AppKit
import Carbon
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

final class ClipboardHistoryWindowTests: XCTestCase {
    func testSearchingKeepsTheSearchFieldFocusedWhileTheSelectionMoves() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        for (index, text) in ["alpha", "beta", "gamma"].enumerated() {
            try store.observe(changeCount: index + 1, content: .init(text: text, type: .text),
                              sourceName: "Notes", sourceBundleID: "notes")
        }
        let controller = ClipboardHistoryWindow(
            pluginID: PluginID("com.example.history"),
            query: { offset in try store.query(dataTypes: ["text"], offset: offset) },
            restoration: { _ in [] }, turnOnCollection: {}, openPluginSettings: {}, openIgnoredApplications: {},
            entryCount: { 0 }, clearHistory: { $0(nil) }, deleteCopies: { $1(nil) }, notify: { _ in }
        )
        let window = try XCTUnwrap(controller.window)
        defer { controller.close() }
        controller.present()
        pump { controller.model.snapshot != nil }

        let field = try XCTUnwrap(Self.searchField(in: try XCTUnwrap(window.contentView)))
        XCTAssertTrue(window.makeFirstResponder(field))
        pump()

        for character in ["b", "e"] {
            let editor = try XCTUnwrap(window.firstResponder as? NSTextView, "\(String(describing: window.firstResponder)) has focus")
            XCTAssertTrue(editor.delegate === field, "the search field lost focus before \"\(character)\"")
            editor.insertText(character, replacementRange: editor.selectedRange())
            pump()
        }

        XCTAssertEqual(field.stringValue, "be")
        XCTAssertTrue((window.firstResponder as? NSTextView)?.delegate === field, "the search field lost focus")
    }

    func testRegainingTheKeyboardKeepsAnUnchangedList() throws {
        let (controller, store) = try makeWindow(texts: ["alpha", "beta"])
        defer { controller.close() }
        let model = controller.model
        pump { model.snapshot != nil && !model.isLoading }
        let regainKey = { controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification)) }
        var published: [Int?] = []
        var loads = 0
        let snapshots = model.$snapshot.dropFirst().sink { published.append($0?.copies.count) }
        let loading = model.$isLoading.dropFirst().sink { if $0 { loads += 1 } }
        defer { snapshots.cancel(); loading.cancel() }

        regainKey()
        for _ in 0..<5 { pump() }
        XCTAssertEqual(published, [], "An unchanged history leaves the list alone")

        try store.observe(changeCount: 100, content: .init(text: "gamma", type: .text),
                          sourceName: "Notes", sourceBundleID: "notes")
        regainKey()
        pump { model.snapshot?.copies.count == 3 }
        XCTAssertEqual(published, [3], "A new copy appears without emptying the list first")
        XCTAssertEqual(loads, 0, "The list never gives way to the loading state")
    }

    func testTheOpenListFollowsWhatIsCopied() throws {
        let (controller, store) = try makeWindow(texts: ["alpha"])
        defer { controller.close() }
        let model = controller.model
        model.refresh()
        XCTAssertTrue(model.isLoading)
        try store.observe(changeCount: 100, content: .init(text: "beta", type: .text), sourceName: "Notes", sourceBundleID: "notes")
        controller.historyDidChange()
        pump { model.snapshot?.copies.count == 2 }
        XCTAssertEqual(model.snapshot?.copies.count, 2)

        try store.observe(changeCount: 101, content: .init(text: "gamma", type: .text), sourceName: "Notes", sourceBundleID: "notes")
        controller.historyDidChange()
        pump { model.snapshot?.copies.count == 3 }
        XCTAssertEqual(model.snapshot?.copies.count, 3)
        XCTAssertFalse(model.isLoading)
    }

    func testRecheckKeepsLoadedPagesAndDropsUnreadableHistory() throws {
        let first = try ClipboardHistoryTestFixture.snapshot(next: 2)
        let second = try ClipboardHistoryTestFixture.snapshot(start: 2)
        var denied = false
        var offsets: [Int] = []
        let model = ClipboardHistoryWindowModel(query: { offset in
            offsets.append(offset)
            if denied { throw PluginHostServiceError.unavailable("History could not be read") }
            return offset == 0 ? first : second
        })
        model.refresh()
        pump { model.snapshot != nil }
        XCTAssertEqual(model.copies, first.copies)
        XCTAssertTrue(model.canLoadMore)
        model.loadMore()
        pump { model.snapshot?.copies.count == 4 }
        XCTAssertEqual(model.copies, first.appending(second).copies)
        XCTAssertFalse(model.canLoadMore)

        model.recheck()
        pump { offsets.count == 4 }
        for _ in 0..<5 { pump() }
        XCTAssertEqual(offsets, [0, 2, 0, 2])
        XCTAssertEqual(model.snapshot?.copies.count, 4)

        denied = true
        model.recheck()
        pump { model.error != nil }
        XCTAssertEqual(model.error, PluginHostServiceError.unavailable("History could not be read").localizedDescription)
        XCTAssertNil(model.snapshot)
        XCTAssertTrue(model.copies.isEmpty)
        XCTAssertFalse(model.canLoadMore)
    }

    func testSpaceOpensAndClosesTheSelectedCopyWhileTheListKeepsTheKeyboard() throws {
        let (controller, store) = try makeWindow(texts: ["space bar"])
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        _ = store
        controller.model.isPinned = true
        func detail() -> NSWindow? { NSApp.windows.first { $0 !== window && $0.title == "space bar" && $0.isVisible } }

        for round in 1...3 {
            XCTAssertTrue(window.firstResponder is NSTableView, "round \(round): the list has the keyboard")
            try key(49, " ", in: window)
            pump { detail() != nil }
            let opened = try XCTUnwrap(detail(), "round \(round): space opened the copy")
            XCTAssertEqual(opened.level, .floating, "the detail must stay above ordinary App windows with its pinned history")
            XCTAssertTrue(opened.parent === window, "the detail stays ordered above its history")
            controller.model.isPinned = false
            XCTAssertEqual(opened.level, .normal, "the open detail follows Unpin")
            controller.model.isPinned = true
            XCTAssertEqual(opened.level, .floating, "the open detail follows Pin")
            XCTAssertEqual((opened as? NSPanel)?.becomesKeyOnlyIfNeeded, true, "the detail leaves the keyboard to the list")
            XCTAssertTrue(window.firstResponder is NSTableView, "round \(round): the list kept the keyboard")
            try key(49, " ", in: window)
            pump { detail() == nil }
            XCTAssertNil(detail(), "round \(round): space closed it")
            XCTAssertNil(opened.parent, "closing a detail removes its window relationship")
        }
    }

    /// AppKit's pick of a first control depends on the Mac's Keyboard
    /// navigation setting, so the test makes the search field that pick.
    func testTheListHasTheKeyboardWheneverTheHistoryOpens() throws {
        let (controller, _) = try makeWindow(texts: ["oldest", "older", "newest"], present: false)
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let search = try XCTUnwrap(Self.searchField(in: try XCTUnwrap(window.contentView)))
        window.initialFirstResponder = search

        for round in 1...2 {
            controller.present()
            pump { controller.model.snapshot != nil }
            let table = try XCTUnwrap(window.firstResponder as? NSTableView,
                                      "round \(round): \(String(describing: window.firstResponder)) has the keyboard")
            let first = table.selectedRow
            try key(125, "\u{F701}", in: window)
            XCTAssertGreaterThan(table.selectedRow, first, "round \(round): Down selects the next copy")
            XCTAssertTrue(window.makeFirstResponder(search), "the history closes during a search")
            controller.close()
            pump()
        }
    }

    func testASearchBegunWhileTheHistoryLoadsKeepsTheKeyboard() throws {
        let (controller, _) = try makeWindow(texts: ["older", "newer"], present: false)
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let search = try XCTUnwrap(Self.searchField(in: try XCTUnwrap(window.contentView)))
        controller.present()
        XCTAssertNil(controller.model.snapshot)
        XCTAssertTrue(window.makeFirstResponder(search))
        let editor = try XCTUnwrap(search.currentEditor() as? NSTextView)
        editor.insertText("new", replacementRange: editor.selectedRange())
        pump { controller.model.snapshot != nil }
        XCTAssertTrue((window.firstResponder as? NSTextView)?.delegate === search)
        XCTAssertEqual(search.stringValue, "new")
    }

    func testCommandDeleteDeletesTheSelectionAndDeleteAloneDoesNot() throws {
        var deleted: [Set<UUID>] = []
        let (controller, store) = try makeWindow(texts: ["keep", "remove"], deleteCopies: { deleted.append($0); $1(nil) })
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let selected = try XCTUnwrap(store.query(dataTypes: ["text"]).copies.first?.id)
        XCTAssertTrue(window.firstResponder is NSTableView)

        try key(51, "\u{7f}", in: window)
        pump()
        XCTAssertEqual(deleted, [], "Delete alone does not delete")

        try key(51, "\u{7f}", modifiers: .command, in: window)
        pump { !deleted.isEmpty }
        XCTAssertEqual(deleted, [[selected]])
    }

    func testCommandPPinsTheSelectedItemWithoutPinningTheWindowOrLosingTheLoadedPage() throws {
        let count = ClipboardHistoryBudgets.maximumCopiesPerPage + 2
        let (controller, store) = try makeWindow(texts: (0..<count).map { "Note \($0)" })
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let table = try XCTUnwrap(window.firstResponder as? NSTableView)
        let model = controller.model
        model.loadMore()
        pump { model.copies.count == count && table.numberOfRows == count }
        let oldest = try XCTUnwrap(model.copies.last)
        table.selectRowIndexes(IndexSet(integer: count - 1), byExtendingSelection: false)
        table.scrollRowToVisible(count - 1)
        var lostList = false
        let watch = model.$snapshot.sink { if $0 == nil { lostList = true } }
        defer { watch.cancel() }

        try key(kVK_ANSI_P, "p", modifiers: .command, in: window)
        pump { model.copies.first?.isPinned == true && table.selectedRow == 0 }
        XCTAssertEqual(model.copies.first?.id, oldest.id)
        XCTAssertEqual(try store.queryForWindow().pinnedCopyIDs, [oldest.id])
        XCTAssertTrue(table.visibleRect.intersects(table.rect(ofRow: 0)))
        XCTAssertEqual(table.selectedRow, 0)
        XCTAssertEqual(window.level, .normal)
        XCTAssertFalse(model.isPinned)
        XCTAssertTrue(window.firstResponder === table)

        try key(kVK_ANSI_P, "p", modifiers: .command, in: window)
        pump { model.copies.last == oldest && table.selectedRow == count - 1 }
        XCTAssertEqual(model.copies.last, oldest)
        XCTAssertEqual(table.selectedRow, count - 1)
        XCTAssertTrue(table.visibleRect.intersects(table.rect(ofRow: count - 1)))
        XCTAssertFalse(lostList)
    }

    func testPinPersistsAcrossControllersAndUnpinKeepsTheCurrentSize() throws {
        let suite = TestDefaults.suite("Spinnet.history-pin")
        let defaults = TestDefaults.open(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let pluginID = PluginID("com.example.history")
        let pins = PluginViewPins(defaults: defaults)
        let (controller, _) = try makeWindow(texts: ["pinned"], pins: pins)
        let window = try XCTUnwrap(controller.window as? NSPanel)
        defer { controller.close() }
        XCTAssertTrue(window.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(window.isRestorable)
        XCTAssertFalse(window.hidesOnDeactivate)
        XCTAssertEqual(window.level, .normal)

        controller.model.isPinned = true
        window.setFrame(NSRect(x: window.frame.minX + 12, y: window.frame.minY + 12, width: 720, height: 700), display: true)
        pump()
        let frame = window.frame
        XCTAssertEqual(window.level, .floating)
        XCTAssertTrue(window.isFloatingPanel)
        controller.close()

        let restoredPins = PluginViewPins(defaults: defaults)
        XCTAssertTrue(restoredPins.isPinned(pluginID))
        let (reopened, _) = try makeWindow(texts: ["pinned"], pins: restoredPins)
        defer { reopened.close() }
        let restoredWindow = try XCTUnwrap(reopened.window)
        XCTAssertEqual(restoredWindow.frame, PluginPanelLayout.constrain(frame, to: PluginPanelScreen.current()))
        XCTAssertEqual(restoredWindow.level, .floating)
        let pinnedFrame = restoredWindow.frame
        reopened.model.isPinned = false
        XCTAssertEqual(restoredWindow.frame, pinnedFrame, "Unpin does not resize or move the window")
        XCTAssertEqual(restoredWindow.level, .normal)
        reopened.close()
        reopened.present()
        pump()
        XCTAssertEqual(restoredWindow.contentRect(forFrameRect: restoredWindow.frame).size, NSSize(width: 640, height: 640))
        XCTAssertFalse(PluginViewPins(defaults: defaults).isPinned(pluginID))
        XCTAssertFalse(restoredPins.isPinned(PluginID("com.example.other")), "Pin belongs only to the requesting Plugin")
    }

    func testPastingKeepsPinnedHistoryOpenAndClosesUnpinnedHistory() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let paster = ClipboardHistoryPaster(pasteboard: board, isTrusted: { false }, sendPaste: { XCTFail("No real paste in this test"); return false })
        let (controller, _) = try makeWindow(texts: ["paste me"], paster: paster)
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        controller.model.isPinned = true
        try key(36, "\r", in: window)
        pump { board.string(forType: .string) == "paste me" }
        XCTAssertEqual(board.string(forType: .string), "paste me")
        XCTAssertTrue(window.isVisible, "Paste leaves a pinned history open")
        XCTAssertNotNil(controller.model.snapshot)

        window.makeKeyAndOrderFront(nil)
        controller.model.focusList()
        pump()
        try key(49, " ", in: window)
        pump { NSApp.windows.contains { $0 !== window && $0.title == "paste me" && $0.isVisible } }
        XCTAssertTrue(NSApp.windows.contains { $0 !== window && $0.title == "paste me" && $0.isVisible })
        let focusRequests = controller.model.listFocusRequests
        try key(36, "\r", in: window)
        pump { !NSApp.windows.contains { $0 !== window && $0.title == "paste me" && $0.isVisible } }
        XCTAssertEqual(controller.model.listFocusRequests, focusRequests, "Paste does not focus the history again")
        XCTAssertTrue(window.isVisible)

        controller.model.isPinned = false
        try key(36, "\r", in: window)
        pump { !window.isVisible }
        XCTAssertFalse(window.isVisible, "Paste closes an unpinned history")
        XCTAssertNil(controller.model.snapshot)
    }

    func testFocusRequestedDuringRefreshReturnsToTheListAndSpaceOpensDetail() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        try store.observe(changeCount: 1, content: .init(text: "refresh focus", type: .text),
                          sourceName: "Notes", sourceBundleID: "notes")

        let queryLock = NSLock()
        let releaseQuery = DispatchSemaphore(value: 0)
        defer { releaseQuery.signal() }
        var blockNextQuery = false
        var queryIsBlocked = false
        let controller = ClipboardHistoryWindow(
            pluginID: PluginID("com.example.history"),
            query: { offset in
                let shouldBlock = queryLock.withLock {
                    guard blockNextQuery else { return false }
                    blockNextQuery = false
                    queryIsBlocked = true
                    return true
                }
                if shouldBlock { releaseQuery.wait() }
                return try store.query(dataTypes: ["text"], offset: offset)
            },
            restoration: { try store.restoration(copyID: $0, dataTypes: ["text"]) },
            turnOnCollection: {}, openPluginSettings: {}, openIgnoredApplications: {},
            entryCount: { 0 }, clearHistory: { $0(nil) }, deleteCopies: { $1(nil) }, notify: { _ in }
        )
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let content = try XCTUnwrap(window.contentView)
        func containsTable(_ view: NSView) -> Bool {
            view is NSTableView || view.subviews.contains(where: containsTable)
        }

        controller.present()
        controller.model.isPinned = true
        pump { controller.model.snapshot != nil && window.firstResponder is NSTableView }
        _ = try XCTUnwrap(window.firstResponder as? NSTableView, "The initial list has the keyboard")

        queryLock.withLock { blockNextQuery = true }
        controller.model.refresh()
        pump { queryLock.withLock { queryIsBlocked } && !containsTable(content) }
        XCTAssertTrue(queryLock.withLock { queryIsBlocked }, "The refresh query reached its gate")
        XCTAssertTrue(controller.model.isLoading)
        XCTAssertNil(controller.model.snapshot)
        XCTAssertFalse(containsTable(content), "Loading temporarily removes the list")

        controller.model.focusList()
        pump { controller.model.isLoading && !containsTable(content) }
        releaseQuery.signal()
        pump { controller.model.snapshot != nil && !controller.model.isLoading && window.firstResponder is NSTableView }
        XCTAssertNotNil(controller.model.snapshot)
        XCTAssertFalse(controller.model.isLoading)
        XCTAssertTrue(window.firstResponder is NSTableView,
                      "A focus request made while loading reaches the rebuilt list; responder: \(String(describing: window.firstResponder))")

        try key(49, " ", in: window)
        func detailIsVisible() -> Bool {
            NSApp.windows.contains { $0 !== window && $0.title == "refresh focus" && $0.isVisible }
        }
        pump { detailIsVisible() }
        XCTAssertTrue(detailIsVisible(), "Space opens the selected copy after refresh")
    }

    @MainActor
    func testClearHistoryAsksInASheetThatLeavesTheWindowOpen() throws {
        for pinned in [false, true] {
            var clears = 0
            let (controller, _) = try makeWindow(texts: ["alpha", "beta"], clearHistory: { clears += 1; $0(nil) })
            defer { controller.close() }
            let window = try XCTUnwrap(controller.window)
            controller.model.isPinned = pinned
            let clear = try XCTUnwrap(Self.button("Clear History", in: try XCTUnwrap(window.contentView)))
            func sheets() -> [NSWindow] { NSApp.windows.filter { $0.sheetParent === window && $0.isVisible } }
            func ask() throws -> NSWindow {
                clear.performClick(nil)
                pump { !sheets().isEmpty }
                return try XCTUnwrap(sheets().first)
            }

            var sheet = try ask()
            XCTAssertTrue(sheet.styleMask.contains(.nonactivatingPanel))
            XCTAssertEqual(sheet.accessibilityLabel(), "Clear Clipboard History?")
            XCTAssertTrue(Self.texts(in: try XCTUnwrap(sheet.contentView))
                .contains("All 2 entries will be deleted. You can undo this for 8 seconds."))
            clear.performClick(nil)
            pump()
            XCTAssertEqual(sheets().count, 1, "Pressing again adds no second sheet")
            XCTAssertTrue(window.isVisible, "pinned: \(pinned)")

            try key(kVK_Return, "\r", in: sheet)
            pump()
            XCTAssertEqual(sheets().count, 1, "Return does nothing")
            try key(kVK_Escape, "\u{1B}", in: sheet)
            pump { sheets().isEmpty }
            XCTAssertTrue(sheets().isEmpty)
            XCTAssertEqual(clears, 0)
            XCTAssertTrue(window.isVisible, "Esc closes the sheet alone")

            sheet = try ask()
            try XCTUnwrap(Self.button("Cancel", in: try XCTUnwrap(sheet.contentView))).performClick(nil)
            pump { sheets().isEmpty }
            XCTAssertEqual(clears, 0)

            sheet = try ask()
            try XCTUnwrap(Self.button("Clear History", in: try XCTUnwrap(sheet.contentView))).performClick(nil)
            pump { sheets().isEmpty }
            XCTAssertEqual(clears, 1)
            XCTAssertTrue(window.isVisible)

            sheet = try ask()
            controller.close()
            pump()
            XCTAssertFalse(sheet.isVisible, "The sheet closes with its window")
            XCTAssertEqual(clears, 1)
        }
    }

    @MainActor
    func testClearHistoryAsksNothingWhenEmpty() throws {
        var clears = 0
        let (controller, _) = try makeWindow(texts: [], clearHistory: { clears += 1; $0(nil) })
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        try XCTUnwrap(Self.button("Clear History", in: try XCTUnwrap(window.contentView))).performClick(nil)
        pump()
        XCTAssertFalse(NSApp.windows.contains { $0.sheetParent === window && $0.isVisible })
        XCTAssertEqual(clears, 0)
    }

    private static func button(_ title: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == title { return button }
        return view.subviews.lazy.compactMap { Self.button(title, in: $0) }.first
    }

    private static func texts(in view: NSView) -> [String] {
        ((view as? HostLabel).map { [$0.text] } ?? []) + view.subviews.flatMap(texts)
    }

    private func makeWindow(texts: [String], pins: PluginViewPins = PluginViewPins(defaults: nil),
                            paster: ClipboardHistoryPaster = ClipboardHistoryPaster(), present: Bool = true,
                            clearHistory: @escaping (@escaping (String?) -> Void) -> Void = { $0(nil) },
                            deleteCopies: @escaping (Set<UUID>, @escaping (String?) -> Void) -> Void = { $1(nil) })
        throws -> (ClipboardHistoryWindow, ClipboardHistoryStore) {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        for (index, text) in texts.enumerated() {
            try store.observe(changeCount: index + 1, content: .init(text: text, type: .text), sourceName: "Notes", sourceBundleID: "notes")
        }
        let suite = TestDefaults.suite("Spinnet.item-pin")
        let defaults = TestDefaults.open(suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let settings = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        settings.onWillChange = { XCTFail("Pinning an item must not reset the clipboard baseline") }
        let controller = ClipboardHistoryWindow(
            pluginID: PluginID("com.example.history"), pins: pins,
            query: { offset in try store.queryForWindow(offset: offset) },
            restoration: { try store.restoration(copyID: $0, dataTypes: ["text"]) },
            turnOnCollection: {}, openPluginSettings: {}, openIgnoredApplications: {},
            entryCount: { store.copyCount }, clearHistory: clearHistory, deleteCopies: deleteCopies,
            setPinned: settings.setPinned, notify: { _ in }, paster: paster
        )
        if present {
            controller.present()
            pump { controller.model.snapshot != nil }
        }
        return (controller, store)
    }

    private func key(_ code: Int, _ characters: String, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: UInt16(code)))
        window.press(key: event)
    }

    private func pump(until condition: () -> Bool = { true }) {
        let deadline = Date().addingTimeInterval(2)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    private static func searchField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable, field.accessibilityLabel() == "Search" { return field }
        for subview in view.subviews { if let found = searchField(in: subview) { return found } }
        return nil
    }

}
