import XCTest
@testable import SpinnetCore

final class ClipboardHistoryPinTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var file: URL { directory.appendingPathComponent("history.json") }
    private var now = Date()
    private var store: ClipboardHistoryStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        store = try open()
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
    }

    override func tearDownWithError() throws {
        store = nil
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    private func open() throws -> ClipboardHistoryStore {
        try ClipboardHistoryStore(fileURL: file, now: { [unowned self] in self.now })
    }

    private func copy(_ n: Int, text: String? = nil, session: ClipboardHistoryStore.ObservationSession? = nil) throws {
        try store.observe(changeCount: n, contents: [.init(text: text ?? "Entry \(n)", type: .text, itemIndex: 0)],
                          sourceName: "Notes", sourceBundleID: "notes", session: session)
    }

    func testPinnedCopySurvivesExpiryAndRelaunchWithoutExtendingPluginAccess() throws {
        try store.observe(changeCount: 1, contents: [
            .init(text: "Example", type: .text, itemIndex: 0),
            .init(text: "https://example.org", type: .url, itemIndex: 0)
        ], sourceName: "Safari", sourceBundleID: "safari")
        let group = try XCTUnwrap(store.query().copies.first)
        let text = try XCTUnwrap(group.representations.first { $0.contentType == .text })
        try copy(2)
        let before = try store.query()
        try store.applyControl(.setPinned(true, copyIDs: [group.id]))
        XCTAssertEqual(try store.query(), before, "Plugins still read in copy order")
        let window = try store.queryForWindow()
        XCTAssertEqual(window.copies.map(\.isPinned), [true, false])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(window), as: UTF8.self).contains("pinnedCopyIDs"))
        XCTAssertEqual(try store.readContent(entryID: text.id, dataTypes: ["text"], offset: 0, length: 7).data, Data("Example".utf8))

        now.addTimeInterval(86_400)
        store = try open()
        let retained = try store.queryForWindow()
        XCTAssertEqual(retained.pinnedCopyIDs, [group.id])
        XCTAssertEqual(retained.entries, group.representations)
        XCTAssertNil(retained.expiresAt)
        XCTAssertEqual(try store.restoration(copyID: group.id).first?.representations.count, 2)
        XCTAssertTrue(try store.query().entries.isEmpty)
        XCTAssertTrue(try store.query(dataTypes: ["text"]).entries.isEmpty)
        XCTAssertThrowsError(try store.readContent(entryID: text.id, dataTypes: ["text"], offset: 0, length: 7))

        try copy(3)
        XCTAssertEqual(try store.queryForWindow().expiresAt, now.addingTimeInterval(86_400))
        try store.applyControl(.setPinned(false, copyIDs: [group.id]))
        XCTAssertEqual(try store.queryForWindow().entries.map(\.text), ["Entry 3"])
        XCTAssertThrowsError(try store.restoration(copyID: group.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("clipboard-payloads/\(text.id)").path))
    }

    func testPinningAcrossPagesKeepsGroupsAndAnInFlightObservation() throws {
        try copy(0)
        let oldest = try XCTUnwrap(store.query().copies.first)
        let limit = ClipboardHistoryBudgets.maximumCopiesPerPage
        for n in 1...limit { try copy(n) }
        let inFlight = store.observationSession
        try store.applyControl(.setPinned(true, copyIDs: [oldest.id]))
        try copy(limit + 1, session: inFlight)
        let first = try store.queryForWindow()
        XCTAssertEqual(first.copies.first?.id, oldest.id)
        XCTAssertEqual(first.copies.count, limit)
        let page = try store.queryForWindow(offset: XCTUnwrap(first.nextOffset))
        let all = first.appending(page)
        XCTAssertNil(all.nextOffset)
        XCTAssertEqual(all.copies.count, limit + 2)
        XCTAssertEqual(all.copies.filter(\.isPinned).map(\.id), [oldest.id])
        XCTAssertEqual(all.entries.map(\.text), ["Entry 0"] + (1...limit + 1).reversed().map { "Entry \($0)" })
        XCTAssertEqual(try store.query(offset: limit).entries.last?.id, oldest.representations.first?.id)
        try store.applyControl(.setPinned(false, copyIDs: [oldest.id]))
        XCTAssertEqual(try store.queryForWindow(), try store.query())
        XCTAssertEqual(try store.queryForWindow(offset: limit).copies.last, oldest)
    }

    func testEditingAndRecopyingKeepThePinButSavingAsNewDoesNotInheritIt() throws {
        try copy(1)
        let original = try XCTUnwrap(store.query().copies.first)
        try store.applyControl(.setPinned(true, copyIDs: [original.id]))
        try store.applyControl(.replaceText(copyID: original.id, text: "Edited"))
        try store.applyControl(.addText("Saved separately", editedFrom: original.id))
        let edited = try store.queryForWindow()
        XCTAssertEqual(edited.entries.map(\.text), ["Edited", "Saved separately"])
        XCTAssertEqual(edited.copies.map(\.isPinned), [true, false])
        try copy(2, text: "Edited")
        XCTAssertEqual(try store.queryForWindow().pinnedCopyIDs, [original.id])
        XCTAssertEqual(store.copyCount, 2)
        try store.applyControl(.delete(copyIDs: [original.id]))
        XCTAssertTrue(try store.queryForWindow().pinnedCopyIDs.isEmpty)
        XCTAssertThrowsError(try store.applyControl(.setPinned(true, copyIDs: [original.id])))
    }

    func testLegacyInlineEntryUsesItsOwnIDAndCanBeClearedWhileCollectionIsOff() throws {
        let legacy = ClipboardHistoryEntry(id: UUID(), text: "Old note", contentType: .text,
            sourceApplicationName: "Notes", sourceBundleIdentifier: "notes", copiedAt: now)
        store = nil
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        archive["entries"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([legacy]))
        try JSONSerialization.data(withJSONObject: archive).write(to: file)
        store = try open()
        XCTAssertTrue(try store.queryForWindow().pinnedCopyIDs.isEmpty)
        try store.applyControl(.setPinned(true, copyIDs: [legacy.id]))
        try store.applyControl(.turnOff(deleteEntries: false))
        now.addTimeInterval(90 * 86_400)
        store = try open()
        let page = try store.queryForWindow()
        XCTAssertEqual(page.state, .off)
        XCTAssertEqual(page.pinnedCopyIDs, [legacy.id])
        XCTAssertEqual(try store.restoration(copyID: legacy.id).first?.representations.first?.data, Data(legacy.text.utf8))
        try store.applyControl(.turnOff(deleteEntries: true))
        XCTAssertEqual(try open().copyCount, 0)
    }

    func testPinningALargeImageGroupKeepsItsContinuationsAndPageBudget() throws {
        let preview = ClipboardImagePreview(pixelWidth: 128, pixelHeight: 128,
            thumbnail: Data(repeating: 1, count: ClipboardHistoryBudgets.maximumThumbnailBytes))
        let images = (0..<16).map { ClipboardContent(text: "Photo", type: .image, data: Data([UInt8($0)]),
            format: "public.png", imagePreview: preview, itemIndex: $0) }
        try store.observe(changeCount: 1, contents: images, sourceName: "Photos", sourceBundleID: "photos")
        let id = try XCTUnwrap(store.queryForWindow().continuingCopyID)
        try copy(2)
        XCTAssertEqual(try store.queryForWindow().entries.map(\.text), ["Entry 2"])
        try store.applyControl(.setPinned(true, copyIDs: [id]))
        let first = try store.queryForWindow()
        let second = try store.queryForWindow(offset: XCTUnwrap(first.nextOffset))
        for page in [first, second] {
            XCTAssertEqual(page.pinnedCopyIDs, [id])
            let bytes = try page.entries.reduce(0) { try $0 + JSONEncoder().encode($1).count }
            XCTAssertLessThanOrEqual(bytes, ClipboardHistoryBudgets.maximumPageBytes)
        }
        XCTAssertEqual(first.continuingCopyID, id)
        XCTAssertNil(first.expiresAt)
        let combined = first.appending(second)
        XCTAssertEqual(combined.copies.map(\.isPinned), [true, false])
        XCTAssertEqual(combined.copies.map { $0.representations.count }, [images.count, 1])
        XCTAssertEqual(combined.expiresAt, now.addingTimeInterval(86_400))
        XCTAssertEqual(try store.query().entries.map(\.text), ["Entry 2"])
    }

    func testFailedPinWriteLeavesTheSavedStateAndTheWindowUnchanged() throws {
        try copy(1)
        try copy(2)
        let before = try store.queryForWindow()
        let oldest = try XCTUnwrap(before.copies.last?.id)
        store = try ClipboardHistoryStore(fileURL: file, now: { [unowned self] in self.now },
                                          writeFile: { _, _ in throw CocoaError(.fileWriteNoPermission) })
        XCTAssertThrowsError(try store.applyControl(.setPinned(true, copyIDs: [oldest])))
        XCTAssertEqual(try store.queryForWindow(), before)
        XCTAssertEqual(try open().queryForWindow(), before)
    }

    func testClearIncludesPinsAndUndoRestoresThemEvenIfCopiedAgain() throws {
        try copy(1)
        try copy(2)
        let pins = Set(try store.query().copies.map(\.id))
        try store.applyControl(.setPinned(true, copyIDs: pins))
        try store.applyControl(.clear)
        XCTAssertTrue(try store.queryForWindow().copies.isEmpty)
        try copy(3, text: "Entry 2")
        XCTAssertFalse(try XCTUnwrap(store.queryForWindow().copies.first).isPinned)
        try store.applyControl(.restoreCleared)
        XCTAssertEqual(try store.queryForWindow().copies.map(\.isPinned), [true, true])
        try store.applyControl(.clear)
        try store.applyControl(.discardCleared)
        store = try open()
        XCTAssertEqual(store.copyCount, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("clipboard-payloads").path), [])
        try copy(4, text: "Entry 1")
        XCTAssertTrue(try store.queryForWindow().pinnedCopyIDs.isEmpty)
    }
}
