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
        XCTAssertTrue(card.clear.isHiddenOrHasHiddenAncestor, "Nothing to clear yet")

        try store.observe(changeCount: 1, content: ClipboardContent(text: "Retained", type: .text),
                          sourceName: "Fixture", sourceBundleID: "org.example.fixture")
        change(card.collect, to: false)
        waitForClipboard(model)
        flush(window)
        XCTAssertFalse(card.collect.isOn)
        XCTAssertEqual(store.copyCount, 1, "Turning it off keeps the entries")
        XCTAssertFalse(card.clear.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(descendants(card, of: HostLabel.self).contains { $0.text == "1 entry" })

        card.clear.performClick(nil)
        waitForClipboard(model)
        flush(window)
        XCTAssertEqual(store.copyCount, 0)
        XCTAssertTrue(card.clear.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(undo.shown?.title, "Cleared 1 entry")
    }

    func testRetentionKeepsItsViewAcrossModelUpdates() throws {
        let fixture = try makePrivacyPageFixture()
        let card = ClipboardHistoryCardView(model: fixture.clipboard)
        let window = mount(card)
        defer { window.close() }
        XCTAssertTrue(card.retention.isEnabled, "How long entries stay is set before collecting too")
        let menu = try XCTUnwrap(card.retention.selectionMenu())
        invoke(try XCTUnwrap(menu.item(withTitle: "1 week")))
        XCTAssertEqual(fixture.clipboard.retention, .oneWeek)
        fixture.clipboard.retention = .oneMonth
        flush(window)
        XCTAssertEqual(card.retention.selectedIndex, 2)
        XCTAssertEqual(card.retention.frame.width, SettingsControlRow.controlColumn)
        XCTAssertEqual(card.picker.popUp.frame.width, SettingsControlRow.controlColumn)
    }

    /// The Apps nothing is ever collected from come first and stay ticked.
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

    func testAReachGroupOpensToItsPluginsAndTheirSwitches() throws {
        let fixture = try makePrivacyPageFixture()
        let manifest = try makePrivacyPlugin(0)
        let model = pluginData([manifest])
        let card = PluginReachCardView(model: model, privacy: fixture.privacy) { _ in }
        let window = mount(card)
        defer { window.close() }
        let decision = { (capability: PluginCapability) in
            fixture.privacy.capabilityGrants(for: manifest).first { $0.capability == capability }?.decision
        }
        let header = try XCTUnwrap(card.row(of: .selection))
        XCTAssertEqual(header.accessibilityRole(), .disclosureTriangle)
        XCTAssertFalse(header.isAccessibilityExpanded())
        XCTAssertEqual(header.detail, "Privacy Plugin 0 asks for more access")
        XCTAssertNil(card.row(of: manifest.id, in: .selection))

        header.performClick(nil)
        flush(window)
        XCTAssertTrue(header.isAccessibilityExpanded())
        let row = try XCTUnwrap(card.row(of: manifest.id, in: .selection))
        XCTAssertEqual(row.detail, "Selected text, writes to the clipboard")
        XCTAssertFalse(row.toggle.isOn)
        change(row.toggle, to: true)
        flush(window)
        XCTAssertEqual(decision(.readSelectedText), .granted)
        XCTAssertEqual(decision(.writeClipboard), .granted)
        XCTAssertEqual(header.detail, "Privacy Plugin 0")
        XCTAssertTrue(card.row(of: manifest.id, in: .selection) === row, "The switch keeps its place, and the keyboard focus")
        change(row.toggle, to: false)
        flush(window)
        XCTAssertEqual(decision(.readSelectedText), .denied)
        XCTAssertEqual(header.detail, "No Plugin")

        header.performClick(nil)
        flush(window)
        XCTAssertFalse(header.isAccessibilityExpanded())
        XCTAssertNil(card.row(of: manifest.id, in: .selection))
    }

    func testSearchingAPluginLeavesOnlyWhatItReaches() throws {
        let fixture = try makePrivacyPageFixture()
        let manifests = try (0..<3).map(makePrivacyPlugin)
        let model = pluginData(manifests)
        var removal: PluginID?
        let card = PluginReachCardView(model: model, privacy: fixture.privacy) { removal = $0 }
        let window = mount(card)
        defer { window.close() }
        let search = try XCTUnwrap(descendants(card, of: NSTextField.self).first { $0.placeholderString == "Search Plugins" })
        func type(_ text: String) {
            search.stringValue = text
            search.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: search))
            flush(window)
        }
        type("Privacy Plugin 1")
        XCTAssertNotNil(card.row(of: manifests[1].id, in: .selection), "Its groups are open")
        XCTAssertNil(card.row(of: manifests[0].id, in: .selection))
        XCTAssertEqual(card.row(of: .selection)?.detail, "")
        XCTAssertTrue(descendants(card, of: HostLabel.self).contains { $0.text == "1 Plugin" })
        try button("Remove Plugin", in: card).performClick(nil)
        XCTAssertEqual(removal, manifests[1].id)
        type("nothing like it")
        XCTAssertTrue(descendants(card, of: HostLabel.self).contains { $0.text == "No matching Plugins" })
        type("")
        XCTAssertNil(card.row(of: manifests[1].id, in: .selection), "Groups are closed again")
        XCTAssertFalse(descendants(card, of: NSButton.self).contains { $0.accessibilityLabel() == "Remove Plugin" })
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
        XCTAssertEqual(fixture.counters.backgroundChecks, 1)
        XCTAssertEqual(fixture.counters.pluginRefreshes, 1)
        let scroll = try XCTUnwrap(descendants(page, of: NSScrollView.self).first)
        let card = try XCTUnwrap(descendants(page, of: ClipboardHistoryCardView.self).first)
        let document = try XCTUnwrap(scroll.documentView)
        // The page scrolls on the main queue after the column settles.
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
