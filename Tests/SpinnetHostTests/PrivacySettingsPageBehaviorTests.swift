import SpinnetTestSupport
import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class PrivacySettingsPageBehaviorTests: XCTestCase {
    func testTheClipboardCardCollectsAndClears() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let model = try makePrivacyPageFixture(store: store).clipboard
        let undo = HostUndoPresenter()
        model.undo = undo
        let card = ClipboardHistoryCardView(model: model)
        let window = mount(card)
        defer { window.close() }

        change(card.collect, to: true)
        XCTAssertFalse(card.collect.isOn, "The first time, the switch waits for the answer")
        XCTAssertTrue(model.asksBeforeCollecting)
        model.confirmCollecting()
        waitForClipboard(model)
        flush(window)
        XCTAssertTrue(card.collect.isOn)
        XCTAssertFalse(card.retentionRow.isHidden)
        XCTAssertFalse(card.neverCollectRow.isHidden)
        XCTAssertTrue(card.clear.isHiddenOrHasHiddenAncestor, "Nothing to clear yet")

        try store.observe(changeCount: 1, content: ClipboardContent(text: "Retained", type: .text),
                          sourceName: "Fixture", sourceBundleID: "org.example.fixture")
        change(card.collect, to: false)
        waitForClipboard(model)
        flush(window)
        XCTAssertFalse(card.collect.isOn)
        XCTAssertEqual(store.copyCount, 1, "Turning it off keeps the entries")
        XCTAssertFalse(card.clear.isHiddenOrHasHiddenAncestor)
        XCTAssertFalse(card.retentionRow.isHidden, "What is kept still expires")
        XCTAssertTrue(card.neverCollectRow.isHidden, "Nothing is collected from any App")
        XCTAssertTrue(descendants(card, of: HostLabel.self).contains { $0.text == "1 entry" })

        card.clear.performClick(nil)
        XCTAssertEqual(model.clearingCount, 1)
        model.cancelClearing()
        XCTAssertNil(model.clearingCount)
        XCTAssertEqual(store.copyCount, 1, "Cancel keeps the entries")
        card.clear.performClick(nil)
        model.confirmClearing()
        waitForClipboard(model)
        flush(window)
        XCTAssertEqual(store.copyCount, 0)
        XCTAssertTrue(card.clear.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(card.retentionRow.isHidden, "Off and empty, the switch is all there is to set")
        XCTAssertEqual(undo.shown?.title, "Cleared 1 entry")
    }

    func testRetentionKeepsItsViewAcrossModelUpdates() throws {
        let fixture = try makePrivacyPageFixture()
        fixture.clipboard.collectionEnabled = true
        let card = ClipboardHistoryCardView(model: fixture.clipboard)
        let window = mount(card)
        defer { window.close() }
        let menu = try XCTUnwrap(card.retention.selectionMenu())
        invoke(try XCTUnwrap(menu.item(withTitle: "1 week")))
        XCTAssertEqual(fixture.clipboard.retention, .oneWeek)
        fixture.clipboard.retention = .oneMonth
        flush(window)
        XCTAssertEqual(card.retention.selectedIndex, 2)
        XCTAssertEqual(card.retention.frame.width, SettingsControlRow.controlColumn)
        XCTAssertEqual(card.picker.popUp.frame.width, SettingsControlRow.controlColumn)
    }

    func testNeverCollectFromTogglesAppsAndKeepsTheLockedOnes() throws {
        let model = try makePrivacyPageFixture().clipboard
        let picker = NeverCollectPicker(model: model)
        picker.update()
        XCTAssertEqual(picker.popUp.titles, ["2 Apps"])
        picker.toggle(ListedApp(bundleID: "org.example.vault"))
        picker.update()
        XCTAssertTrue(model.excludedApplications.contains("org.example.vault"))
        XCTAssertEqual(picker.popUp.titles, ["3 Apps"])
        let section = try XCTUnwrap(picker.content().leading.first)
        XCTAssertEqual(section.items.map(\.mark), [.locked, .locked, .chosen])
        XCTAssertEqual(section.items.map(\.detail), ["Always", "Always", nil])

        picker.toggle(ListedApp(bundleID: "com.apple.Passwords"))
        XCTAssertTrue(model.excludedApplications.contains("com.apple.Passwords"))
        picker.toggle(ListedApp(bundleID: "org.example.VAULT"))
        XCTAssertFalse(model.excludedApplications.contains("org.example.vault"))
    }

    func testRemovingAnAddedHostRevokesAndSavesAndUndoRestoresIt() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let host = "self.example.org"
        try grants.addHTTPSHosts([host], for: manifest)
        let privacy = try PluginSheetFixtures.privacy([manifest], grants: grants)
        var saved: [[PluginConsent]] = []
        privacy.persistPluginConsents = { saved.append($0) }
        var revoked: [PluginID] = []
        let observer = grants.observeRevocation { revoked.append($0) }
        defer { grants.removeRevocationObserver(observer) }
        let model = pluginData([manifest])
        let undo = HostUndoPresenter()
        model.undo = undo
        model.keptData = { _ in PluginKeptData(addedHosts: privacy.addedHTTPSHosts(for: manifest)) }
        model.removeAddedHost = { try privacy.removeAddedHTTPSHosts([$0], for: $1) }
        model.addHost = { try privacy.addHTTPSHosts([$0], for: $1) }
        model.refresh()
        let card = PluginDataCardView(model: model)
        let row = try XCTUnwrap(card.row(ofHost: host, of: manifest.id))
        XCTAssertNil(card.row(ofHost: "api.example.com", of: manifest.id))
        try button("Stop Fixture from contacting self.example.org", in: row).performClick(nil)
        card.applyModelState()
        XCTAssertEqual(revoked, [manifest.id])
        XCTAssertEqual(saved, [[PluginConsent(to: manifest)]])
        XCTAssertEqual(manifest.contactableHTTPSHosts(in: grants), ["api.example.com"])
        XCTAssertNil(card.row(ofHost: host, of: manifest.id))
        XCTAssertTrue(card.isHidden)
        XCTAssertTrue(undo.isOffering)

        undo.undo()
        card.applyModelState()
        XCTAssertEqual(saved.last, [PluginConsent(to: manifest, addedHTTPSHosts: [host])])
        XCTAssertEqual(manifest.contactableHTTPSHosts(in: grants), ["api.example.com", host])
        XCTAssertNotNil(card.row(ofHost: host, of: manifest.id))
        XCTAssertEqual(revoked, [manifest.id])
    }

    func testPluginDataRowsClearAndDelete() throws {
        let manifest = try makePrivacyPlugin(0)
        let gone = PluginID("example.gone")
        let model = pluginData([manifest])
        model.retainedPluginData = { [RetainedPluginData(id: gone, name: "Gone", source: .unknown)] }
        model.keptData = { $0 == gone ? .init(bytes: 12_000) : .init(credentialCount: 1, bytes: 48_000) }
        var cleared: [PluginID] = []
        model.clearPluginData = { cleared.append($0); return nil }
        model.refresh()
        let card = PluginDataCardView(model: model)
        let window = mount(card)
        defer { window.close() }
        XCTAssertEqual(card.row(of: gone)?.detail, "Plugin removed, \(PluginKeptData.size(12_000)) kept")
        XCTAssertEqual(card.row(of: gone)?.button.title, "Delete")
        XCTAssertEqual(card.row(of: manifest.id)?.detail, "1 API key, \(PluginKeptData.size(48_000))")
        try button("Clear: Privacy Plugin 0", in: card).performClick(nil)
        try button("Delete: Gone", in: card).performClick(nil)
        XCTAssertEqual(cleared, [manifest.id, gone], "Neither asks first")
        model.keptData = { _ in .init() }
        model.refresh()
        flush(window)
        XCTAssertTrue(card.isHidden, "Nothing kept, nothing shown")
    }

    func testOnlyPermissionsSomethingNeedsAreCountedAndMarked() throws {
        let fixture = try makePrivacyPageFixture()
        let suite = TestDefaults.suite("PrivacySettingsPageTests.needs")
        let defaults = TestDefaults.open(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        func plugin(_ name: String, _ capability: PluginCapability) throws -> PluginManifest {
            try PluginManifest(id: PluginID("com.example.\(name.lowercased())"), name: name, version: "1.0.0", capabilities: [capability],
                               commands: [.init(id: CommandID("run"), title: "Run", execution: .javascript, script: "run.js")])
        }
        var manifests: [PluginManifest] = []
        var recording = false
        let privacy = PrivacyPermissionsModel(grantStore: PluginCapabilityGrantStore(), manifests: { manifests },
                                              accessibilityPermissionCheck: { true }, defaults: defaults,
                                              screenRecordingPermissionCheck: { recording })
        let page = PrivacySettingsPageView(model: fixture.model, privacy: privacy, clipboardHistory: fixture.clipboard, openURL: { _ in false })
        let window = mount(page)
        defer { window.close() }
        func texts() -> [String] {
            privacy.refreshSystemPermissionStatus()
            page.applyModelState()
            flush(window)
            return descendants(page, of: HostLabel.self).map(\.text)
        }
        func enabledButtons() -> [Bool] {
            descendants(page, of: PanelPillButton.self).filter { $0.title == "Enable" }.map(\.prominent)
        }
        XCTAssertEqual(texts().filter { $0 == "Not needed" }.count, 1)
        XCTAssertTrue(texts().contains("1 of 1 granted"))
        XCTAssertEqual(enabledButtons(), [false])

        manifests = [try plugin("Screenshot", .captureScreen)]
        XCTAssertTrue(texts().contains("Screenshot needs it"))
        XCTAssertTrue(texts().contains("1 of 2 granted"))
        XCTAssertEqual(enabledButtons(), [true])
        manifests.append(try plugin("Annotate", .captureScreen))
        XCTAssertTrue(texts().contains("Annotate and Screenshot need it"))
        manifests.append(try plugin("Record", .captureScreen))
        XCTAssertTrue(texts().contains("Annotate and 2 more need it"))

        recording = true
        XCTAssertEqual(texts().filter { $0.hasSuffix(" granted") }, ["All granted"], "Nothing is left to count")
        XCTAssertEqual(texts().filter { $0 == "Granted" }.count, 2)
    }

    func testEachGroupHasOneIconAndItsRowsNoneButAPluginsOwn() throws {
        let fixture = try makePrivacyPageFixture()
        fixture.clipboard.collectionEnabled = true
        fixture.model.pluginData.retainedPluginData = { [RetainedPluginData(id: PluginID("example.gone"), name: "Gone", source: .unknown)] }
        fixture.model.pluginData.keptData = { _ in .init(bytes: 12_000) }
        let page = PrivacySettingsPageView(model: fixture.model, privacy: fixture.privacy,
                                           clipboardHistory: fixture.clipboard, openURL: { _ in false })
        let window = mount(page)
        defer { window.close() }
        flush(window)
        let headers = descendants(page, of: SettingsGroupHeaderView.self)
        XCTAssertEqual(headers.count, 3)
        for header in headers { XCTAssertEqual(header.frame.height, 68 + 1 / window.backingScaleFactor) }
        let icons = descendants(page, of: SettingsGlyphBadgeView.self)
        XCTAssertEqual(icons.map(\.frame), Array(repeating: NSRect(x: 16, y: 12, width: 44, height: 44), count: 3))

        let row = try XCTUnwrap(descendants(page, of: PluginDataRow.self).first)
        let own = try XCTUnwrap(descendants(row, of: PluginBadgeView.self).first)
        XCTAssertEqual(own.convert(own.bounds, to: row).midX, icons[0].frame.midX)
        XCTAssertEqual(own.frame.size, NSSize(width: 32, height: 32))
        XCTAssertEqual(row.text.frame.minX, SettingsGroupHeaderView.textIndent, "A Plugin's name starts under its group's")
    }

    private func pluginData(_ manifests: [PluginManifest]) -> PluginDataManagementModel {
        let model = PluginDataManagementModel(manifests: { manifests }, refused: { [] })
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        model.refresh()
        return model
    }

    func testAppearanceRefreshesAndExclusionsScrollOnAppearanceAndChange() throws {
        let fixture = try makePrivacyPageFixture()
        fixture.clipboard.exclusionsFocus = UUID()
        let page = PrivacySettingsPageView(model: fixture.model, privacy: fixture.privacy,
                                           clipboardHistory: fixture.clipboard, openURL: { _ in false })
        let systemBefore = fixture.counters.systemChecks
        let window = mount(page, size: NSSize(width: 1036, height: 320))
        defer { window.close() }
        XCTAssertEqual(fixture.counters.systemChecks, systemBefore + 1)
        XCTAssertEqual(fixture.counters.pluginRefreshes, 1)
        let scroll = try XCTUnwrap(descendants(page, of: NSScrollView.self).first)
        let card = try XCTUnwrap(descendants(page, of: ClipboardHistoryCardView.self).first)
        let document = try XCTUnwrap(scroll.documentView)
        let headingTop = { min(card.convert(card.bounds, to: document).minY, max(0, document.bounds.height - scroll.contentView.bounds.height)) }
        ClipboardHistoryTestFixture.wait { abs(scroll.contentView.bounds.minY - headingTop()) <= 0.5 }
        XCTAssertEqual(scroll.contentView.bounds.minY, headingTop(), accuracy: 0.5)
        scroll.contentView.scroll(to: .zero)
        fixture.clipboard.exclusionsFocus = UUID()
        flush(window)
        ClipboardHistoryTestFixture.wait { abs(scroll.contentView.bounds.minY - headingTop()) <= 0.5 }
        XCTAssertEqual(scroll.contentView.bounds.minY, headingTop(), accuracy: 0.5)
        XCTAssertTrue(descendants(page, of: ClipboardHistoryCardView.self).first === card)
        XCTAssertFalse(descendants(page, of: NSView.self).contains { $0.hasAmbiguousLayout })
    }

    private func waitForClipboard(_ model: ClipboardHistorySettingsModel) {
        if model.isSaving {
            let saved = expectation(description: "Clipboard History control completed")
            model.onChange = { saved.fulfill() }
            wait(for: [saved], timeout: 3)
            model.onChange = nil
        }
        XCTAssertNil(model.error)
    }

    private func mount(_ content: NSView, size: NSSize = NSSize(width: 680, height: 1150), show: Bool = false) -> NSWindow {
        _ = NSApplication.shared
        let window = HostWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = content
        content.frame = NSRect(origin: .zero, size: size)
        if show { window.orderFrontRegardless() }
        flush(window)
        return window
    }

    private func flush(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func change(_ toggle: GeneralSettingsToggle, to enabled: Bool) {
        toggle.isOn = enabled
        _ = toggle.sendAction(toggle.action, to: toggle.target)
    }

    private func invoke(_ item: NSMenuItem) {
        if let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
    }

    private func button(_ title: String, in root: NSView) throws -> NSButton {
        try XCTUnwrap(descendants(root, of: NSButton.self).first {
            $0.accessibilityLabel() == title || $0.title == title
        }, title)
    }

    private func descendants<T: NSView>(_ view: NSView, of type: T.Type) -> [T] {
        view.subviews.flatMap { child in (child as? T).map { [$0] } ?? [] } +
            view.subviews.flatMap { descendants($0, of: type) }
    }
}
