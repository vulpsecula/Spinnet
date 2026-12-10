import AppKit
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class PluginSheetsBehaviorTests: XCTestCase {
    func testInstallationFactoryUsesCancelAndInstallPaths() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current, defaults: try PluginSheetFixtures.defaults())
        let manifest = try PluginSheetFixtures.manifest(access: true)
        var installed: [URL] = []
        model.menuEditor.reviewPluginInstallation = { _ in .init(manifest: manifest, requestedAccess: manifest.capabilities) }
        model.menuEditor.installPlugin = { installed.append($0); return manifest }
        let source = URL(fileURLWithPath: "/tmp/InstallationSheet.spinnetplugin")
        model.menuEditor.installPluginPackage(at: source)
        let pending = try XCTUnwrap(model.menuEditor.pendingInstallation)
        let cancel = PluginInstallSheet.makeSettingsSheet(model: model, installation: pending)
        XCTAssertTrue(cancel is PluginInstallSheetViewController)
        try button("Cancel", in: cancel.view).performClick(nil)
        XCTAssertNil(model.menuEditor.pendingInstallation)
        XCTAssertTrue(installed.isEmpty)

        model.menuEditor.installPluginPackage(at: source)
        let install = PluginInstallSheet.makeSettingsSheet(model: model, installation: pending)
        try button("Install", in: install.view).performClick(nil)
        XCTAssertNil(model.menuEditor.pendingInstallation)
        XCTAssertEqual(installed, [source])
    }

    func testSettingsFactoryRefusesThenSavesAndSupportsDoneAndCancel() throws {
        let directory = try PluginSheetFixtures.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = try PluginSheetFixtures.manifest(fields: [
            .init(kind: .choice, title: "Language", choices: ["English", "French"], key: "language")
        ], defaults: ["language": .string("English")])
        let host = try settingsWindowModel(manifest)
        host.pluginSettingsStore = try PluginSettingsStore(fileURL: directory.appendingPathComponent("settings.json"))

        host.privacy.showPluginSettings(manifest.id)
        let settings = PluginConsentSheet.makeSettingsSheet(model: host)
        XCTAssertTrue(settings is PluginSettingsSheetViewController)
        let draft = try XCTUnwrap(host.pluginSettingsModel(for: manifest))
        draft.values["language"] = .string("Invalid")
        try button("Save", in: settings.view).performClick(nil)
        XCTAssertNotNil(draft.error)
        XCTAssertEqual(host.privacy.pluginSettingsManifest, manifest)
        draft.values["language"] = .string("French")
        try button("Save", in: settings.view).performClick(nil)
        XCTAssertNil(host.privacy.pluginSettingsManifest)
        XCTAssertEqual(host.pluginSettingsStore?.values(for: manifest.id)["language"], .string("French"))

        host.privacy.showPluginSettings(manifest.id)
        let cancel = PluginConsentSheet.makeSettingsSheet(model: host)
        try XCTUnwrap(host.pluginSettingsModel(for: manifest)).values["language"] = .string("English")
        try button("Cancel", in: cancel.view).performClick(nil)
        XCTAssertNil(host.privacy.pluginSettingsManifest)
        XCTAssertEqual(host.pluginSettingsStore?.values(for: manifest.id)["language"], .string("French"))

        let plain = try PluginSheetFixtures.manifest()
        let doneHost = try settingsWindowModel(plain)
        doneHost.privacy.showPluginSettings(plain.id)
        let done = PluginConsentSheet.makeSettingsSheet(model: doneHost)
        try button("Done", in: done.view).performClick(nil)
        XCTAssertNil(doneHost.privacy.pluginSettingsManifest)
    }

    func testPermissionsReturnsWithoutRecreatingOrSavingDraft() throws {
        let draft = try PluginSheetFixtures.settings()
        var closed = false
        let controller = PluginSettingsSheetViewController(privacy: try PluginSheetFixtures.privacy([draft.manifest]),
            manifest: draft.manifest, onDone: { closed = true }, onCancel: { closed = true }, settings: draft)
        let window = mount(controller)
        defer { window.close() }
        let field = try textField("A name", in: controller.view)
        write("Draft", into: field)
        let manage = try button("Manage Permissions", in: controller.view)
        manage.performClick(nil)
        XCTAssertTrue(field.isHiddenOrHasHiddenAncestor)
        try button("Done", in: controller.view).performClick(nil)
        XCTAssertFalse(closed)
        XCTAssertFalse(field.isHiddenOrHasHiddenAncestor)
        XCTAssertIdentical(try textField("A name", in: controller.view), field)
        XCTAssertEqual(field.stringValue, "Draft")
        XCTAssertEqual(draft.values["name"], .string("Draft"))

        manage.performClick(nil)
        let permissions = try XCTUnwrap(descendants(controller.view, of: PluginPermissionsPageView.self).first)
        let escape = try key("\u{1b}", code: 53, window: window)
        XCTAssertTrue(permissions.performKeyEquivalent(with: escape))
        XCTAssertFalse(field.isHiddenOrHasHiddenAncestor)
        XCTAssertFalse(closed)
    }

    func testEscapeAndReturnActivateSheetActions() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let pending = PendingPluginInstallation(source: URL(fileURLWithPath: "/tmp/keys"),
            review: .init(manifest: manifest, requestedAccess: manifest.capabilities))
        var actions: [String] = []
        let controller = PluginInstallSheetViewController(installation: pending,
            onCancel: { actions.append("cancel") }, onInstall: { actions.append("install") })
        let window = mount(controller)
        defer { window.close() }
        XCTAssertTrue(try button("Cancel", in: controller.view)
            .performKeyEquivalent(with: key("\u{1b}", code: 53, window: window)))
        let install = try button("Install", in: controller.view)
        XCTAssertEqual(install.keyEquivalent, "\r")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("\r", code: 36, window: window)))
        XCTAssertEqual(actions, ["cancel", "install"])
    }

    func testEditorsUpdateTheDraftAndTheSameControlsReflectModelChanges() throws {
        let draft = try PluginSheetFixtures.settings(includeURL: true)
        let form = PluginSettingsFormView(model: draft)
        let window = mount(form)
        defer { window.close() }

        let name = try textField("A name", in: form)
        write("Changed", into: name)
        XCTAssertEqual(draft.values["name"], .string("Changed"))
        write("https://example.com/new", into: try textField("Web address", in: form))
        XCTAssertEqual(draft.values["website"], .string("https://example.com/new"))
        let choice = try XCTUnwrap(descendants(form, of: NSPopUpButton.self).first)
        choice.selectItem(withTitle: "French")
        NSApp.sendAction(try XCTUnwrap(choice.action), to: choice.target, from: choice)
        XCTAssertEqual(draft.values["choice"], .string("French"))
        let toggle = try XCTUnwrap(descendants(form, of: NSSwitch.self).first)
        toggle.state = .off
        NSApp.sendAction(try XCTUnwrap(toggle.action), to: toggle.target, from: toggle)
        XCTAssertEqual(draft.values["toggle"], .bool(false))
        write("/tmp", into: try textField("Folder", in: form))
        write("/tmp/example.txt", into: try textField("File", in: form))
        XCTAssertEqual(draft.values["folder"], .string("/tmp"))
        XCTAssertEqual(draft.values["file"], .string("/tmp/example.txt"))

        let editor = try XCTUnwrap(descendants(form, of: ConfigurationTextEditorView.self).first)
        editor.textView.string = "Line 1\nLine 2"
        editor.textView.didChangeText()
        XCTAssertEqual(draft.values["notes"], .string("Line 1\nLine 2"))

        let secure = try textField("Not set", in: form)
        XCTAssertTrue(secure is NSSecureTextField)
        write("example-key", into: secure)
        XCTAssertEqual(draft.secrets["main"], "example-key")
        try button(spoken: "Show the key", in: form).performClick(nil)
        let visible = try textField("Not set", in: form)
        XCTAssertFalse(visible is NSSecureTextField)
        XCTAssertEqual(visible.stringValue, "example-key")
        write("changed-key", into: visible)
        try button(spoken: "Hide the key", in: form).performClick(nil)
        XCTAssertIdentical(try textField("Not set", in: form), secure)
        XCTAssertEqual(secure.stringValue, "changed-key")
        XCTAssertEqual(draft.secrets["main"], "changed-key")

        draft.values["name"] = .string("From model")
        draft.values["choice"] = .string("English")
        form.updateConstraintsForSubtreeIfNeeded()
        form.layoutSubtreeIfNeeded()
        XCTAssertIdentical(try textField("A name", in: form), name)
        XCTAssertEqual(name.stringValue, "From model")
        XCTAssertEqual(choice.titleOfSelectedItem, "English")
    }

    func testOrderedChoicesAndEndpointConsent() throws {
        let draft = try PluginSheetFixtures.settings()
        draft.values["endpoint"] = .string("https://self.example.org")
        let form = PluginSettingsFormView(model: draft)
        let window = mount(form)
        defer { window.close() }

        try button("Third", in: form).performClick(nil)
        XCTAssertEqual(draft.orderedChoices(for: "sources"), ["Second", "First", "Third"])
        form.updateConstraintsForSubtreeIfNeeded()
        try button(spoken: "Move Third up", in: form).performClick(nil)
        XCTAssertEqual(draft.orderedChoices(for: "sources"), ["Second", "Third", "First"])
        try button("Second", in: form).performClick(nil)
        XCTAssertEqual(draft.orderedChoices(for: "sources"), ["Third", "First"])

        let consent = try button("Allow Fixture to contact self.example.org", in: form)
        consent.performClick(nil)
        XCTAssertEqual(draft.allowedEndpointHosts, ["self.example.org"])
        consent.performClick(nil)
        XCTAssertTrue(draft.allowedEndpointHosts.isEmpty)
    }

    func testRowsCanBeAddedEditedMovedAndRemovedAndCancelRemovesNewRow() throws {
        let draft = try PluginSheetFixtures.settings()
        let controller = PluginSettingsSheetViewController(privacy: try PluginSheetFixtures.privacy([draft.manifest]),
            manifest: draft.manifest, onDone: {}, onCancel: {}, settings: draft)
        let window = mount(controller)
        defer { window.close() }
        window.orderFrontRegardless()
        let add = try button("Add Row", in: controller.view)
        add.performClick(nil)
        XCTAssertEqual(draft.rows(for: "rows").count, 1)
        let firstSheet = try XCTUnwrap(attachedSheet(to: window))
        try button("Cancel", in: try XCTUnwrap(firstSheet.contentView)).performClick(nil)
        XCTAssertTrue(draft.rows(for: "rows").isEmpty)

        add.performClick(nil)
        let secondSheet = try XCTUnwrap(attachedSheet(to: window))
        let content = try XCTUnwrap(secondSheet.contentView)
        let save = try button("Save", in: content)
        XCTAssertFalse(save.isEnabled)
        write("Example", into: try textField("A name", in: content))
        write("https://example.com/?q={query}", into: try textField("Search URL", in: content))
        XCTAssertTrue(save.isEnabled)
        save.performClick(nil)
        XCTAssertEqual(draft.rows(for: "rows").first?["name"], "Example")
        draft.values["rows"] = .array(draft.rows(for: "rows").map { .object($0.mapValues(JSONValue.string)) }
                                      + [.object(["name": .string("Second"), "url": .string("https://example.com/{query}")])])
        controller.view.updateConstraintsForSubtreeIfNeeded()
        try button(spoken: "Move Second up", in: controller.view).performClick(nil)
        XCTAssertEqual(draft.rows(for: "rows").map { $0["name"] }, ["Second", "Example"])
        controller.view.updateConstraintsForSubtreeIfNeeded()
        try button(spoken: "Edit Example", in: controller.view).performClick(nil)
        let edit = try XCTUnwrap(attachedSheet(to: window)?.contentView)
        write("Renamed", into: try textField("A name", in: edit))
        try button("Save", in: edit).performClick(nil)
        XCTAssertEqual(draft.rows(for: "rows").last?["name"], "Renamed")
        controller.view.updateConstraintsForSubtreeIfNeeded()
        try button(spoken: "Remove Second", in: controller.view).performClick(nil)
        XCTAssertEqual(draft.rows(for: "rows").map { $0["name"] }, ["Renamed"])
    }

    func testConnectionsRefreshOnAppearanceAndActivationAndCloseOnRemoval() throws {
        let state = ConnectionState()
        let fixture = try PluginSheetFixtures.connections { state.status }
        let section = ExternalAppConnectionsSectionView(model: fixture.model)
        let window = mount(section)
        defer { window.close() }
        XCTAssertTrue(drain { fixture.model.rows.first?.status == .permissionNeeded })
        state.status = .ready
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        XCTAssertTrue(drain { fixture.model.rows.first?.status == .ready })
        section.removeFromSuperview()
        var closed = false
        fixture.model.refresh { closed = !$0 }
        XCTAssertTrue(closed)
    }

    func testScreenshotOptionsRemainEditableWhenSavingIsOff() throws {
        let model = ScreenshotSettingsModel(defaults: try PluginSheetFixtures.defaults())
        model.afterCapture = .copyToClipboard
        let section = ScreenshotSettingsSectionView(model: model)
        let window = mount(section)
        defer { window.close() }

        let radio = try XCTUnwrap(descendants(section, of: NSButton.self).first {
            $0.accessibilityLabel()?.hasPrefix("JPEG:") == true
        })
        radio.performClick(nil)
        XCTAssertEqual(model.format, .jpeg)
        XCTAssertEqual(model.afterCapture, .copyToClipboard)

        let popUp = try XCTUnwrap(descendants(section, of: NSPopUpButton.self).first)
        popUp.selectItem(at: try XCTUnwrap(ScreenshotSettings.AfterCapture.allCases.firstIndex(of: .copyAndSave)))
        NSApp.sendAction(try XCTUnwrap(popUp.action), to: popUp.target, from: popUp)
        XCTAssertEqual(model.afterCapture, .copyAndSave)
    }

    func testFocusMovingEditorWritesTextAndUsesItsReturnAction() throws {
        var value = ""
        var submissions = 0
        let editor = ConfigurationTextEditorView(text: "", placeholder: "Multiline text", tabMovesFocus: true,
                                                  onReturn: { submissions += 1 }, onChange: { value = $0 })
        let window = mount(editor)
        defer { window.close() }

        editor.textView.string = "Written"
        editor.textView.didChangeText()
        XCTAssertEqual(value, "Written")
        let delegate = try XCTUnwrap(editor.textView.delegate)
        XCTAssertEqual(delegate.textView?(editor.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))), true)
        XCTAssertEqual(submissions, 1)
        editor.updateText("From the model")
        XCTAssertEqual(editor.textView.string, "From the model")
        XCTAssertEqual(value, "Written")
    }

    func testStorageRefreshesOnAppearance() throws {
        let directory = try PluginSheetFixtures.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pluginID = PluginID("com.example.sheets")
        let storage = PluginStorage(directory: directory)
        let model = PluginStorageModel(pluginID: pluginID, storage: storage)
        let view = PluginStorageSectionView(model: model, pluginName: "Fixture")
        try storage.setValue(.string("Stored data"), forKey: "value", of: pluginID)
        XCTAssertFalse(model.canClear)
        let window = mount(view)
        defer { window.close() }
        XCTAssertTrue(model.canClear)
    }

    func testStorageClearNeedsConfirmation() throws {
        _ = NSApplication.shared
        try XCTSkipIf(NSScreen.screens.isEmpty, "Native NSAlert sheets require a screen")
        let directory = try PluginSheetFixtures.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pluginID = PluginID("com.example.sheets")
        let storage = PluginStorage(directory: directory)
        let model = PluginStorageModel(pluginID: pluginID, storage: storage)
        let view = PluginStorageSectionView(model: model, pluginName: "Fixture")
        try storage.setValue(.string("Stored data"), forKey: "value", of: pluginID)
        let window = mount(view)
        defer { window.close() }
        window.orderFrontRegardless()
        XCTAssertTrue(model.canClear)
        let clear = try button("Clear Stored Data…", in: view)
        clear.performClick(nil)
        XCTAssertTrue(model.canClear)
        let cancelAlert = try XCTUnwrap(attachedSheet(to: window)?.contentView)
        try button("Cancel", in: cancelAlert).performClick(nil)
        XCTAssertTrue(model.canClear)
        clear.performClick(nil)
        let confirmAlert = try XCTUnwrap(attachedSheet(to: window)?.contentView)
        try button("Clear Stored Data", in: confirmAlert).performClick(nil)
        XCTAssertFalse(model.canClear)
        XCTAssertEqual(try storage.keys(of: pluginID), [])
    }

    private func settingsWindowModel(_ manifest: PluginManifest) throws -> SettingsWindowModel {
        let registry = PluginRegistry()
        try registry.register(.init(rootURL: URL(fileURLWithPath: "/tmp/PluginSettings"), manifest: manifest))
        let configuration = try HostConfiguration(actions: [], menu: .init(slots: [.empty]))
        return SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration),
                                   metadata: .current, defaults: try PluginSheetFixtures.defaults())
    }

    private func attachedSheet(to window: NSWindow) -> NSWindow? {
        func findSheet() -> NSWindow? {
            window.attachedSheet ?? NSApp.windows.first { $0.sheetParent === window && $0.isVisible }
        }
        _ = drain { findSheet() != nil }
        return findSheet()
    }

    private func mount(_ controller: NSViewController) -> NSWindow {
        let window = makeWindow()
        window.contentViewController = controller
        controller.view.layoutSubtreeIfNeeded()
        return window
    }

    private func mount(_ view: NSView) -> NSWindow {
        let window = makeWindow()
        window.contentView?.addSubview(view)
        view.frame = NSRect(x: 0, y: 0, width: 552, height: 700)
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 700), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    private func descendants<T: NSView>(_ view: NSView, of type: T.Type) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants($0, of: type) }
    }

    private func button(_ title: String, in view: NSView) throws -> NSButton {
        try XCTUnwrap(descendants(view, of: NSButton.self).first {
            $0.title == title && !$0.isHiddenOrHasHiddenAncestor
        }, title)
    }

    private func button(spoken title: String, in view: NSView) throws -> NSButton {
        try XCTUnwrap(descendants(view, of: NSButton.self).first {
            $0.accessibilityLabel() == title && !$0.isHiddenOrHasHiddenAncestor
        }, title)
    }

    private func textField(_ placeholder: String, in view: NSView) throws -> NSTextField {
        try XCTUnwrap(descendants(view, of: NSTextField.self).first {
            $0.placeholderString == placeholder && !$0.isHiddenOrHasHiddenAncestor
        }, placeholder)
    }

    private func write(_ text: String, into field: NSTextField) {
        field.stringValue = text
        field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
    }

    private func key(_ characters: String, code: UInt16, window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code))
    }

    private func drain(until predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(2)
        while !predicate(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        return predicate()
    }

    private final class ConnectionState {
        private let lock = NSLock()
        private var value: ExternalAppConnectionStatus = .permissionNeeded
        var status: ExternalAppConnectionStatus {
            get { lock.lock(); defer { lock.unlock() }; return value }
            set { lock.lock(); defer { lock.unlock() }; value = newValue }
        }
    }
}
