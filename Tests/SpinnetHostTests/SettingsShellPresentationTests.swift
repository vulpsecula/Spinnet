import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class SettingsShellPresentationTests: XCTestCase {
    private enum Sheet: CaseIterable {
        case pluginSettings, installation, removal, collection, welcomeGuide, slot

        func open(in model: SettingsWindowModel, source: String = "candidate") throws {
            switch self {
            case .pluginSettings:
                model.privacy.showPluginSettings(PluginID("com.spinnet.fixture"))
            case .installation:
                let manifest = try PluginManifest(id: PluginID("com.spinnet.candidate"), name: "Candidate", version: "1.0.0",
                    capabilities: [.readSelectedText], commands: [CommandDeclaration(
                        id: CommandID("candidate.open"), title: "Open", hostServiceID: "open.url")])
                model.menuEditor.reviewPluginInstallation = { _ in
                    PluginInstallationReview(manifest: manifest, requestedAccess: [.readSelectedText])
                }
                model.menuEditor.installPluginPackage(at: URL(fileURLWithPath: "/tmp/\(source).spinnetplugin"))
            case .removal:
                model.menuEditor.keptData = { _ in PluginKeptData(hasSettings: true, credentialCount: 1, bytes: 48_000) }
                model.menuEditor.requestPluginRemoval(PluginID("com.spinnet.fixture"))
            case .collection:
                model.clipboardHistory.setCollecting(true)
            case .welcomeGuide:
                model.openWelcomeGuide()
            case .slot:
                model.menuEditor.requestEdit(at: 0)
            }
        }

        func clear(in model: SettingsWindowModel) {
            switch self {
            case .pluginSettings: model.privacy.pluginSettingsManifest = nil
            case .installation: model.menuEditor.cancelPendingInstallation()
            case .removal: model.menuEditor.cancelPluginRemoval()
            case .collection: model.clipboardHistory.cancelCollecting()
            case .welcomeGuide: model.welcomeGuide.skip()
            case .slot: model.menuEditor.editingMenuIndex = nil
            }
        }

        func isPending(in model: SettingsWindowModel) -> Bool {
            switch self {
            case .pluginSettings: model.privacy.pluginSettingsManifest != nil
            case .installation: model.menuEditor.pendingInstallation != nil
            case .removal: model.menuEditor.pluginPendingRemoval != nil
            case .collection: model.clipboardHistory.asksBeforeCollecting
            case .welcomeGuide: model.welcomeGuide.isPresented
            case .slot: model.menuEditor.editingMenuIndex != nil
            }
        }
    }

    func testSheetsFitTheirContentAndFollowPresentationState() throws {
        for kind in Sheet.allCases {
            let controller = try makeSettings()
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
            XCTAssertNil(attachedSheet(in: window, waiting: false), "\(kind) during quit")
            XCTAssertTrue(kind.isPending(in: controller.model))
            controller.cancelQuit()
            let restored = try XCTUnwrap(attachedSheet(in: window), "\(kind) after cancelling quit")
            XCTAssertFalse(restored === sheet)

            kind.clear(in: controller.model)
            XCTAssertNil(attachedSheet(in: window, waiting: false), "\(kind) after clearing state")
            try kind.open(in: controller.model)
            let reopened = try XCTUnwrap(attachedSheet(in: window))
            reopened.sendEvent(try keyEvent("\u{1B}", code: 53, in: reopened))
            settle(window)
            XCTAssertFalse(kind.isPending(in: controller.model), "\(kind) after Esc")
            XCTAssertNil(attachedSheet(in: window, waiting: false))
        }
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
        XCTAssertEqual(controller.model.menuEditor.pendingInstallation?.source.lastPathComponent, "second.spinnetplugin")
    }

    func testAlertContentAndActionsFollowTheModel() throws {
        _ = NSApplication.shared
        let editor = try makeEditor()
        try editor.addEmptySlot()
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: try makeDefaults())
        let presentations = SettingsPresentations(model: model, openURL: { _ in false }, openAccessibilitySettings: {})
        let menu = model.menuEditor

        menu.installationResult = PluginInstallationResult(title: "Installed", message: "Ready")
        XCTAssertTrue(menu.requestSlotDeletion(at: 1))
        XCTAssertFalse(menu.placePreset(pluginID: "com.spinnet.fixture", at: 0))

        func check(_ title: String, _ message: String, _ titles: [String]) throws -> [HostAlertContent.Button] {
            let content = try XCTUnwrap(presentations.nextAlert)
            XCTAssertEqual(content.title, title)
            XCTAssertEqual(content.message, message)
            XCTAssertEqual(content.buttons.map(\.title), titles)
            return content.buttons
        }

        let ok = try XCTUnwrap(check("Installed", "Ready", ["OK"]).first)
        XCTAssertEqual(ok.role, .cancel)
        presentations.performAlertAction(ok.id)
        XCTAssertNil(menu.installationResult)

        let deletion = try check(menu.deletionTitle, menu.deletionMessage, ["Cancel", "Delete Slot"])
        XCTAssertEqual(deletion.map(\.role), [.cancel, .destructive])
        presentations.performAlertAction(deletion[1].id)
        XCTAssertEqual(menu.editedSlots.count, 1)

        let replacement = try check("Replace Menu Item in Slot 1?", menu.replacementMessage, ["Cancel", "Replace"])
        XCTAssertEqual(replacement.map(\.role), [.cancel, .destructive])
        XCTAssertEqual(replacement.map(\.isDefault), [false, true])
        presentations.performAlertAction(replacement[1].id)
        XCTAssertNil(menu.presetPendingReplacement)
        XCTAssertNil(presentations.nextAlert)
    }

    func testAlertOrderAndEscape() throws {
        try requireAlertWindowServer()
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let model = controller.model.menuEditor
        model.installationResult = PluginInstallationResult(title: "Plugin Installed", message: "The Plugin is ready.")
        XCTAssertTrue(model.requestSlotDeletion(at: 1))
        XCTAssertFalse(model.placePreset(pluginID: "com.spinnet.fixture", at: 0))

        for (title, message, cancel, otherButtons) in [
            ("Plugin Installed", "The Plugin is ready.", "OK", []),
            (model.deletionTitle, model.deletionMessage, "Cancel", ["Delete Slot"]),
            ("Replace Menu Item in Slot 1?", model.replacementMessage, "Cancel", ["Replace"])
        ] {
            let alert = try XCTUnwrap(attachedSheet(in: window))
            let buttons = try checkAlert(alert, title: title, message: message, titles: [cancel] + otherButtons)
            XCTAssertEqual(buttons[cancel]?.keyEquivalent, "\u{1B}")
            alert.sendEvent(try keyEvent("\u{1B}", code: 53, in: alert))
            settle(window)
        }
        XCTAssertNil(model.installationResult)
        XCTAssertNil(model.slotPendingDeletion)
        XCTAssertNil(model.presetPendingReplacement)
        XCTAssertNil(attachedSheet(in: window, waiting: false))
    }

    func testAlertButtonsAndProgrammaticDismissal() throws {
        try requireAlertWindowServer()
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let model = controller.model.menuEditor

        model.installationResult = PluginInstallationResult(title: "Installed", message: "Ready")
        try click("OK", in: window)
        XCTAssertNil(model.installationResult)
        XCTAssertTrue(model.requestSlotDeletion(at: 1))
        try click("Cancel", in: window)
        XCTAssertEqual(model.editedSlots.count, 2)
        XCTAssertTrue(model.requestSlotDeletion(at: 1))
        try click("Delete Slot", in: window, destructive: true)
        XCTAssertEqual(model.editedSlots.count, 1)

        XCTAssertFalse(model.placePreset(pluginID: "com.spinnet.fixture", at: 0))
        try click("Cancel", in: window)
        XCTAssertNil(model.presetPendingReplacement)
        XCTAssertFalse(model.placePreset(pluginID: "com.spinnet.fixture", at: 0))
        let replacement = try XCTUnwrap(attachedSheet(in: window))
        let replace = try XCTUnwrap(buttons(in: replacement)["Replace"])
        XCTAssertTrue(replace.hasDestructiveAction)
        XCTAssertEqual(replace.keyEquivalent, "\r")
        replace.performClick(nil)
        settle(window)
        XCTAssertNil(model.presetPendingReplacement)
        // The fixture's Preset has settings, so placing it opens its Slot.
        XCTAssertEqual(model.editingMenuIndex, 0)
        model.editingMenuIndex = nil
        XCTAssertNil(attachedSheet(in: window, waiting: false))

        for (open, clear) in [
            ({ model.installationResult = PluginInstallationResult(title: "Installed", message: "Ready") },
             { model.installationResult = nil }),
            ({ model.addEmptySlot(); _ = model.requestSlotDeletion(at: 1) }, model.cancelSlotDeletion),
            ({ _ = model.placePreset(pluginID: "com.spinnet.fixture", at: 0) }, model.cancelPresetReplacement)
        ] {
            open()
            XCTAssertNotNil(attachedSheet(in: window))
            clear()
            XCTAssertNil(attachedSheet(in: window, waiting: false))
        }
    }

    func testQuittingTakesDownAndRestoresAnAlert() throws {
        try requireAlertWindowServer()
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let result = PluginInstallationResult(title: "Installed", message: "Ready")
        controller.model.menuEditor.installationResult = result
        XCTAssertNotNil(attachedSheet(in: window))
        controller.prepareToQuit(relaunching: false)
        XCTAssertNil(attachedSheet(in: window, waiting: false))
        XCTAssertEqual(controller.model.menuEditor.installationResult, result)
        controller.cancelQuit()
        XCTAssertNotNil(attachedSheet(in: window))
    }

    /// The switch is on, so Return removes and keeps the data. Switched off,
    /// the button names the loss, turns red and no longer answers to Return.
    func testTheRemovalSheetNamesTheLossOnceDataIsNotKept() throws {
        let controller = try makeSettings()
        defer { controller.prepareToQuit(relaunching: false); controller.close() }
        let window = try XCTUnwrap(controller.window)
        let model = controller.model.menuEditor
        var removals: [Bool] = []
        model.removePlugin = { _, keep in removals.append(keep); return nil }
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
            settle(window)
            XCTAssertNil(model.pluginPendingRemoval)
        }
        XCTAssertEqual(removals, [true, false])
    }

    private func requireAlertWindowServer() throws {
        _ = NSApplication.shared
        // Ordering an NSAlert sheet without a screen traps inside AppKit.
        try XCTSkipIf(NSScreen.screens.isEmpty, "Native NSAlert sheets require a screen")
    }

    private func makeSettings() throws -> SettingsWindowController {
        _ = NSApplication.shared
        let defaults = try makeDefaults()
        let editor = try makeEditor()
        try editor.addEmptySlot()
        let controller = SettingsWindowController(editor: editor, defaults: defaults)
        controller.window?.orderFrontRegardless()
        return controller
    }

    private func makeDefaults() throws -> UserDefaults {
        let name = "settings-presentations.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func attachedSheet(in window: NSWindow, waiting: Bool = true, replacing previous: NSWindow? = nil) -> NSWindow? {
        // Offscreen AppKit windows have no window number. Their sheets
        // still have a parent and can receive the same dismissal events.
        // A dismissed alert's window keeps its parent until it is released.
        func sheet() -> NSWindow? {
            if let attached = window.attachedSheet, attached !== previous { return attached }
            return NSApp.windows.first { $0 !== previous && $0.sheetParent === window && $0.isVisible }
        }
        settle(window)
        // The first sheet after the window opens can take a few more run-loop
        // turns while the glass sidebar and buttons render for the first time.
        let deadline = Date().addingTimeInterval(1)
        while waiting, sheet() == nil, deadline > Date() { settle(window) }
        return sheet()
    }

    private func settle(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        window.contentView?.layoutSubtreeIfNeeded()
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
        settle(window)
    }

    private func keyEvent(_ characters: String, code: UInt16, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }
}
