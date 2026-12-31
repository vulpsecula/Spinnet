import SpinnetTestSupport
import XCTest
import SpinnetCore
@testable import SpinnetHost

final class ClipboardHistorySettingsModelTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/tmp")
    private var suiteName = ""
    private var defaults = UserDefaults.standard

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SpinnetHostTests.ClipboardSettings.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        suiteName = TestDefaults.suite("SpinnetHostTests.ClipboardSettings")
        defaults = TestDefaults.open(suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func makeStore() throws -> ClipboardHistoryStore {
        try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
    }

    private func settle(_ model: ClipboardHistorySettingsModel) {
        let done = expectation(description: "settings settled")
        DispatchQueue.main.async { [weak model] in
            guard let model, model.isSaving else { return done.fulfill() }
            let deadline = Date(timeIntervalSinceNow: 2)
            func poll() {
                if !model.isSaving || Date() > deadline { return done.fulfill() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01, execute: poll)
            }
            poll()
        }
        wait(for: [done], timeout: 3)
    }

    func testEnablingCollectionReachesTheStore() throws {
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        XCTAssertFalse(model.collectionEnabled)

        model.collectionEnabled = true
        settle(model)

        XCTAssertTrue(store.settings.enabled)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isSaving)
    }

    func testRetentionIsSubmittedInDays() throws {
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        model.collectionEnabled = true
        settle(model)

        model.retention = .oneMonth
        settle(model)

        XCTAssertEqual(store.settings.retentionDays, 30)
    }

    func testCollectionAsksOnlyTheFirstTime() throws {
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)

        model.setCollecting(true)
        XCTAssertTrue(model.asksBeforeCollecting)
        XCTAssertFalse(model.collectionEnabled)
        model.cancelCollecting()
        XCTAssertFalse(model.asksBeforeCollecting)
        XCTAssertFalse(store.settings.enabled)

        model.setCollecting(true)
        model.confirmCollecting()
        settle(model)
        XCTAssertTrue(store.settings.enabled)
        XCTAssertEqual(store.settings.retentionDays, 7, "What the question said")

        model.setCollecting(false)
        settle(model)
        XCTAssertFalse(store.settings.enabled)
        model.setCollecting(true)
        XCTAssertFalse(model.asksBeforeCollecting)
        XCTAssertTrue(model.collectionEnabled)
    }

    func testTheFirstQuestionNamesTheChosenRetentionAndKeepsIt() throws {
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        XCTAssertEqual(model.retention, .oneWeek)
        XCTAssertEqual(ClipboardHistorySettingsModel(store: nil, defaults: defaults).retention, .oneWeek)
        func question() -> [String] {
            let view = ClipboardCollectionSheetViewController(model: model).view
            func labels(_ view: NSView) -> [String] { (view as? HostLabel).map { [$0.text] } ?? view.subviews.flatMap(labels) }
            return labels(view)
        }
        XCTAssertTrue(question().contains { $0.contains("for 1 week.") })

        model.retention = .oneMonth
        settle(model)
        XCTAssertTrue(question().contains { $0.contains("for 1 month.") })
        model.setCollecting(true)
        model.confirmCollecting()
        settle(model)
        XCTAssertTrue(store.settings.enabled)
        XCTAssertEqual(store.settings.retentionDays, 30)
    }

    func testAPausedStoreReadsAsOff() throws {
        let store = try makeStore()
        try store.applyControl(.configure(enabled: true, paused: true, retentionDays: 7))
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        XCTAssertFalse(model.collectionEnabled)
        model.setCollecting(true)
        XCTAssertFalse(model.asksBeforeCollecting, "Whoever collected before has answered")
        settle(model)
        XCTAssertFalse(store.settings.paused)
    }

    func testClearingOffersUndoThatBringsTheEntriesBack() throws {
        let store = try makeStore()
        let undo = HostUndoPresenter()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        model.undo = undo
        model.collectionEnabled = true
        settle(model)
        for (index, text) in ["one", "two"].enumerated() {
            try store.observe(changeCount: index + 1, content: .init(text: text, type: .text), sourceName: "Notes", sourceBundleID: "notes")
        }
        let pinned = try XCTUnwrap(store.queryForWindow().copies.last?.id)
        try store.applyControl(.setPinned(true, copyIDs: [pinned]))
        let cleared = expectation(description: "cleared")
        model.clear { XCTAssertNil($0); cleared.fulfill() }
        wait(for: [cleared], timeout: 3)
        XCTAssertEqual(store.copyCount, 0)
        XCTAssertEqual(model.entryCount, 0)
        XCTAssertEqual(undo.shown?.title, "Cleared 2 entries")

        let restored = expectation(description: "restored")
        model.onChange = { restored.fulfill() }
        undo.undo()
        wait(for: [restored], timeout: 3)
        XCTAssertEqual(store.copyCount, 2)
        XCTAssertEqual(model.entryCount, 2)
        XCTAssertEqual(try store.queryForWindow().pinnedCopyIDs, [pinned])
    }

    func testUnpinningAnExpiredItemOffersUndoAndDiscardCleansUpItsPayload() throws {
        var now = Date()
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"), now: { now })
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 1))
        try store.observe(changeCount: 1, content: .init(text: "kept", type: .text), sourceName: "Notes", sourceBundleID: "notes")
        let copy = try XCTUnwrap(store.queryForWindow().copies.first)
        let undo = HostUndoPresenter()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        model.undo = undo
        model.onWillChange = { XCTFail("Changing a pin must not reset collection") }
        func setPinned(_ pinned: Bool) {
            let done = expectation(description: "pin committed")
            model.setPinned(pinned, copyIDs: [copy.id]) { XCTAssertNil($0); done.fulfill() }
            wait(for: [done], timeout: 3)
        }
        setPinned(true)
        now.addTimeInterval(86_400)
        setPinned(false)
        XCTAssertEqual(undo.shown?.title, "1 item expired after unpinning")
        XCTAssertEqual(model.entryCount, 0)
        XCTAssertThrowsError(try store.restoration(copyID: copy.id))
        let restored = expectation(description: "restored")
        model.onChange = { restored.fulfill() }
        undo.undo()
        wait(for: [restored], timeout: 3)
        XCTAssertEqual(try store.queryForWindow().pinnedCopyIDs, [copy.id])
        XCTAssertEqual(model.entryCount, 1)
        XCTAssertTrue(try store.query().entries.isEmpty)

        setPinned(false)
        let discarded = expectation(description: "discarded")
        model.onChange = { discarded.fulfill() }
        undo.end()
        wait(for: [discarded], timeout: 3)
        XCTAssertEqual(store.clearedCopyCount, 0)
        let payloads = directory.appendingPathComponent("clipboard-payloads")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: payloads.path), [])
    }

    func testAskingAndCancellingKeepsAnOfferedUndoAndAsksNothingWhenEmpty() throws {
        let store = try makeStore()
        let undo = HostUndoPresenter()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        model.undo = undo
        model.askBeforeClearing()
        XCTAssertNil(model.clearingCount, "Nothing to clear, nothing to ask")

        model.collectionEnabled = true
        settle(model)
        func copy(_ text: String, _ change: Int) throws {
            try store.observe(changeCount: change, content: .init(text: text, type: .text), sourceName: "Notes", sourceBundleID: "notes")
        }
        try copy("one", 1)
        model.askBeforeClearing()
        model.confirmClearing()
        settle(model)
        XCTAssertEqual(undo.shown?.title, "Cleared 1 entry")

        try copy("two", 2)
        model.askBeforeClearing()
        XCTAssertEqual(model.clearingCount, 1)
        model.cancelClearing()
        XCTAssertEqual(store.copyCount, 1)
        XCTAssertEqual(undo.shown?.title, "Cleared 1 entry")
        let restored = expectation(description: "restored")
        model.onChange = { restored.fulfill() }
        undo.undo()
        wait(for: [restored], timeout: 3)
        XCTAssertEqual(store.copyCount, 2)
    }

    func testClearingCountsAndDeletesPinnedEntriesAndUndoKeepsThemPinned() throws {
        let store = try makeStore()
        let undo = HostUndoPresenter()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        model.undo = undo
        model.collectionEnabled = true
        settle(model)
        for (index, text) in ["one", "two"].enumerated() {
            try store.observe(changeCount: index + 1, content: .init(text: text, type: .text), sourceName: "Notes", sourceBundleID: "notes")
        }
        let pinned = try XCTUnwrap(store.queryForWindow().copies.last?.id)
        try store.applyControl(.setPinned(true, copyIDs: [pinned]))

        model.askBeforeClearing()
        XCTAssertEqual(model.clearingCount, 2)
        model.confirmClearing()
        settle(model)
        XCTAssertEqual(store.copyCount, 0)
        XCTAssertEqual(undo.shown?.title, "Cleared 2 entries")

        let restored = expectation(description: "restored")
        model.onChange = { restored.fulfill() }
        undo.undo()
        wait(for: [restored], timeout: 3)
        XCTAssertEqual(store.copyCount, 2)
        XCTAssertEqual(try store.queryForWindow().copies.filter(\.isPinned).map(\.id), [pinned])
    }

    func testAVetoFromOnWillChangeBlocksTheSubmission() throws {
        struct Refused: LocalizedError {
            var errorDescription: String? { "Baseline could not be reset" }
        }
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        model.onWillChange = { throw Refused() }

        model.collectionEnabled = true

        XCTAssertEqual(model.error, "Baseline could not be reset")
        XCTAssertFalse(store.settings.enabled, "A vetoed change never reaches the Store")
    }

    func testExclusionsKeepTheBuiltInEntriesAndReachTheStore() throws {
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)

        model.addExcludedApplication(bundleID: "  com.example.Vault  ")
        settle(model)

        XCTAssertTrue(model.excludedApplications.contains("com.example.Vault"),
                      "The bundle identifier is trimmed before it is stored")
        for builtIn in ClipboardHistoryStore.defaultExcludedApplications {
            XCTAssertTrue(model.excludedApplications.contains(builtIn),
                          "\(builtIn) stays excluded and cannot be removed by editing the list")
        }
        XCTAssertTrue(store.isApplicationExcluded("com.example.Vault"))

        model.removeExcludedApplication(bundleID: "com.example.Vault")
        settle(model)
        XCTAssertFalse(store.isApplicationExcluded("com.example.Vault"))
    }

    func testTurningOffShowsTheSwitchImmediatelyAndKeepsTheEntries() throws {
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        model.collectionEnabled = true
        settle(model)
        try store.observe(changeCount: 1, content: .init(text: "kept", type: .text), sourceName: "Notes", sourceBundleID: "notes")

        model.setCollecting(false)
        XCTAssertFalse(model.collectionEnabled, "The switch moves before persistence finishes")
        settle(model)

        XCTAssertFalse(store.settings.enabled)
        XCTAssertEqual(store.copyCount, 1)
    }

    func testTheModelReportsWhatTheStoreCommittedRatherThanWhatWasRequested() throws {
        let store = try makeStore()
        let model = ClipboardHistorySettingsModel(store: store, defaults: defaults)
        var changes = 0
        model.onChange = { changes += 1 }

        model.collectionEnabled = true
        settle(model)

        XCTAssertEqual(model.collectionEnabled, store.settings.enabled)
        XCTAssertEqual(model.retention.days, store.settings.retentionDays)
        XCTAssertGreaterThan(changes, 0)
    }

    func testWithoutAStoreTheSettingsStillPersistLocally() {
        let model = ClipboardHistorySettingsModel(store: nil, defaults: defaults)
        model.collectionEnabled = true
        model.retention = .oneWeek

        let reopened = ClipboardHistorySettingsModel(store: nil, defaults: defaults)
        XCTAssertTrue(reopened.collectionEnabled)
        XCTAssertEqual(reopened.retention, .oneWeek)
        XCTAssertFalse(model.isSaving, "There is nothing to wait for without a Store")
    }
}
