import SpinnetTestSupport
import AppKit
@testable import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class SettingsShellPresentationTests: XCTestCase {
    private enum Sheet: CaseIterable {
        case pluginSettings, installation, removal, addRepository, collection, clearing, welcomeGuide, slot

        func open(in model: SettingsWindowModel, source: String = "candidate") throws {
            switch self {
            case .pluginSettings:
                model.privacy.showPluginSettings(PluginID("com.spinnet.fixture"))
            case .installation:
                let manifest = try PluginManifest(id: PluginID("com.spinnet.candidate"), name: "Candidate", version: "1.0.0",
                    capabilities: [.readSelectedText], commands: [CommandDeclaration(
                        id: CommandID("candidate.open"), title: "Open", hostServiceID: "open.url")])
                model.pluginInstaller.store = FakePluginStore { _ in
                    PluginInstallationReview(manifest: manifest, requestedAccess: [.readSelectedText])
                }
                model.pluginInstaller.installPackage(at: URL(fileURLWithPath: "/tmp/\(source).spinnetplugin"))
            case .removal:
                model.pluginInstaller.keptData = { _ in PluginKeptData(hasSettings: true, credentialCount: 1, bytes: 48_000) }
                model.pluginInstaller.requestRemoval(of: PluginID("com.spinnet.fixture"))
            case .addRepository:
                model.pluginRepositories.asksForRepository = true
            case .collection:
                model.clipboardHistory.setCollecting(true)
            case .clearing:
                model.clipboardHistory.askBeforeClearing()
            case .welcomeGuide:
                model.openWelcomeGuide()
            case .slot:
                model.menuEditor.requestEdit(at: 0)
            }
        }

        func clear(in model: SettingsWindowModel) {
            switch self {
            case .pluginSettings: model.privacy.pluginSettingsManifest = nil
            case .installation: model.pluginInstaller.cancelPendingInstallation()
            case .removal: model.pluginInstaller.cancelRemoval()
            case .addRepository: model.pluginRepositories.asksForRepository = false
            case .collection: model.clipboardHistory.cancelCollecting()
            case .clearing: model.clipboardHistory.cancelClearing()
            case .welcomeGuide: model.welcomeGuide.skip()
            case .slot: model.menuEditor.editingMenuIndex = nil
            }
        }

        func isPending(in model: SettingsWindowModel) -> Bool {
            switch self {
            case .pluginSettings: model.privacy.pluginSettingsManifest != nil
            case .installation: model.pluginInstaller.pendingInstallation != nil
            case .removal: model.pluginInstaller.pendingRemoval != nil
            case .addRepository: model.pluginRepositories.asksForRepository
            case .collection: model.clipboardHistory.asksBeforeCollecting
            case .clearing: model.clipboardHistory.clearingCount != nil
            case .welcomeGuide: model.welcomeGuide.isPresented
            case .slot: model.menuEditor.editingMenuIndex != nil
            }
        }
    }

    func testSheetsFitTheirContentAndFollowPresentationState() throws {
        for kind in Sheet.allCases {
            let controller = try makeSettings(clipboard: kind == .clearing ? makeHistory() : nil)
            let window = try XCTUnwrap(controller.window)
            defer { controller.prepareToQuit(relaunching: false); controller.close() }
            try kind.open(in: controller.model)
            let sheet = try XCTUnwrap(attachedSheet(in: window), "\(kind)")

            let content = try XCTUnwrap(sheet.contentView)
            content.layoutSubtreeIfNeeded()
            let controllerView = try XCTUnwrap(sheet.contentViewController?.view)
            XCTAssertEqual(content.bounds.width, controllerView.fittingSize.width, accuracy: 0.5, "\(kind)")
            XCTAssertEqual(content.bounds.height, controllerView.fittingSize.height, accuracy: 0.5, "\(kind)")

            controller.prepareToQuit(relaunching: false)
            assertSheetClosed(in: window, "\(kind) during quit")
            XCTAssertTrue(kind.isPending(in: controller.model))
            controller.cancelQuit()
            let restored = try XCTUnwrap(attachedSheet(in: window), "\(kind) after cancelling quit")
            XCTAssertFalse(restored === sheet)

            kind.clear(in: controller.model)
            assertSheetClosed(in: window, "\(kind) after clearing state")
            try kind.open(in: controller.model)
            let reopened = try XCTUnwrap(attachedSheet(in: window))
            reopened.sendEvent(try keyEvent("\u{1B}", code: 53, in: reopened))
            assertSheetClosed(in: window, "\(kind) after Esc")
            XCTAssertFalse(kind.isPending(in: controller.model), "\(kind) after Esc")
        }
    }

    func testClearingPluginSettingsOnTheMainQueueAllowsAnotherSheet() throws {
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        try Sheet.pluginSettings.open(in: controller.model)
        let first = try XCTUnwrap(attachedSheet(in: window))
        DispatchQueue.main.async { Sheet.pluginSettings.clear(in: controller.model) }
        assertSheetClosed(in: window)
        try Sheet.removal.open(in: controller.model)
        let next = try XCTUnwrap(attachedSheet(in: window))
        XCTAssertFalse(first === next)
        XCTAssertTrue(next.contentViewController is PluginRemovalSheetViewController)
    }

    func testNewInstallationReplacesThePreviousReview() throws {
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        try Sheet.installation.open(in: controller.model, source: "first")
        let first = try XCTUnwrap(attachedSheet(in: window))
        try Sheet.installation.open(in: controller.model, source: "second")
        let second = try XCTUnwrap(attachedSheet(in: window, replacing: first))
        XCTAssertFalse(first === second)
        XCTAssertNil(first.sheetParent)
        XCTAssertEqual(controller.model.pluginInstaller.pendingInstallation?.source.lastPathComponent, "second.spinnetplugin")
    }

    func testARepositoryReviewShowsAfterLeavingTheMarketplace() throws {
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let repositories = controller.model.pluginRepositories
        let manifest = try PluginManifest(id: PluginID("com.example.listed"), name: "Listed", version: "1.0.0", capabilities: [.writeClipboard],
            commands: [CommandDeclaration(id: CommandID("listed.copy"), title: "Copy", hostServiceID: "clipboard.write")],
            updateSource: PluginRepositoryModel.official)
        let listedReview = PluginInstallationReview(manifest: manifest, requestedAccess: [.writeClipboard])
        let plugin = PublishedPlugin(id: manifest.id, releaseTitle: "Listed", version: "1.0.0")
        var downloads: [() -> Void] = []
        repositories.runListingInBackground = { $0() }
        repositories.runInBackground = { downloads.append($0) }
        repositories.deliver = { $0() }
        repositories.listReleases = { _, _ in PluginRepositoryListing(plugins: [plugin], isTruncated: false) }
        repositories.lookUpRelease = { _, _ in
            PluginReleaseLookup(offer: PluginUpdateOffer(tag: "v1", manifest: manifest, review: listedReview,
                                                         packageURL: URL(fileURLWithPath: "/tmp/listed")), refusals: [])
        }
        controller.model.pluginInstaller.store = FakePluginStore { _ in listedReview }
        repositories.open()
        repositories.install(plugin)

        controller.select(page: .general)
        controller.close()
        downloads.removeFirst()()
        drainMainQueue()
        XCTAssertNil(currentSheet(in: window), "Nothing shows while Settings is closed")
        window.orderFront(nil)
        controller.select(page: .general)

        let review = try XCTUnwrap(attachedSheet(in: window))
        XCTAssertTrue(review.contentViewController is PluginReviewSheetViewController)
        review.sendEvent(try keyEvent("\u{1B}", code: 53, in: review))
        assertSheetClosed(in: window)
        XCTAssertNil(repositories.pendingReview)
        XCTAssertFalse(repositories.isInstalling, "The next install is not blocked")
    }

    func testAlertContentAndActionsFollowTheModel() throws {
        _ = NSApplication.shared
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current, defaults: try makeDefaults())
        let presentations = SettingsPresentations(model: model, openURL: { _ in false }, openAccessibilitySettings: {})
        let installer = model.pluginInstaller

        installer.installationResult = PluginInstallationResult(title: "Installed", message: "Ready")
        let content = try XCTUnwrap(presentations.nextAlert)
        XCTAssertEqual(content.title, "Installed")
        XCTAssertEqual(content.message, "Ready")
        XCTAssertEqual(content.buttons.map(\.title), ["OK"])
        let ok = try XCTUnwrap(content.buttons.first)
        XCTAssertEqual(ok.role, .cancel)
        presentations.performAlertAction(ok.id)
        XCTAssertNil(installer.installationResult)
        XCTAssertNil(presentations.nextAlert)
    }

    func testUndoableEditsAskNothing() throws {
        _ = NSApplication.shared
        let editor = try makeEditor()
        try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count)
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: try makeDefaults())
        let presentations = SettingsPresentations(model: model, openURL: { _ in false }, openAccessibilitySettings: {})

        XCTAssertTrue(model.menuEditor.deleteSlot(at: 1))
        XCTAssertNil(presentations.nextAlert)
        XCTAssertTrue(model.menuEditor.placePreset(pluginID: "com.spinnet.fixture", at: 0))
        XCTAssertNil(presentations.nextAlert)
        model.appearance.menuSize = "Large"
        model.appearance.reset()
        XCTAssertNil(presentations.nextAlert)
    }

    func testAlertsAnswerToEscapeTheirButtonAndTheModel() throws {
        try requireAlertWindowServer()
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let model = controller.model.pluginInstaller
        let result = PluginInstallationResult(title: "Plugin Installed", message: "The Plugin is ready.")

        model.installationResult = result
        let alert = try XCTUnwrap(attachedSheet(in: window))
        let buttons = try checkAlert(alert, title: result.title, message: result.message, titles: ["OK"])
        XCTAssertEqual(buttons["OK"]?.keyEquivalent, "\u{1B}")
        alert.sendEvent(try keyEvent("\u{1B}", code: 53, in: alert))
        assertSheetClosed(in: window)
        XCTAssertNil(model.installationResult)

        model.installationResult = result
        try click("OK", in: window)
        XCTAssertNil(model.installationResult)

        model.installationResult = result
        XCTAssertNotNil(attachedSheet(in: window))
        model.installationResult = nil
        assertSheetClosed(in: window)
    }

    func testQuittingTakesDownAndRestoresAnAlert() throws {
        try requireAlertWindowServer()
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let result = PluginInstallationResult(title: "Installed", message: "Ready")
        controller.model.pluginInstaller.installationResult = result
        XCTAssertNotNil(attachedSheet(in: window))
        controller.prepareToQuit(relaunching: false)
        assertSheetClosed(in: window)
        XCTAssertEqual(controller.model.pluginInstaller.installationResult, result)
        controller.cancelQuit()
        XCTAssertNotNil(attachedSheet(in: window))
    }

    func testTheRemovalSheetNamesTheLossOnceDataIsNotKept() throws {
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let installer = controller.model.pluginInstaller
        let store = FakePluginStore()
        installer.store = store
        for keeps in [true, false] {
            try Sheet.removal.open(in: controller.model)
            let sheet = try XCTUnwrap(attachedSheet(in: window))
            let removal = try XCTUnwrap(sheet.contentViewController as? PluginRemovalSheetViewController)
            XCTAssertTrue(removal.keepsData.isOn)
            if !keeps {
                removal.keepsData.isOn = false
                _ = removal.keepsData.sendAction(removal.keepsData.action, to: removal.keepsData.target)
            }
            XCTAssertEqual(removal.remove.title, keeps ? "Remove" : "Remove and Delete Data")
            XCTAssertEqual(removal.remove.role, keeps ? .accent : .destructive)
            XCTAssertEqual(removal.remove.keyEquivalent, keeps ? "\r" : "")
            removal.remove.performClick(nil)
            assertSheetClosed(in: window)
            XCTAssertNil(installer.pendingRemoval)
        }
        XCTAssertEqual(store.keptData, [true, false])
    }

    private func requireAlertWindowServer() throws {
        _ = NSApplication.shared
        // Ordering an NSAlert sheet without a screen traps inside AppKit.
        try XCTSkipIf(NSScreen.screens.isEmpty, "Native NSAlert sheets require a screen")
    }

    func testTheClearHistorySheetClearsOnlyWhenConfirmed() throws {
        let store = try makeHistory()
        let controller = try makeSettings(clipboard: store)
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let model = controller.model.clipboardHistory
        let undo = HostUndoPresenter()
        model.undo = undo

        model.askBeforeClearing()
        var sheet = try XCTUnwrap(attachedSheet(in: window))
        XCTAssertTrue(sheet.contentViewController is ClipboardHistoryClearSheetViewController)
        sheet.sendEvent(try keyEvent("\r", code: 36, in: sheet))
        drainMainQueue()
        XCTAssertEqual(model.clearingCount, 1, "Return does nothing")
        XCTAssertTrue(currentSheet(in: window) === sheet)
        try XCTUnwrap(buttons(in: sheet)["Cancel"]).performClick(nil)
        assertSheetClosed(in: window)
        XCTAssertEqual(store.copyCount, 1)

        model.askBeforeClearing()
        sheet = try XCTUnwrap(attachedSheet(in: window))
        let clear = try XCTUnwrap(buttons(in: sheet)["Clear History"] as? HostCapsuleButton)
        XCTAssertEqual(clear.role, .destructive)
        clear.performClick(nil)
        runMainLoop(timeout: 3) { undo.shown != nil }
        assertSheetClosed(in: window)
        XCTAssertEqual(store.copyCount, 0)
        XCTAssertEqual(undo.shown?.title, "Cleared 1 entry")
    }

    private func makeHistory() throws -> ClipboardHistoryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        try store.applyControl(.configure(enabled: true, paused: false, retentionDays: 7))
        try store.observe(changeCount: 1, content: .init(text: "one", type: .text), sourceName: "Notes", sourceBundleID: "notes")
        return store
    }

    private func makeSettings(clipboard: ClipboardHistoryStore? = nil) throws -> SettingsWindowController {
        _ = NSApplication.shared
        let defaults = try makeDefaults()
        let editor = try makeEditor()
        try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count)
        let controller = SettingsWindowController(editor: editor, defaults: defaults, clipboardHistoryStore: clipboard)
        controller.window?.orderFrontRegardless()
        return controller
    }

    private func makeDefaults() throws -> UserDefaults {
        let name = TestDefaults.suite("settings-presentations")
        let defaults = TestDefaults.open(name)
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func currentSheet(in window: NSWindow, excluding previous: NSWindow? = nil) -> NSWindow? {
        // Offscreen AppKit windows have no window number. Their sheets
        // still have a parent and can receive the same dismissal events.
        // A dismissed alert's window keeps its parent until it is released.
        if let attached = window.attachedSheet, attached !== previous { return attached }
        return NSApp.windows.first { $0 !== previous && $0.sheetParent === window && $0.isVisible }
    }

    private func attachedSheet(in window: NSWindow, replacing previous: NSWindow? = nil) -> NSWindow? {
        window.contentView?.layoutSubtreeIfNeeded()
        runMainLoop { currentSheet(in: window, excluding: previous) != nil }
        let sheet = currentSheet(in: window, excluding: previous)
        sheet?.contentView?.layoutSubtreeIfNeeded()
        return sheet
    }

    private func assertSheetClosed(in window: NSWindow, _ message: String = "",
                                   file: StaticString = #filePath, line: UInt = #line) {
        runMainLoop { currentSheet(in: window) == nil }
        drainMainQueue()
        XCTAssertNil(currentSheet(in: window), message, file: file, line: line)
    }

    private func views(in view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(views) }

    private func buttons(in alert: NSWindow) -> [String: NSButton] {
        let buttons = alert.contentView.map(views)?.compactMap { $0 as? NSButton } ?? []
        return Dictionary(buttons.map { ($0.title, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func checkAlert(_ alert: NSWindow, title: String, message: String, titles: [String]) throws -> [String: NSButton] {
        let text = try views(in: XCTUnwrap(alert.contentView)).compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertTrue(text.contains(title), "\(text) lacks \(title)")
        XCTAssertTrue(text.contains(message), "\(text) lacks \(message)")
        let buttons = buttons(in: alert)
        XCTAssertEqual(Set(buttons.keys), Set(titles))
        return buttons
    }

    private func click(_ title: String, in window: NSWindow, destructive: Bool = false,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let alert = try XCTUnwrap(attachedSheet(in: window), "No alert to press \(title)", file: file, line: line)
        let button = try XCTUnwrap(buttons(in: alert)[title], title, file: file, line: line)
        XCTAssertEqual(button.hasDestructiveAction, destructive)
        button.performClick(nil)
        assertSheetClosed(in: window, file: file, line: line)
    }

    private func keyEvent(_ characters: String, code: UInt16, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }
}
