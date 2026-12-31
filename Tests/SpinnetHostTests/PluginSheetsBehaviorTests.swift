import AppKit
import XCTest
import SpinnetTestSupport
import SpinnetWindowing
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class PluginSheetsBehaviorTests: XCTestCase {
    func testInstallationFactoryUsesCancelAndInstallPaths() throws {
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current, defaults: try PluginSheetFixtures.defaults())
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let store = FakePluginStore { _ in .init(manifest: manifest, requestedAccess: manifest.capabilities) }
        model.pluginInstaller.store = store
        let source = URL(fileURLWithPath: "/tmp/InstallationSheet.spinnetplugin")
        model.pluginInstaller.installPackage(at: source)
        let pending = try XCTUnwrap(model.pluginInstaller.pendingInstallation)
        let cancel = installSheet(model, pending)
        try button("Cancel", in: cancel.view).performClick(nil)
        XCTAssertNil(model.pluginInstaller.pendingInstallation)
        XCTAssertTrue(store.installed.isEmpty)

        model.pluginInstaller.installPackage(at: source)
        let install = installSheet(model, pending)
        try button("Install", in: install.view).performClick(nil)
        XCTAssertNil(model.pluginInstaller.pendingInstallation)
        XCTAssertEqual(store.installed.map(\.source), [source])
        XCTAssertEqual(store.installed.first?.isAgreed, true)
    }

    private func installSheet(_ model: SettingsWindowModel, _ pending: PendingPluginInstallation) -> PluginReviewSheetViewController {
        PluginReviewSheetViewController(installations: [pending], onCancel: model.pluginInstaller.cancelPendingInstallation,
                                        onInstall: model.pluginInstaller.confirmPendingInstallation)
    }

    func testInstallationListsAllAccessAndAgreesOnce() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let grants = PluginCapabilityGrantStore()
        let model = try settingsWindowModel(manifest, grants: grants)
        let store = FakePluginStore { _ in .init(manifest: manifest, requestedAccess: manifest.capabilities) }
        model.pluginInstaller.store = store
        model.pluginInstaller.installPackage(at: URL(fileURLWithPath: "/tmp/InstallationSheet.spinnetplugin"))
        let sheet = installSheet(model, try XCTUnwrap(model.pluginInstaller.pendingInstallation))
        _ = sheet.view
        let list = try XCTUnwrap(sheet.lists[manifest.id])
        XCTAssertEqual(list.rows.map(\.access.capability), [.readSelectedText, .contactHTTPS, .writeClipboard])
        XCTAssertTrue(descendants(list, of: NSSwitch.self).isEmpty)
        XCTAssertTrue(store.installed.isEmpty)
        sheet.confirm.performClick(nil)
        XCTAssertEqual(store.installed.map(\.isAgreed), [true])
        XCTAssertEqual(store.installed.first?.review.manifest, manifest)
    }

    func testAskingAgainNamesTheHostsTheUserHadAdded() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let review = PluginInstallationReview(manifest: manifest, requestedAccess: [.contactHTTPS], addedHTTPSHosts: ["self.example.org"])
        let offer = PluginUpdatesModel.Confirmation.Item(installed: InstalledPlugin(manifest), offer: .init(
            tag: "v", manifest: manifest, review: review, packageURL: URL(fileURLWithPath: "/tmp/Fixture")))
        for sheet in [
            PluginReviewSheetViewController(allowing: [.contactHTTPS], of: manifest, addedHosts: ["self.example.org"], icon: nil,
                                            onCancel: {}, onAllow: {}),
            PluginReviewSheetViewController(confirmation: .init(items: [offer]), onDecline: {}, onUpdate: {})
        ] {
            _ = sheet.view
            let hosts = try XCTUnwrap(sheet.lists[manifest.id]?.access.first?.details.first { $0.label == "Hosts" })
            XCTAssertEqual(hosts.lines, ["api.example.com", "self.example.org"])
        }
    }

    func testAMissingAppIsSaidFirstAndThePluginStillInstalls() throws {
        let manifest = try PluginSheetFixtures.manifest()
        let pending = PendingPluginInstallation(source: URL(fileURLWithPath: "/tmp/missing"), review: .init(
            manifest: manifest, requestedAccess: [], prerequisites: [
                .init(kind: .externalApp(bundleID: "com.example.target", displayName: "Target App"),
                      commandIDs: manifest.commands.map(\.id), isSatisfied: false)]))
        var installed = false
        let sheet = PluginReviewSheetViewController(installations: [pending], onCancel: {}, onInstall: { installed = true })
        let row = try XCTUnwrap(descendants(sheet.view, of: SettingsControlRow.self).first)
        XCTAssertEqual(row.text.title.text, "Target App")
        XCTAssertEqual(row.detail, "Not on this Mac, needed by Run")
        sheet.confirm.performClick(nil)
        XCTAssertTrue(installed)
    }

    func testUpdatesAskOnlyForWhatIsNew() throws {
        let commands = [CommandDeclaration(id: CommandID("run"), title: "Run", execution: .javascript, script: "run.js")]
        func manifest(_ name: String, _ version: String, _ access: [PluginCapability]) throws -> PluginManifest {
            try PluginManifest(id: PluginID("com.example.\(name.lowercased())"), name: name, version: version,
                               capabilities: access, commands: commands)
        }
        func item(_ from: PluginManifest, _ to: PluginManifest, asks: [PluginCapability]) -> PluginUpdatesModel.Confirmation.Item {
            .init(installed: InstalledPlugin(from), offer: .init(tag: "v", manifest: to, review: .init(manifest: to, requestedAccess: asks),
                                                packageURL: URL(fileURLWithPath: "/tmp/\(to.name)")))
        }
        let first = item(try manifest("First", "1.0.0", [.keepAwake]), try manifest("First", "1.1.0", [.keepAwake, .writeClipboard]),
                         asks: [.writeClipboard])
        let second = item(try manifest("Second", "1.0.0", []), try manifest("Second", "2.0.0", []), asks: [])
        XCTAssertEqual(first.newAccess, [.writeClipboard])
        XCTAssertEqual(second.newAccess, [])

        var confirmed = false
        let sheet = PluginReviewSheetViewController(confirmation: .init(items: [first, second]), onDecline: {}, onUpdate: { confirmed = true })
        _ = sheet.view
        XCTAssertEqual(sheet.confirm.title, "Update 2 Plugins")
        XCTAssertEqual(Set(sheet.lists.keys), [first.id])
        let row = try XCTUnwrap(sheet.lists[first.id]?.rows.first)
        XCTAssertEqual(sheet.lists[first.id]?.rows.count, 1)
        XCTAssertEqual(row.access.capability, .writeClipboard)
        XCTAssertTrue(descendants(row, of: NSSwitch.self).isEmpty)
        sheet.confirm.performClick(nil)
        XCTAssertTrue(confirmed)

        let single = PluginReviewSheetViewController(confirmation: .init(items: [first]), onDecline: {}, onUpdate: {})
        _ = single.view
        XCTAssertEqual(single.confirm.title, "Update")
        XCTAssertEqual(single.lists[first.id]?.rows.first?.access, row.access)
    }

    func testThePluginWithTheMostSeriousAccessComesFirst() throws {
        let sheet = PluginReviewSheetViewController(installations: try [
            pendingInstallation("Awake", [.keepAwake]), pendingInstallation("Nothing", []),
            pendingInstallation("Translator", [.readSelectedText, .openURL]), pendingInstallation("Reader", [.readSelectedText]),
            pendingInstallation("Controller", [.controlExternalApp])
        ], onCancel: {}, onInstall: {})
        let window = mount(sheet)
        defer { window.close() }
        let shown = sheet.lists.sorted { $0.value.convert($0.value.bounds, to: nil).maxY > $1.value.convert($1.value.bounds, to: nil).maxY }
        XCTAssertEqual(shown.map(\.key.rawValue), ["controller", "translator", "reader", "awake"].map { "com.example.\($0)" })
    }

    func testAListFadesAtEachEdgeItGoesOnBeyond() throws {
        func list(of count: Int) throws -> (HostScrollView, NSWindow) {
            let sheet = PluginReviewSheetViewController(installations: try (0..<count).map {
                try pendingInstallation("Plugin\($0)", [.readSelectedText, .openURL])
            }, onCancel: {}, onInstall: {})
            let window = mount(sheet)
            return (try XCTUnwrap(descendants(sheet.view, of: HostScrollView.self).first), window)
        }
        let (short, shortWindow) = try list(of: 2)
        defer { shortWindow.close() }
        XCTAssertEqual(edgeOpacities(of: short), [1, 1])

        let (long, longWindow) = try list(of: 8)
        defer { longWindow.close() }
        XCTAssertEqual(edgeOpacities(of: long), [1, 0])
        let document = try XCTUnwrap(long.documentView)
        let end = document.frame.height - long.contentView.bounds.height
        document.scroll(NSPoint(x: 0, y: end / 2))
        XCTAssertEqual(edgeOpacities(of: long), [0, 0])
        document.scroll(NSPoint(x: 0, y: end))
        XCTAssertEqual(edgeOpacities(of: long), [0, 1])
        document.scroll(.zero)
        XCTAssertEqual(edgeOpacities(of: long), [1, 0])
    }

    private func edgeOpacities(of scroll: HostScrollView) -> [CGFloat]? {
        guard let mask = scroll.layer?.mask else { return [1, 1] }
        guard let colors = (mask as? CAGradientLayer)?.colors as? [CGColor],
              let top = colors.first, let bottom = colors.last else { return nil }
        return [top.alpha, bottom.alpha]
    }

    private func pendingInstallation(_ name: String, _ access: [PluginCapability]) throws -> PendingPluginInstallation {
        let command = CommandDeclaration(id: CommandID("run"), title: "Run", execution: .javascript, script: "run.js")
        let manifest = try PluginManifest(id: PluginID("com.example.\(name.lowercased())"), name: name, version: "1.0.0", capabilities: access,
                                          capabilityScopes: access == [.controlExternalApp] ? [.init(
                                              capability: .controlExternalApp, commandIDs: [command.id],
                                              externalApps: [.init(bundleID: "com.example.app", name: "App", scripting: true)])] : [],
                                          commands: [command])
        return PendingPluginInstallation(source: URL(fileURLWithPath: "/tmp/\(name)"),
                                         review: .init(manifest: manifest, requestedAccess: access))
    }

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
        XCTAssertTrue(descendants(sheet.view, of: CapsuleSegmentedControl.self).isEmpty)
        XCTAssertTrue(descendants(sheet.view, of: PluginAccessListView.self).isEmpty)

        let choice = try XCTUnwrap(descendants(sheet.view, of: SettingsCapsulePopUpButton.self).first)
        try choose(1, from: choice)
        XCTAssertEqual(host.pluginSettingsStore?.values(for: manifest.id)["language"], .string("French"))

        let endpoint = try textField("Address", in: sheet.view)
        write("http://api.example.com", into: endpoint)
        sheet.done.performClick(nil)
        XCTAssertEqual(host.privacy.pluginSettingsManifest, manifest)
        XCTAssertFalse(endpoint.isHiddenOrHasHiddenAncestor, "Done goes back to the setting that needs the user")

        write("https://api.example.com/v2", into: endpoint)
        sheet.done.performClick(nil)
        XCTAssertNil(host.privacy.pluginSettingsManifest)
        XCTAssertEqual(host.pluginSettingsStore?.values(for: manifest.id)["endpoint"], .string("https://api.example.com/v2"))
    }

    func testSettingsRouteForMissingAccessSettingsAndLibraryDetails() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true, fields: [
            .init(kind: .text, title: "Name", key: "name")
        ])
        let grants = PluginCapabilityGrantStore()
        let host = try settingsWindowModel(manifest, grants: grants)
        host.showPluginSettings(manifest.id)
        XCTAssertEqual(host.privacy.pluginAwaitingAgreement, manifest)
        XCTAssertNil(host.privacy.pluginSettingsManifest)
        host.privacy.cancelAgreement()
        grants.agree(to: manifest)
        host.showPluginSettings(manifest.id)
        XCTAssertEqual(host.privacy.pluginSettingsManifest, manifest)
        XCTAssertNil(host.requestedPluginDetails)

        let plain = try PluginSheetFixtures.manifest(access: true)
        let other = try settingsWindowModel(plain, grants: grants)
        grants.agree(to: plain)
        other.showPluginSettings(plain.id)
        XCTAssertEqual(other.requestedPluginDetails, plain.id)
        XCTAssertEqual(other.page, .menu)
        XCTAssertNil(other.privacy.pluginSettingsManifest)
        other.pluginDetailsShown()
        XCTAssertNil(other.requestedPluginDetails)
    }

    func testTheScreenshotPluginsSettingsCanBeReached() throws {
        let manifest = try OfficialPluginFixtures.named("Screenshot").manifest
        let grants = PluginCapabilityGrantStore()
        grants.agree(to: manifest)
        let model = try settingsWindowModel(manifest, grants: grants)
        XCTAssertFalse(manifest.hasSettings)
        XCTAssertTrue(model.hasPluginSettings(manifest))

        model.showPluginSettings(manifest.id)

        XCTAssertEqual(model.privacy.pluginSettingsManifest?.id, manifest.id)
        let sheet = PluginSettingsSheetViewController(model: model, manifest: manifest) {}
        let window = mount(sheet)
        defer { window.close() }
        XCTAssertFalse(descendants(sheet.view, of: SettingsControlRow.self).isEmpty)
    }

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
        let controller = PluginReviewSheetViewController(installations: [pending],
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
        let controller = PluginSettingsSheetViewController(manifest: model.manifest,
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
        let sheet = PluginSettingsSheetViewController(manifest: fixture.manifest,
                                                      contents: .init(connections: fixture.model), onDone: {})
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

    func testConfigurationEditorCanShrinkBelowItsInsetsAndRecoverWithFocus() throws {
        for boxed in [false, true] {
            let editor = ConfigurationTextEditorView(text: "First line\nSecond line", placeholder: "Text", tabMovesFocus: boxed,
                                                      onChange: { _ in XCTFail("Layout must not edit the value") })
            if boxed { editor.showFieldBox() }
            let window = mount(editor)
            defer { window.close() }
            let scroll = try XCTUnwrap(editor.textView.enclosingScrollView)
            let fullSize = editor.frame.size
            let original = scroll.frame
            XCTAssertFalse(original.isEmpty)
            XCTAssertEqual(scroll.contentView.fittingSize.height, 0, "The clip must be able to collapse without breaking constraints")
            XCTAssertTrue(window.makeFirstResponder(editor.textView))
            editor.textView.setSelectedRange(NSRange(location: 2, length: 3))

            for size in [NSSize(width: 1, height: 60), NSSize(width: 100, height: 1), .zero] {
                editor.setFrameSize(size)
                editor.layoutSubtreeIfNeeded()
                XCTAssertEqual(scroll.frame, .zero)
            }
            editor.setFrameSize(fullSize)
            editor.layoutSubtreeIfNeeded()
            XCTAssertEqual(scroll.frame, original)
            XCTAssertTrue(window.firstResponder === editor.textView)
            XCTAssertEqual(editor.textView.string, "First line\nSecond line")
            XCTAssertEqual(editor.textView.selectedRange(), NSRange(location: 2, length: 3))
        }
    }

    func testMultilineTextCanStillScrollAfterTheEditorCollapses() throws {
        let text = String(repeating: "A line of text\n", count: 100)
        let editor = ConfigurationTextEditorView(text: text, placeholder: "Text", onChange: { _ in XCTFail("Unexpected edit") })
        let window = mount(editor)
        defer { window.close() }
        let scroll = try XCTUnwrap(editor.textView.enclosingScrollView)
        for width: CGFloat in [300, 480] {
            editor.setFrameSize(.zero)
            editor.layoutSubtreeIfNeeded()
            editor.setFrameSize(NSSize(width: width, height: 120))
            editor.layoutSubtreeIfNeeded()
            editor.textView.scrollRangeToVisible(NSRange(location: text.utf16.count - 1, length: 1))
            XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0)
            XCTAssertEqual(editor.textView.frame.width, scroll.contentView.bounds.width, accuracy: 0.5)
            XCTAssertEqual(editor.textView.string, text)
        }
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
        let registry = PluginRegistry(grantStore: grants)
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
