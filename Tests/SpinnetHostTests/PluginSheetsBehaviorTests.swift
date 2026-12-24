import AppKit
import XCTest
import SpinnetWindowing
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
        let cancel = installSheet(model, pending)
        try button("Cancel", in: cancel.view).performClick(nil)
        XCTAssertNil(model.menuEditor.pendingInstallation)
        XCTAssertTrue(installed.isEmpty)

        model.menuEditor.installPluginPackage(at: source)
        let install = installSheet(model, pending)
        try button("Install", in: install.view).performClick(nil)
        XCTAssertNil(model.menuEditor.pendingInstallation)
        XCTAssertEqual(installed, [source])
    }

    private func installSheet(_ model: SettingsWindowModel, _ pending: PendingPluginInstallation) -> PluginReviewSheetViewController {
        PluginReviewSheetViewController(installation: pending, onCancel: model.menuEditor.cancelPendingInstallation,
                                        onInstall: { model.menuEditor.confirmPendingInstallation(declining: $0) })
    }

    /// Every switch starts on when installing. What is turned off is off in
    /// the Plugin's own sheet too, and says so before it is installed.
    func testAccessTurnedOffBeforeInstallingIsDenied() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let grants = PluginCapabilityGrantStore()
        let model = try settingsWindowModel(manifest, grants: grants)
        model.menuEditor.reviewPluginInstallation = { _ in .init(manifest: manifest, requestedAccess: manifest.capabilities) }
        model.menuEditor.installPlugin = { _ in manifest }
        model.menuEditor.installPluginPackage(at: URL(fileURLWithPath: "/tmp/InstallationSheet.spinnetplugin"))
        let sheet = installSheet(model, try XCTUnwrap(model.menuEditor.pendingInstallation))
        _ = sheet.view
        let rows = try XCTUnwrap(sheet.lists[manifest.id]).rows
        XCTAssertEqual(rows.count, manifest.capabilities.count)
        XCTAssertTrue(rows.allSatisfy(\.toggle.isOn))
        let selected = try XCTUnwrap(rows.first { $0.access.capability == .readSelectedText })
        selected.toggle.performClick(nil)
        XCTAssertEqual(selected.text.detail, "Run will be unavailable")

        sheet.confirm.performClick(nil)

        func decision(_ capability: PluginCapability) -> PluginCapabilityGrantDecision {
            grants.decision(for: manifest.id, pluginVersion: manifest.version, capability: capability,
                            scope: manifest.scope(for: capability))
        }
        XCTAssertEqual(decision(.readSelectedText), .denied)
        XCTAssertEqual(decision(.writeClipboard), .granted)
        XCTAssertEqual(decision(.contactHTTPS), .granted)
    }

    func testAMissingAppIsSaidFirstAndThePluginStillInstalls() throws {
        let manifest = try PluginSheetFixtures.manifest()
        let pending = PendingPluginInstallation(source: URL(fileURLWithPath: "/tmp/missing"), review: .init(
            manifest: manifest, requestedAccess: [], prerequisites: [
                .init(kind: .externalApp(bundleID: "com.example.target", displayName: "Target App"),
                      commandIDs: manifest.commands.map(\.id), isSatisfied: false)]))
        var declined: Set<PluginCapability>?
        let sheet = PluginReviewSheetViewController(installation: pending, onCancel: {}, onInstall: { declined = $0 })
        let row = try XCTUnwrap(descendants(sheet.view, of: SettingsControlRow.self).first)
        XCTAssertEqual(row.text.title.text, "Target App")
        XCTAssertEqual(row.detail, "Not on this Mac, needed by Run")
        sheet.confirm.performClick(nil)
        XCTAssertEqual(declined, [])
    }

    /// Several updates are one sheet that lists those asking for more, with
    /// every switch off.
    func testUpdatesAskOnlyForWhatIsNew() throws {
        let commands = [CommandDeclaration(id: CommandID("run"), title: "Run", execution: .javascript, script: "run.js")]
        func manifest(_ name: String, _ version: String, _ access: [PluginCapability]) throws -> PluginManifest {
            try PluginManifest(id: PluginID("com.example.\(name.lowercased())"), name: name, version: version,
                               capabilities: access, commands: commands)
        }
        func item(_ from: PluginManifest, _ to: PluginManifest, asks: [PluginCapability]) -> PluginUpdatesModel.Confirmation.Item {
            .init(installed: from, offer: .init(tag: "v", manifest: to, review: .init(manifest: to, requestedAccess: asks),
                                                packageURL: URL(fileURLWithPath: "/tmp/\(to.name)")))
        }
        // Undecided since an earlier version: not new, so not asked here.
        let first = item(try manifest("First", "1.0.0", [.keepAwake]), try manifest("First", "1.1.0", [.keepAwake, .writeClipboard]),
                         asks: [.keepAwake, .writeClipboard])
        let second = item(try manifest("Second", "1.0.0", []), try manifest("Second", "2.0.0", []), asks: [])
        XCTAssertEqual(first.newAccess, [.writeClipboard])
        XCTAssertEqual(second.newAccess, [])

        var allowed: [PluginID: Set<PluginCapability>]?
        let sheet = PluginReviewSheetViewController(confirmation: .init(items: [first, second]), onDecline: {}, onUpdate: { allowed = $0 })
        _ = sheet.view
        XCTAssertEqual(sheet.confirm.title, "Update 2 Plugins")
        XCTAssertEqual(Set(sheet.lists.keys), [first.id])
        let row = try XCTUnwrap(sheet.lists[first.id]?.rows.first)
        XCTAssertEqual(sheet.lists[first.id]?.rows.count, 1)
        XCTAssertFalse(row.toggle.isOn)
        row.toggle.performClick(nil)
        sheet.confirm.performClick(nil)
        XCTAssertEqual(allowed?[first.id], [.writeClipboard])

        let single = PluginReviewSheetViewController(confirmation: .init(items: [first]), onDecline: {}, onUpdate: { _ in })
        _ = single.view
        XCTAssertEqual(single.confirm.title, "Update")
        XCTAssertEqual(single.lists[first.id]?.rows.first?.text.detail, "New in 1.1.0")
    }

    /// Changes apply as they are made; Done closes the sheet once everything
    /// shown is in use, and Esc closes it as it is.
    func testChangesApplyAtOnceAndDoneWaitsForWhatIsNotInUse() throws {
        let directory = try PluginSheetFixtures.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = try PluginSheetFixtures.manifest(access: true, fields: [
            .init(kind: .choice, title: "Language", choices: ["English", "French"], key: "language"),
            .init(kind: .httpsEndpoint, title: "Endpoint", placeholder: "Address", key: "endpoint")
        ], defaults: ["language": .string("English"), "endpoint": .string("https://api.example.com")])
        let host = try settingsWindowModel(manifest)
        host.pluginSettingsStore = try PluginSettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        host.privacy.showPluginSettings(manifest.id)
        let sheet = PluginSettingsSheetViewController(model: host, manifest: manifest) { host.closePluginSettings() }
        let window = mount(sheet)
        defer { window.close() }
        XCTAssertFalse(descendants(sheet.view, of: NSButton.self).contains { ($0.accessibilityLabel() ?? "").hasPrefix("Remove") },
                       "The Library removes a Plugin, not its settings")
        try part("Settings", in: sheet.view).performClick(nil)

        let choice = try XCTUnwrap(descendants(sheet.view, of: SettingsCapsulePopUpButton.self).first)
        try choose(1, from: choice)
        XCTAssertEqual(host.pluginSettingsStore?.values(for: manifest.id)["language"], .string("French"))

        let endpoint = try textField("Address", in: sheet.view)
        write("http://api.example.com", into: endpoint)
        try part("Access", in: sheet.view).performClick(nil)
        sheet.done.performClick(nil)
        XCTAssertEqual(host.privacy.pluginSettingsManifest, manifest)
        XCTAssertFalse(endpoint.isHiddenOrHasHiddenAncestor, "Done goes back to the setting that needs the user")

        write("https://api.example.com/v2", into: endpoint)
        sheet.done.performClick(nil)
        XCTAssertNil(host.privacy.pluginSettingsManifest)
        XCTAssertEqual(host.pluginSettingsStore?.values(for: manifest.id)["endpoint"], .string("https://api.example.com/v2"))
    }

    /// One sheet holds the settings and the access. The Settings page keeps
    /// what was typed while the other shows, and both are equally tall.
    func testSettingsAndAccessShareOneSheet() throws {
        let draft = try PluginSheetFixtures.settings()
        let privacy = try PluginSheetFixtures.privacy([draft.manifest])
        let controller = PluginSettingsSheetViewController(manifest: draft.manifest, privacy: privacy,
                                                           contents: .init(settings: draft), onDone: {})
        let window = mount(controller)
        defer { window.close() }
        let field = try textField("A name", in: controller.view)
        write("Draft", into: field)
        let size = controller.view.fittingSize
        try part("Access", in: controller.view).performClick(nil)
        XCTAssertTrue(field.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(controller.view.fittingSize, size)

        let row = try XCTUnwrap(controller.accessList?.rows.first { $0.access.capability == .readSelectedText })
        XCTAssertFalse(row.toggle.isOn)
        row.toggle.performClick(nil)
        XCTAssertEqual(decision(.readSelectedText, draft.manifest, privacy), .granted)
        XCTAssertTrue(controller.view.performKeyEquivalent(with: try key("z", code: 6, flags: .command, window: window)))
        XCTAssertEqual(decision(.readSelectedText, draft.manifest, privacy), .notDetermined, "⌘Z takes the switch back")
        XCTAssertFalse(row.toggle.isOn)
        XCTAssertTrue(controller.view.performKeyEquivalent(with: try key("z", code: 6, flags: [.command, .shift], window: window)))
        XCTAssertEqual(decision(.readSelectedText, draft.manifest, privacy), .granted)

        try part("Settings", in: controller.view).performClick(nil)
        XCTAssertIdentical(try textField("A name", in: controller.view), field)
        XCTAssertEqual(field.stringValue, "Draft")
    }

    /// Without settings there is nothing to switch between, and a sheet that
    /// opens to ask for access opens on it.
    func testASheetWithoutSettingsShowsAccessAlone() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let host = try settingsWindowModel(manifest)
        host.privacy.showPluginSettings(manifest.id)
        let sheet = PluginSettingsSheetViewController(model: host, manifest: manifest) { host.closePluginSettings() }
        let window = mount(sheet)
        defer { window.close() }
        XCTAssertNil(sheet.settingsPage)
        XCTAssertTrue(descendants(sheet.view, of: CapsuleSegmentedControl.self).isEmpty)
        XCTAssertEqual(sheet.accessList?.rows.count, 3)
        sheet.done.performClick(nil)
        XCTAssertNil(host.privacy.pluginSettingsManifest)
    }

    /// Clear Data is offered while something is kept. It clears at once, the
    /// sheet starts over from the defaults, and ⌘Z brings the data back.
    func testClearDataClearsAtOnceAndUndoBringsItBack() throws {
        let directory = try PluginSheetFixtures.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = try PluginSheetFixtures.manifest(fields: [
            .init(kind: .choice, title: "Language", choices: ["English", "French"], key: "language")
        ], defaults: ["language": .string("English")])
        let host = try settingsWindowModel(manifest)
        let store = try PluginSettingsStore(fileURL: directory.appendingPathComponent("settings.json"))
        host.pluginSettingsStore = store
        host.pluginData.runInBackground = { $0() }
        host.pluginData.deliver = { $0() }
        host.pluginData.clearPluginData = { id in
            let values = store.values(for: id)
            try store.restoreValues(nil, for: id)
            return HostUndoSteps(undo: { try store.restoreValues(values, for: id) }, discard: {})
        }
        host.privacy.showPluginSettings(manifest.id)
        let sheet = PluginSettingsSheetViewController(model: host, manifest: manifest) { host.closePluginSettings() }
        let window = mount(sheet)
        defer { window.close(); host.undo.end() }
        XCTAssertThrowsError(try link("Clear Fixture data", in: sheet.view), "nothing is kept yet")
        let settings = try XCTUnwrap(host.pluginSettingsModel(for: manifest))
        settings.set(.string("French"), for: "language")
        window.contentView?.layoutSubtreeIfNeeded()
        sheet.applyModelState()
        try link("Clear Fixture data", in: sheet.view).performClick(nil)
        XCTAssertFalse(store.hasValues(for: manifest.id))
        XCTAssertEqual(settings.values["language"], .string("English"))
        XCTAssertTrue(sheet.view.performKeyEquivalent(with: try key("z", code: 6, flags: .command, window: window)))
        XCTAssertEqual(settings.values["language"], .string("French"))
    }

    private func decision(_ capability: PluginCapability, _ manifest: PluginManifest,
                          _ privacy: PrivacyPermissionsModel) -> PluginCapabilityGrantDecision? {
        privacy.capabilityGrants(for: manifest).first { $0.capability == capability }?.decision
    }

    private func part(_ title: String, in view: NSView) throws -> NSButton {
        try button(title, in: try XCTUnwrap(descendants(view, of: CapsuleSegmentedControl.self).first))
    }

    private func link(_ title: String, in view: NSView) throws -> PrivacyFooterLink {
        guard let link = descendants(view, of: PrivacyFooterLink.self).first(where: {
            $0.accessibilityLabel() == title && !$0.isHiddenOrHasHiddenAncestor
        }) else { throw CocoaError(.featureUnsupported) }
        return link
    }

    private func choose(_ index: Int, from popUp: SettingsCapsulePopUpButton) throws {
        let item = try XCTUnwrap(popUp.selectionMenu()?.item(at: index))
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    }

    func testEscapeAndReturnActivateSheetActions() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let pending = PendingPluginInstallation(source: URL(fileURLWithPath: "/tmp/keys"),
            review: .init(manifest: manifest, requestedAccess: manifest.capabilities))
        var actions: [String] = []
        let controller = PluginReviewSheetViewController(installation: pending,
            onCancel: { actions.append("cancel") }, onInstall: { _ in actions.append("install") })
        let window = mount(controller)
        defer { window.close() }
        XCTAssertTrue(try button("Cancel", in: controller.view)
            .performKeyEquivalent(with: key("\u{1b}", code: 53, window: window)))
        let install = try button("Install", in: controller.view)
        XCTAssertEqual(install.keyEquivalent, "\r")
        XCTAssertTrue(try window.performKeyEquivalent(with: key("\r", code: 36, window: window)))
        XCTAssertEqual(actions, ["cancel", "install"])
    }

    func testEditorsChangeTheSettingsAndFollowThem() throws {
        let model = try PluginSheetFixtures.settings(includeURL: true)
        let page = PluginSettingsPageView(model: model)
        let window = mount(page)
        defer { window.close() }

        let name = try textField("A name", in: page)
        write("Changed", into: name)
        XCTAssertEqual(model.text("name"), "Changed")
        write("https://example.com/new", into: try textField("Web address", in: page))
        XCTAssertEqual(model.text("website"), "https://example.com/new")
        let choice = try XCTUnwrap(descendants(page, of: SettingsCapsulePopUpButton.self).first)
        try choose(1, from: choice)
        XCTAssertEqual(model.values["choice"], .string("French"))
        let toggle = try XCTUnwrap(descendants(page, of: NSSwitch.self).first)
        toggle.performClick(nil)
        XCTAssertEqual(model.values["toggle"], .bool(false))
        write("/tmp", into: try textField("Folder", in: page))
        write("/tmp/example.txt", into: try textField("File", in: page))
        let editor = try XCTUnwrap(descendants(page, of: ConfigurationTextEditorView.self).first)
        editor.textView.string = "Line 1\nLine 2"
        editor.textView.didChangeText()
        XCTAssertNil(model.finish())
        XCTAssertEqual(model.values["name"], .string("Changed"))
        XCTAssertEqual(model.values["website"], .string("https://example.com/new"))
        XCTAssertEqual(model.values["folder"], .string("/tmp"))
        XCTAssertEqual(model.values["file"], .string("/tmp/example.txt"))
        XCTAssertEqual(model.values["notes"], .string("Line 1\nLine 2"))

        let credential = try XCTUnwrap(descendants(page, of: CredentialFieldView.self).first)
        XCTAssertEqual(credential.hint, "Needed to use Network")
        let secure = credential.fieldInUse
        XCTAssertTrue(secure is NSSecureTextField)
        write("example-key", into: secure)
        XCTAssertEqual(model.secret(for: "main"), "example-key")
        try button(spoken: "Show the key", in: page).performClick(nil)
        let visible = credential.fieldInUse
        XCTAssertFalse(visible is NSSecureTextField)
        XCTAssertEqual(visible.stringValue, "example-key")
        write("changed-key", into: visible)
        try button(spoken: "Hide the key", in: page).performClick(nil)
        XCTAssertIdentical(credential.fieldInUse, secure)
        XCTAssertEqual(secure.stringValue, "changed-key")

        model.history.undo()
        model.set(.string("From model"), for: "name")
        model.set(.string("English"), for: "choice")
        page.applyModelState()
        XCTAssertIdentical(try textField("A name", in: page), name)
        XCTAssertEqual(name.stringValue, "From model")
        XCTAssertEqual(choice.selectedIndex, 0)
    }

    func testChoicesAreTurnedOnAndMovedAndAnUndeclaredHostIsAllowed() throws {
        let model = try PluginSheetFixtures.settings()
        let page = PluginSettingsPageView(model: model)
        let window = mount(page)
        defer { window.close() }

        try button(spoken: "Third", in: page).performClick(nil)
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Second", "First", "Third"])
        page.applyModelState()
        let third = try button(spoken: "Third", in: page)
        XCTAssertEqual(third.accessibilityValue() as? Int, 1)
        XCTAssertEqual(third.accessibilityCustomActions()?.map(\.name), ["Move Third up"], "the last cannot move down")
        XCTAssertEqual(third.accessibilityCustomActions()?.first?.handler?(), true)
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Second", "Third", "First"])
        page.applyModelState()
        window.makeFirstResponder(third)
        third.keyDown(with: try key(String(UnicodeScalar(NSUpArrowFunctionKey)!), code: 126, flags: .option, window: window))
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Third", "Second", "First"])
        page.applyModelState()
        try button(spoken: "Second", in: page).performClick(nil)
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Third", "First"])

        model.type("https://self.example.org", for: "endpoint")
        model.settle("endpoint")
        page.applyModelState()
        try button(spoken: "Allow Fixture to contact self.example.org", in: page).performClick(nil)
        XCTAssertEqual(model.values["endpoint"], .string("https://self.example.org"))
        page.applyModelState()
        XCTAssertThrowsError(try unspokenButton("Allow Fixture to contact self.example.org", in: page))
    }

    /// Dragging a choice moves it as the pointer passes the others, as one
    /// change.
    func testDraggingAChoiceMovesIt() throws {
        let model = try PluginSheetFixtures.settings()
        model.setChoice("Third", enabled: true, for: "sources")
        let page = PluginSettingsPageView(model: model)
        let window = mount(page)
        defer { window.close() }
        let list = try XCTUnwrap(descendants(page, of: SettingsReorderListView.self).first { $0.blocks.first?.id == "Second" })
        let handle = try XCTUnwrap(descendants(list.blocks[0], of: SettingsDragHandleView.self).first)
        let start = handle.convert(NSPoint(x: handle.bounds.midX, y: handle.bounds.midY), to: nil)
        handle.mouseDown(with: try mouse(.leftMouseDown, at: start, window: window))
        for distance in stride(from: CGFloat(10), through: 110, by: 20) {
            handle.mouseDragged(with: try mouse(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - distance), window: window))
        }
        handle.mouseUp(with: try mouse(.leftMouseUp, at: NSPoint(x: start.x, y: start.y - 110), window: window))
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["First", "Third", "Second"])
        model.history.undo()
        XCTAssertEqual(model.orderedChoices(for: "sources"), ["Second", "First", "Third"])
    }

    func testRowsAreAddedChangedMovedAndRemovedAndCancelAddsNothing() throws {
        let model = try PluginSheetFixtures.settings()
        let controller = PluginSettingsSheetViewController(manifest: model.manifest, privacy: try PluginSheetFixtures.privacy([model.manifest]),
                                                           contents: .init(settings: model), onDone: {})
        let window = mount(controller)
        defer { window.close() }
        window.orderFrontRegardless()
        let add = try button(spoken: "Add a row to Search Engines", in: controller.view)
        add.performClick(nil)
        let firstSheet = try XCTUnwrap(attachedSheet(to: window))
        try button("Cancel", in: try XCTUnwrap(firstSheet.contentView)).performClick(nil)
        XCTAssertTrue(model.rows(for: "rows").isEmpty)
        XCTAssertTrue(drain { window.attachedSheet == nil })

        add.performClick(nil)
        let content = try XCTUnwrap(attachedSheet(to: window)?.contentView)
        let save = try button("Save", in: content)
        XCTAssertFalse(save.isEnabled)
        write("Example", into: try textField("A name", in: content))
        let address = try XCTUnwrap(descendants(content, of: ConfigurationTextFieldView.self).last)
        write("https://example.com/?q={query}", into: address)
        XCTAssertTrue(save.isEnabled)
        save.performClick(nil)
        XCTAssertEqual(model.rows(for: "rows").first?["name"], "Example")
        XCTAssertTrue(drain { window.attachedSheet == nil })

        model.setRow(["name": "Second", "url": "https://example.com/{query}"], at: 1, in: "rows")
        controller.settingsPage?.applyModelState()
        let second = try button(spoken: "Edit Second", in: controller.view)
        XCTAssertEqual(second.accessibilityCustomActions()?.map(\.name), ["Move Second up"])
        XCTAssertEqual(second.accessibilityCustomActions()?.first?.handler?(), true)
        XCTAssertEqual(model.rows(for: "rows").map { $0["name"] }, ["Second", "Example"])
        controller.settingsPage?.applyModelState()
        try button(spoken: "Edit Example", in: controller.view).performClick(nil)
        let edit = try XCTUnwrap(attachedSheet(to: window)?.contentView)
        write("Renamed", into: try textField("A name", in: edit))
        try button("Save", in: edit).performClick(nil)
        XCTAssertEqual(model.rows(for: "rows").last?["name"], "Renamed")
        controller.settingsPage?.applyModelState()
        try button(spoken: "Remove Second", in: controller.view).performClick(nil)
        XCTAssertEqual(model.rows(for: "rows").map { $0["name"] }, ["Renamed"])
    }

    func testConnectionsAreCheckedWhenShownAndWhenTheHostIsActiveAndEndWithTheSheet() throws {
        let state = ConnectionState()
        let fixture = try PluginSheetFixtures.connections { state.status }
        let sheet = PluginSettingsSheetViewController(manifest: fixture.manifest, privacy: try PluginSheetFixtures.privacy([fixture.manifest]),
                                                      contents: .init(connections: { fixture.model }), onDone: {})
        let window = mount(sheet)
        defer { window.close() }
        sheet.viewDidAppear()
        XCTAssertTrue(drain { fixture.model.rows.first?.status == .permissionNeeded })
        sheet.applyModelState()
        XCTAssertNoThrow(try button(spoken: "Connect Spotify", in: sheet.view))
        state.status = .ready
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        XCTAssertTrue(drain { fixture.model.rows.first?.status == .ready })
        sheet.applyModelState()
        XCTAssertThrowsError(try unspokenButton("Connect Spotify", in: sheet.view), "a connected App needs no button")
        sheet.viewWillDisappear()
        var closed = false
        fixture.model.refresh { closed = $0.isEmpty }
        XCTAssertTrue(closed)
    }

    /// How a screenshot is saved shows only while screenshots are saved.
    func testScreenshotRowsFollowWhatHappensAfterACapture() throws {
        let model = ScreenshotSettingsModel(defaults: try PluginSheetFixtures.defaults())
        model.afterCapture = .copyToClipboard
        let page = PluginSettingsPageView(model: nil, screenshots: model)
        let window = mount(page)
        defer { window.close() }
        XCTAssertEqual(descendants(page, of: SettingsCapsulePopUpButton.self).filter { $0.superview != nil }.count, 1)

        let after = try XCTUnwrap(descendants(page, of: SettingsCapsulePopUpButton.self).first)
        try choose(try XCTUnwrap(ScreenshotSettings.AfterCapture.allCases.firstIndex(of: .copyAndSave)), from: after)
        XCTAssertEqual(model.afterCapture, .copyAndSave)
        XCTAssertTrue(drain { self.descendants(page, of: SettingsCapsulePopUpButton.self).count == 2 })
        let format = try XCTUnwrap(descendants(page, of: SettingsCapsulePopUpButton.self).last)
        try choose(try XCTUnwrap(ScreenshotSettings.FileFormat.allCases.firstIndex(of: .jpeg)), from: format)
        XCTAssertEqual(model.format, .jpeg)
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

    private func settingsWindowModel(_ manifest: PluginManifest,
                                     grants: PluginCapabilityGrantStore = PluginCapabilityGrantStore()) throws -> SettingsWindowModel {
        let registry = PluginRegistry()
        try registry.register(.init(rootURL: URL(fileURLWithPath: "/tmp/PluginSettings"), manifest: manifest))
        let configuration = try HostConfiguration(actions: [], menu: .init(slots: [.empty]))
        return SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration),
                                   metadata: .current, capabilityGrantStore: grants, defaults: try PluginSheetFixtures.defaults())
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
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 700), styleMask: [.titled],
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

    /// `button(spoken:)` for a button that should be gone: XCTUnwrap would
    /// record a failure.
    private func unspokenButton(_ title: String, in view: NSView) throws -> NSButton {
        guard let button = descendants(view, of: NSButton.self).first(where: {
            $0.accessibilityLabel() == title && !$0.isHiddenOrHasHiddenAncestor
        }) else { throw CocoaError(.featureUnsupported) }
        return button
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

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags = [], window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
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
