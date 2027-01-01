import Foundation
import XCTest
@testable import SpinnetCore

final class ClipboardHistoryPerformanceProbeTests: XCTestCase {
    func testReadingRetainedHistory() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SPINNET_PERF_PROBE"] == "1", "Run the performance group to enable this probe")
        for count in [100, 1_000, 5_000] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let payloads = directory.appendingPathComponent("clipboard-payloads", isDirectory: true)
            try FileManager.default.createDirectory(at: payloads, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent("history.json")
            let now = Date()
            let entries = try (0..<count).map { index in
                let text = "Copy \(index) " + String(repeating: "Spinnet ", count: 16)
                let id = UUID()
                try Data(text.utf8).write(to: payloads.appendingPathComponent(id.uuidString))
                return ClipboardHistoryEntry(id: id, text: text, contentType: .text, sourceApplicationName: "Notes",
                    sourceBundleIdentifier: "com.apple.Notes", copiedAt: now.addingTimeInterval(-Double(index)),
                    copyID: UUID(), itemIndex: 0, byteCount: text.utf8.count, format: "public.utf8-plain-text")
            }
            let fingerprints = try Dictionary(uniqueKeysWithValues: entries.enumerated().map { index, entry in
                (try XCTUnwrap(entry.copyID).uuidString, String(format: "%064x", index))
            })
            try JSONEncoder().encode(Archive(entries: entries, copyFingerprints: fingerprints)).write(to: file)
            var store = try ClipboardHistoryStore(fileURL: file)
            let entry = entries[count / 2]
            let copy = try XCTUnwrap(entry.copyID)
            let types = ClipboardContent.ContentType.allNames
            let page = ClipboardHistoryBudgets.maximumCopiesPerPage
            try report("open store and read first page", count: count, expected: page) {
                try ClipboardHistoryStore(fileURL: file).queryForWindow().entries.count
            }
            try report("first query after opening", count: count, expected: page,
                       prepare: { store = try ClipboardHistoryStore(fileURL: file) }) {
                try store.queryForWindow().entries.count
            }
            try report("repeat first page", count: count, expected: page) { try store.queryForWindow().entries.count }
            try report("last text page", count: count, expected: page) {
                try store.query(dataTypes: ["text"], offset: count - page).entries.count
            }
            try report("restore", count: count, expected: entry.text.utf8.count) {
                try store.restoration(copyID: copy).first?.representations.first?.data.count ?? 0
            }
            try report("read chunk", count: count, expected: entry.text.utf8.count) {
                try store.readContent(entryID: entry.id, dataTypes: types, offset: 0, length: 512).data.count
            }
            func recheck() throws -> Int {
                var result = try store.queryForWindow()
                while result.entries.count < 1_000, let next = result.nextOffset {
                    let page = try store.queryForWindow(offset: next)
                    guard !page.entries.isEmpty else { break }
                    result = result.appending(page)
                }
                return result.copies.count
            }
            var change = 0
            func collect() throws {
                change += 1
                try store.observe(changeCount: change, content: ClipboardContent(text: "New \(change)", type: .text),
                                  sourceName: "Notes", sourceBundleID: "com.apple.Notes")
            }
            if count == 5_000 {
                try report("recheck 1000 loaded copies", count: count, expected: 1_000, run: recheck)
                try report("recheck 1000 after a new copy", count: count, expected: 1_000, prepare: collect, run: recheck)
                try report("collect and recheck 1000 loaded copies", count: count, expected: 1_000) {
                    try collect()
                    return try recheck()
                }
            }
            try report("collect and read first page", count: count, expected: page) {
                try collect()
                return try store.queryForWindow().entries.count
            }
            if count == 5_000 {
                let pins = Set(entries.suffix(10).compactMap(\.copyID))
                try store.applyControl(.setPinned(true, copyIDs: pins))
                XCTAssertEqual(try store.queryForWindow().pinnedCopyIDs, pins)
                try report("repeat first page with 10 pins", count: count, expected: page) {
                    try store.queryForWindow().entries.count
                }
                try report("recheck 1000 loaded copies with 10 pins", count: count, expected: 1_000, run: recheck)
            }
        }
    }

    private struct Archive: Encodable {
        let entries: [ClipboardHistoryEntry]
        let copyFingerprints: [String: String]
        let enabled = true, paused = false, retentionDays = 7
        let markdownClassificationVersion = 1, plainPreviewVersion = 1, imageNumberingVersion = 1
    }

    private func report(_ operation: String, count: Int, expected: Int,
                        prepare: () throws -> Void = {}, run: () throws -> Int) throws {
        try prepare()
        XCTAssertEqual(try run(), expected)
        var samples: [Double] = []
        for _ in 0..<21 {
            try prepare()
            let start = DispatchTime.now()
            let result = try run()
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
            XCTAssertEqual(result, expected)
        }
        samples.sort()
        print(String(format: "PERF History %d %@: n=%d median=%.4fms p95=%.4fms",
                     count, operation, samples.count, samples[10], samples[19]))
    }
}
