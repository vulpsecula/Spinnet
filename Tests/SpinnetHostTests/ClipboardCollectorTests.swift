import SpinnetTestSupport
import AppKit
import Combine
import XCTest
import SpinnetCore
@testable import SpinnetHost

final class ClipboardCollectorTests: XCTestCase {
    func testPasteboardCollectionSkipsBaselinePausedChangesAndConcealedItems() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        var reads = 0
        var changeDuringRead = false
        let collector = ClipboardCollector(store: store, changeCount: { board.changeCount }, readContent: {
            reads += 1
            let content = ClipboardCollector.readCurrent(from: board)
            if changeDuringRead {
                changeDuringRead = false
                board.clearContents()
                board.setString("stable replacement", forType: .string)
            }
            return content
        }, sourceApplication: { ("Notes", "com.apple.Notes") })
        func copy(_ text: String) { board.clearContents(); board.setString(text, forType: .string) }
        copy("before opt-in")
        try collector.poll()
        XCTAssertEqual(reads, 0)
        try collector.resetBaseline()
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        try collector.poll()
        XCTAssertEqual(reads, 0)
        copy("https://example.com")
        try collector.poll()
        try collector.poll()
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(try store.query(dataTypes: ["url"]).entries.first?.text, "https://example.com")
        try store.applyControl(.configure(enabled: true, paused: true, retentionDays: 1))
        copy("during pause")
        try collector.poll()
        copy("just before resume")
        try collector.resetBaseline()
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        try collector.poll()
        XCTAssertEqual(reads, 1)
        copy("password")
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        try collector.poll()
        XCTAssertEqual(try store.query(dataTypes: ["text"]).entries, [])
        XCTAssertEqual(try store.query(dataTypes: ["url"]).entries.first?.sourceBundleIdentifier, "com.apple.Notes")
        copy("racing clipboard")
        changeDuringRead = true
        try collector.poll()
        XCTAssertEqual(try store.query(dataTypes: ["text"]).entries, [])
        try collector.poll()
        XCTAssertEqual(try store.query(dataTypes: ["text"]).entries.map(\.text), ["stable replacement"])
    }

    func testThePasteboardIsSampledOnlyWhileCopiesAreCollected() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let collector = ClipboardCollector(store: store, changeCount: { 1 }, readContents: { [] },
                                           sourceApplication: { ("Notes", "com.apple.Notes") })
        try collector.start()
        XCTAssertEqual(collector.interval, ClipboardHistoryBudgets.expiryInterval)

        let suite = TestDefaults.suite("ClipboardCollectorTests")
        let defaults = TestDefaults.open(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "privacy.clipboard-collection-asked")
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        for (collects, interval) in [(true, ClipboardHistoryBudgets.samplingInterval), (false, ClipboardHistoryBudgets.expiryInterval)] {
            let changed = expectation(description: "The settings were saved")
            model.onChange = { collector.followSettings(); changed.fulfill() }
            model.setCollecting(collects)
            wait(for: [changed], timeout: 5)
            XCTAssertEqual(collector.interval, interval)
        }
    }

    func testCollectingSaysSoOncePerCopy() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        let collector = ClipboardCollector(store: store, changeCount: { board.changeCount },
                                           readContent: { ClipboardCollector.readCurrent(from: board) },
                                           sourceApplication: { ("Notes", "com.apple.Notes") })
        try collector.resetBaseline()
        XCTAssertFalse(try collector.poll(), "Nothing new")
        board.clearContents()
        board.setString("copied", forType: .string)
        XCTAssertTrue(try collector.poll())
        XCTAssertFalse(try collector.poll(), "The same copy again")
        board.clearContents()
        board.setString("password", forType: .string)
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        XCTAssertFalse(try collector.poll(), "A concealed copy is not collected")
    }

    func testAnUnchangedPasteboardAsksForNoAppAndReadsNoFolder() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var now = Date()
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"), now: { now })
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        var appLookups = 0
        let collector = ClipboardCollector(store: store, changeCount: { board.changeCount },
                                           readContent: { ClipboardCollector.readCurrent(from: board) },
                                           sourceApplication: { appLookups += 1; return ("Notes", "com.apple.Notes") })
        try collector.resetBaseline()
        board.clearContents()
        board.setString("copied", forType: .string)
        XCTAssertTrue(try collector.poll())

        let payloads = directory.appendingPathComponent("clipboard-payloads", isDirectory: true)
        let kept = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: payloads, includingPropertiesForKeys: nil).first)
        // A folder scan would remove a file no entry refers to, so one that stays shows there was none.
        let stray = payloads.appendingPathComponent(UUID().uuidString)
        try Data("stray".utf8).write(to: stray)
        appLookups = 0
        for _ in 0..<5 { XCTAssertFalse(try collector.poll()) }
        XCTAssertEqual(appLookups, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stray.path))

        now = now.addingTimeInterval(86_400)
        XCTAssertFalse(try collector.poll())
        XCTAssertEqual(store.copyCount, 0, "A copy still expires on time while nothing new is copied")
        XCTAssertFalse(FileManager.default.fileExists(atPath: kept.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stray.path))
    }

    func testAnUnchangedPasteboardRetriesAFailedCleanup() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var now = Date()
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"), now: { now })
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        let collector = ClipboardCollector(store: store, changeCount: { 1 }, readContents: { [] },
                                           sourceApplication: { ("Notes", "com.apple.Notes") })
        try collector.resetBaseline()
        try store.observe(changeCount: 1, content: .init(text: "copied", type: .text), sourceName: "Notes", sourceBundleID: "com.apple.Notes")
        let payloads = directory.appendingPathComponent("clipboard-payloads", isDirectory: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: payloads.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: payloads.path) }
        now = now.addingTimeInterval(86_400)
        XCTAssertThrowsError(try collector.poll())
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: payloads.path)
        XCTAssertFalse(try collector.poll())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: payloads.path), [])
    }

    func testImagesAreNamedFromWhatCameWithThemOnThePasteboard() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8,
            samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        func imageName(_ extra: [NSPasteboard.PasteboardType: String]) -> String? {
            board.clearContents()
            let item = NSPasteboardItem()
            item.setData(png, forType: .png)
            for (type, value) in extra { item.setString(value, forType: type) }
            board.writeObjects([item])
            return ClipboardCollector.readAll(from: board).first { $0.type == .image }?.text
        }

        XCTAssertEqual(imageName([.html: #"<img src="https://cdn.example.com/p/Cat%20Nap.png?w=2" alt="">"#]), "Cat Nap.png")
        XCTAssertEqual(imageName([.html: #"<meta charset="utf-8"><img alt="A sleeping cat" src="/p/1.png">"#]), "A sleeping cat")
        XCTAssertEqual(imageName([NSPasteboard.PasteboardType("public.url-name"): "Diagram"]), "Diagram")
        XCTAssertEqual(imageName([.html: #"<img src="data:image/png;base64,AAAA">"#]), "Image")
        XCTAssertEqual(imageName([:]), "Image")
    }

    func testUTF16TextIsDecodedInTheByteOrderItsTypeDeclares() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let text = "proofread my work."
        func read(_ format: String, _ data: Data) -> [String?] {
            board.clearContents()
            let item = NSPasteboardItem()
            item.setData(data, forType: NSPasteboard.PasteboardType(format))
            board.writeObjects([item])
            return [ClipboardCollector.readAll(from: board).first?.text, ClipboardCollector.readCurrent(from: board)?.text]
        }
        let littleEndian = try XCTUnwrap(text.data(using: .utf16LittleEndian))
        let bigEndian = try XCTUnwrap(text.data(using: .utf16BigEndian))

        XCTAssertEqual(read("public.utf16-plain-text", littleEndian), [text, text])
        XCTAssertEqual(read("public.utf16-plain-text", Data([0xFE, 0xFF]) + bigEndian), [text, text])
        XCTAssertEqual(read("public.utf16-external-plain-text", bigEndian), [text, text])
        XCTAssertEqual(read("public.utf16-external-plain-text", Data([0xFF, 0xFE]) + littleEndian), [text, text])
    }

    func testHistoryWindowRefreshDoesNotBlockMainOnPersistenceOrPublishAfterClose() throws {
        let writing = expectation(description: "slow payload write")
        let sampled = expectation(description: "sample completed")
        let queried = expectation(description: "authorized query completed")
        let gate = DispatchSemaphore(value: 0)
        let bytes = Data(repeating: 0x61, count: 1_100_000)
        let h = try RichClipboardHistoryTests.Harness(writeFile: { data, url in
            if data == bytes { writing.fulfill(); _ = gate.wait(timeout: .now() + 2) }
            try data.write(to: url, options: .atomic)
        })
        let package = try h.package(types: ["binary"]); h.grant(package)
        let model = ClipboardHistoryWindowModel(query: { _ in
            let result = try h.query(package)
            queried.fulfill()
            return result
        })
        h.board.clearContents(); h.board.setData(bytes, forType: .init("com.example.binary"))
        h.collector.schedulePoll { _ in sampled.fulfill() }
        wait(for: [writing], timeout: 2)
        let start = Date()
        model.refresh()
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.3)
        model.discardSnapshot() // closing the window invalidates the pending response
        gate.signal()
        wait(for: [sampled, queried], timeout: 4)
        let settled = expectation(description: "main has delivered query result")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { settled.fulfill() }
        wait(for: [settled], timeout: 1)
        XCTAssertNil(model.snapshot)
    }

    func testClipboardHistoryWindowDropsWhatExpiresAndDiscardsTheListWhenClosed() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var copiedAgo: TimeInterval = 86_398.5
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"), now: { Date().addingTimeInterval(-copiedAgo) })
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        let window = ClipboardHistoryWindow(pluginID: PluginID("com.example.history"), query: { try store.query(dataTypes: ["text"], offset: $0) }, restoration: { try store.restoration(copyID: $0, dataTypes: ["text"]) }, turnOnCollection: {}, openPluginSettings: {}, openIgnoredApplications: {}, entryCount: { 0 }, clearHistory: { $0(nil) }, deleteCopies: { $1(nil) }, notify: { _ in })
        // Finish the actual window's first draw before starting the
        // short visible lifetime; cold framework startup is not expiration.
        window.present()
        try XCTUnwrap(window.window).displayIfNeeded()
        XCTAssertTrue(window.window?.isVisible == true)
        try store.observe(changeCount: 1, content: .init(text: "expires soon", type: .text), sourceName: "Notes", sourceBundleID: "notes")
        copiedAgo = 0
        try store.observe(changeCount: 2, content: .init(text: "stays", type: .text), sourceName: "Notes", sourceBundleID: "notes")
        let loaded = expectation(description: "history snapshot loaded")
        var delivered = false
        let subscription = window.model.$snapshot.sink { snapshot in
            if snapshot?.entries.count == 2, !delivered { delivered = true; loaded.fulfill() }
        }
        defer { subscription.cancel() }
        window.model.refresh()
        wait(for: [loaded], timeout: 2)
        XCTAssertEqual(window.model.snapshot?.entries.count, 2)
        let expiry = try XCTUnwrap(window.model.snapshot?.expiresAt)
        XCTAssertGreaterThan(expiry, Date(), "The test observes live data before its visible deadline")
        let expired = expectation(description: "Visible clipboard data expires without a Plugin query")
        var expiryDelivered = false
        let expiration = window.model.$snapshot.sink { snapshot in
            if snapshot?.entries.map(\.text) == ["stays"], !expiryDelivered { expiryDelivered = true; expired.fulfill() }
        }
        defer { expiration.cancel() }
        wait(for: [expired], timeout: 3)
        XCTAssertGreaterThanOrEqual(Date(), expiry)
        XCTAssertTrue(window.window?.isVisible == true, "Expiry is observed in the visible window")
        XCTAssertNil(window.model.error, "The list goes on without the expired entry")
        window.close()
        XCTAssertNil(window.model.snapshot)
    }
}
