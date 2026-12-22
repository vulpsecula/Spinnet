import AppKit
import SpinnetCore
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class PrivacySettingsPageBehaviorTests: XCTestCase {
    func testCollectionAlertsAndClearHistory() throws {
        try requireScreenForPresentation()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let fixture = try makePrivacyPageFixture(store: store)
        let models = fixture.clipboard
        models.collectionPaused = true
        waitForClipboard(models)
        let card = ClipboardHistorySettingsCardView(model: models)
        let window = mount(card, show: true)
        defer { window.close() }
        let toggle = try XCTUnwrap(descendants(card, of: GeneralSettingsToggle.self).first)

        change(toggle, to: true)
        XCTAssertFalse(toggle.isOn)
        XCTAssertFalse(models.collectionEnabled)
        try clickAlert("Cancel", on: window)
        XCTAssertFalse(toggle.isOn)
        XCTAssertTrue(models.collectionPaused)

        change(toggle, to: true)
        try clickAlert("Enable Collection", on: window)
        waitForClipboard(models)
        XCTAssertTrue(models.collectionEnabled)
        XCTAssertFalse(models.collectionPaused)
        XCTAssertTrue(toggle.isOn)
        try store.observe(changeCount: 1, content: ClipboardContent(text: "Retained", type: .text),
                          sourceName: "Fixture", sourceBundleID: "org.example.fixture")

        change(toggle, to: false)
        XCTAssertTrue(toggle.isOn)
        try clickAlert("Cancel", on: window)
        XCTAssertTrue(models.collectionEnabled)
        XCTAssertTrue(toggle.isOn)

        change(toggle, to: false)
        try clickAlert("Turn Off and Retain", on: window)
        waitForClipboard(models)
        XCTAssertFalse(models.collectionEnabled)
        XCTAssertFalse(toggle.isOn)
        XCTAssertEqual(try store.query(dataTypes: ["text"]).entries.count, 1)

        change(toggle, to: true)
        try clickAlert("Enable Collection", on: window)
        waitForClipboard(models)
        change(toggle, to: false)
        try clickAlert("Turn Off and Delete", on: window, destructive: true)
        waitForClipboard(models)
        XCTAssertFalse(models.collectionEnabled)
        XCTAssertTrue(try store.query(dataTypes: ["text"]).entries.isEmpty)

        change(toggle, to: true)
        try clickAlert("Enable Collection", on: window)
        waitForClipboard(models)
        try store.observe(changeCount: 2, content: ClipboardContent(text: "Clear me", type: .text),
                          sourceName: "Fixture", sourceBundleID: "org.example.fixture")
        let clear = try XCTUnwrap(descendants(card, of: ClipboardHistoryClearButtonView.self).first)
        clear.performClick(nil)
        XCTAssertEqual(try store.query(dataTypes: ["text"]).entries.count, 1)
        try clickAlert("Cancel", on: window)
        XCTAssertEqual(try store.query(dataTypes: ["text"]).entries.count, 1)
        clear.performClick(nil)
        try clickAlert("Clear History", on: window, destructive: true)
        waitForClipboard(models)
        XCTAssertTrue(try store.query(dataTypes: ["text"]).entries.isEmpty)
    }

    func testPauseAndRetentionKeepTheirViewsAcrossModelUpdates() throws {
        let fixture = try makePrivacyPageFixture()
        let card = ClipboardHistorySettingsCardView(model: fixture.clipboard)
        let window = mount(card)
        defer { window.close() }
        let pause = try XCTUnwrap(descendants(card, of: GeneralSettingsToggle.self).last)
        let retention = try XCTUnwrap(descendants(card, of: SettingsCapsulePopUpButton.self).first)
        XCTAssertFalse(pause.isEnabled)
        XCTAssertFalse(retention.isEnabled)
        fixture.clipboard.collectionEnabled = true
        flush(window)
        change(pause, to: true)
        XCTAssertTrue(fixture.clipboard.collectionPaused)
        let menu = try XCTUnwrap(retention.selectionMenu())
        invoke(try XCTUnwrap(menu.item(withTitle: "1 week")))
        XCTAssertEqual(fixture.clipboard.retention, .oneWeek)
        fixture.clipboard.retention = .oneMonth
        flush(window)
        XCTAssertTrue(descendants(card, of: SettingsCapsulePopUpButton.self).first === retention)
        XCTAssertEqual(retention.selectedIndex, 2)
    }

    func testExclusionMenuSubmitAndRemove() throws {
        try requireScreenForPresentation()
        let fixture = try makePrivacyPageFixture()
        let card = ClipboardHistorySettingsCardView(model: fixture.clipboard)
        let window = mount(card, show: true)
        defer { window.close() }

        let menu = card.exclusionMenu()
        XCTAssertEqual(menu.items.map(\.title), ["Choose Application…", "Enter Bundle Identifier…"])
        let enter = try XCTUnwrap(menu.items.last)
        invoke(enter)
        let popover = try XCTUnwrap(card.bundleIDEntry)
        let field = try XCTUnwrap(descendants(popover.view, of: NSTextField.self).first)
        let add = try XCTUnwrap(descendants(popover.view, of: NSButton.self).first)
        func type(_ text: String, into field: NSTextField) {
            field.stringValue = text
            field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
        }

        XCTAssertFalse(add.isEnabled)
        type("  \n", into: field)
        try pressReturn(in: field)
        XCTAssertTrue(card.bundleIDEntry === popover)
        XCTAssertFalse(add.isEnabled)
        type("  org.example.return \n", into: field)
        try pressReturn(in: field)
        XCTAssertNil(card.bundleIDEntry)
        XCTAssertEqual(field.stringValue, "")
        XCTAssertTrue(fixture.clipboard.excludedApplications.contains("org.example.return"))

        invoke(enter)
        let another = try XCTUnwrap(card.bundleIDEntry)
        let anotherField = try XCTUnwrap(descendants(another.view, of: NSTextField.self).first)
        let anotherAdd = try XCTUnwrap(descendants(another.view, of: NSButton.self).first)
        type(" org.example.add ", into: anotherField)
        XCTAssertTrue(anotherAdd.isEnabled)
        anotherAdd.performClick(nil)
        XCTAssertNil(card.bundleIDEntry)
        XCTAssertEqual(anotherField.stringValue, "")
        XCTAssertTrue(fixture.clipboard.excludedApplications.contains("org.example.add"))
        flush(window)
        try button("Remove exclusion for org.example.add", in: card).performClick(nil)
        XCTAssertFalse(fixture.clipboard.excludedApplications.contains("org.example.add"))
    }

    func testPluginSearchPagingAndAccess() throws {
        let fixture = try makePrivacyPageFixture()
        let manifests = try (0..<23).map(makePrivacyPlugin)
        let model = PluginDataManagementModel(manifests: { manifests }, refused: { [] })
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        model.refresh()
        let card = PluginDataManagementCardView(model: model, privacy: fixture.privacy)
        let window = mount(card)
        defer { window.close() }

        try button("Show More Plugins", in: card).performClick(nil)
        XCTAssertEqual(model.visible.count, 23)
        let search = try XCTUnwrap(descendants(card, of: NSTextField.self).first { $0.placeholderString == "Search Plugins" })
        search.stringValue = "Privacy Plugin 0"
        search.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: search))
        XCTAssertEqual(model.search, "Privacy Plugin 0")
        XCTAssertEqual(model.visible.map(\.id), [manifests[0].id])
        flush(window)
    }

    func testPluginGroupHeaderTogglesAndExposesActions() throws {
        let fixture = try makePrivacyPageFixture()
        let manifest = try makePrivacyPlugin(0)
        let model = PluginDataManagementModel(manifests: { [manifest] }, refused: { [] })
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        model.storedBytes = { _ in 48_000 }
        model.refresh()
        var removal: PluginID?
        let card = PluginDataManagementCardView(model: model, privacy: fixture.privacy) { removal = $0.id }
        let window = mount(card)
        defer { window.close() }
        let header = try button(manifest.name, in: card)
        XCTAssertEqual(header.accessibilityRole(), .disclosureTriangle)
        XCTAssertFalse(header.isAccessibilityExpanded())
        XCTAssertEqual(header.frame.height, 44)
        let caret = try XCTUnwrap(descendants(header, of: HostIconView.self).first { $0.icon == .caretDown })
        let edge = header.convert(NSPoint(x: header.bounds.maxX - 1, y: header.bounds.midY), to: header.superview)
        XCTAssertTrue(header.hitTest(edge) === header)
        XCTAssertFalse(accessibilityDump(of: card).contains("Clear Plugin Data"))

        header.performClick(nil)
        flush(window)
        XCTAssertTrue(header.isAccessibilityExpanded())
        XCTAssertEqual(caret.icon, .caretUp)
        XCTAssertTrue(model.expanded.contains(manifest.id))
        let capabilityName = PluginCapability.readSelectedText.localizedTitle
        let grant = try button("Grant Access: Privacy Plugin 0, \(capabilityName)", in: card)
        XCTAssertFalse(grant.isHiddenOrHasHiddenAncestor)
        grant.performClick(nil)
        flush(window)
        let decision = { fixture.privacy.capabilityGrants(for: manifest).first { $0.capability == .readSelectedText }?.decision }
        XCTAssertEqual(decision(), .granted)
        try button("Revoke Access: Privacy Plugin 0, \(capabilityName)", in: card).performClick(nil)
        XCTAssertEqual(decision(), .denied)

        let clear = try button("Clear Plugin Data: Privacy Plugin 0", in: card)
        XCTAssertFalse(clear.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(clear.accessibilityRole(), .link)
        XCTAssertFalse(try button("Plugin Settings…", in: card).isHiddenOrHasHiddenAncestor)
        try button("Remove Plugin…", in: card).performClick(nil)
        XCTAssertEqual(removal, manifest.id)
        let usage = ByteCountFormatter.string(fromByteCount: 48_000, countStyle: .file)
        XCTAssertTrue(descendants(card, of: HostLabel.self).contains { $0.text == usage })

        header.performClick(nil)
        flush(window)
        XCTAssertFalse(header.isAccessibilityExpanded())
        XCTAssertEqual(caret.icon, .caretDown)
        XCTAssertFalse(model.expanded.contains(manifest.id))
        XCTAssertTrue(grant.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(clear.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(try button(manifest.name, in: card) === header)
    }

    func testPluginClearAndFailureAlerts() throws {
        try requireScreenForPresentation()
        let fixture = try makePrivacyPageFixture()
        let manifest = try makePrivacyPlugin(0)
        let model = PluginDataManagementModel(manifests: { [manifest] }, refused: { [] })
        model.runInBackground = { $0() }
        model.deliver = { $0() }
        var cleared: [PluginID] = []
        model.clearPluginData = { cleared.append($0) }
        model.refresh()
        model.toggleDetails(manifest.id)
        let card = PluginDataManagementCardView(model: model, privacy: fixture.privacy)
        let window = mount(card, show: true)
        defer { window.close() }

        let clear = try button("Clear Plugin Data: Privacy Plugin 0", in: card)
        clear.performClick(nil)
        flush(window)
        XCTAssertEqual(model.pendingClear?.id, manifest.id)
        XCTAssertTrue(cleared.isEmpty)
        try clickAlert("Cancel", on: window)
        XCTAssertNil(model.pendingClear)
        clear.performClick(nil)
        flush(window)
        window.endSheet(try XCTUnwrap(window.attachedSheet), returnCode: .abort)
        waitForSheetToClose(window)
        XCTAssertNil(model.pendingClear)
        clear.performClick(nil)
        flush(window)
        try clickAlert("Clear Plugin Data", on: window, destructive: true)
        XCTAssertEqual(cleared, [manifest.id])
        XCTAssertNil(model.pendingClear)

        model.failure = "Could not load retained data."
        flush(window)
        window.endSheet(try XCTUnwrap(window.attachedSheet), returnCode: .abort)
        waitForSheetToClose(window)
        XCTAssertNil(model.failure)
        model.failure = "Could not load retained data."
        flush(window)
        try clickAlert("OK", on: window)
        XCTAssertNil(model.failure)
    }

    func testAppearanceRefreshesAndExclusionsScrollOnAppearanceAndChange() throws {
        let fixture = try makePrivacyPageFixture()
        for index in 0..<25 { fixture.clipboard.addExcludedApplication(bundleID: "org.example.app\(index)") }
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
        let card = try XCTUnwrap(descendants(page, of: ClipboardHistorySettingsCardView.self).first)
        let document = try XCTUnwrap(scroll.documentView)
        // The page scrolls on the main queue after the column settles.
        let headingTop = { card.exclusionsHeading.convert(card.exclusionsHeading.bounds, to: document).minY }
        ClipboardHistoryTestFixture.wait { abs(scroll.contentView.bounds.minY - headingTop()) <= 0.5 }
        XCTAssertEqual(scroll.contentView.bounds.minY, headingTop(), accuracy: 0.5)
        scroll.contentView.scroll(to: .zero)
        fixture.clipboard.exclusionsFocus = UUID()
        flush(window)
        ClipboardHistoryTestFixture.wait { abs(scroll.contentView.bounds.minY - headingTop()) <= 0.5 }
        XCTAssertEqual(scroll.contentView.bounds.minY, headingTop(), accuracy: 0.5)
        XCTAssertTrue(descendants(page, of: ClipboardHistorySettingsCardView.self).first === card)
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

    private func requireScreenForPresentation() throws {
        _ = NSApplication.shared
        try XCTSkipIf(NSScreen.screens.isEmpty, "AppKit cannot order a sheet or popover without a screen.")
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

    private func pressReturn(in field: NSTextField) throws {
        let value = field.stringValue
        let window = try XCTUnwrap(field.window)
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor())
        editor.string = value
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    }

    private func clickAlert(_ name: String, on parent: NSWindow, destructive: Bool = false) throws {
        let sheet = try XCTUnwrap(parent.attachedSheet)
        let root = try XCTUnwrap(sheet.contentView)
        let button = try XCTUnwrap(descendants(root, of: NSButton.self).first { $0.title == name })
        XCTAssertEqual(button.hasDestructiveAction, destructive)
        if name == "Cancel" || name == "OK" { XCTAssertEqual(button.keyEquivalent, "\u{1B}") }
        button.performClick(nil)
        waitForSheetToClose(parent)
    }

    private func waitForSheetToClose(_ window: NSWindow) {
        let deadline = Date().addingTimeInterval(2)
        while window.attachedSheet != nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(window.attachedSheet)
        flush(window)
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
