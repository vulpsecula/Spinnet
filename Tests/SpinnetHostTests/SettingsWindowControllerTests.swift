import SpinnetTestSupport
import AppKit
import Carbon
import SpinnetCore
import XCTest
@testable import SpinnetHost

final class SettingsWindowControllerTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        _ = NSApplication.shared
    }

    func testEachSettingsPageShowsItsOwnContent() throws {
        let controller = try makeController()
        defer { controller.close() }
        XCTAssertEqual(controller.model.page, .menu)
        let pages: [(page: SettingsPage, shows: [String])] = [
            (.menu, ["Library", "Undo Slot edit", "Slot 1"]),
            (.appearance, ["Alternate Actions", "Reset Appearance"]),
            (.privacyAndPermissions, ["System Permissions", "Open Accessibility Settings", "Collect what you copy"]),
            (.about, ["Source on GitHub", "Activation"]),
            (.general, ["Launch at Login", "Open Welcome Guide"])
        ]
        XCTAssertEqual(Set(pages.map(\.page)), Set(SettingsPage.allCases))
        for (page, expected) in pages {
            controller.select(page: page)
            XCTAssertEqual(controller.model.page, page)
            let shown = try shownTexts(in: controller)
            XCTAssertEqual(Set(expected).subtracting(shown), [], "\(page.rawValue) shows \(shown.sorted())")
            for other in pages where other.page != page {
                XCTAssertFalse(Set(other.shows).isSubset(of: shown), "\(page.rawValue) shows \(other.page.rawValue)'s content")
            }
        }
    }

    func testTheSettingsWindowIsMadeOnlyWhenItIsFirstNeeded() throws {
        let controller = SettingsWindowController(editor: try makeEditor())
        defer { controller.close() }
        controller.select(page: .about)
        controller.refreshMenuSlots()
        controller.prepareToQuit(relaunching: true)
        controller.cancelQuit()
        XCTAssertFalse(controller.isWindowLoaded)

        controller.present()
        XCTAssertTrue(controller.isWindowLoaded)
        XCTAssertTrue(controller.window?.isVisible == true)
        XCTAssertEqual(controller.currentPage, .about)
    }

    func testPrivacyPageLeavesPluginAccessToTheLibrary() throws {
        let store = PluginCapabilityGrantStore()
        let editor = try makeEditor(capabilities: [.readSelectedText, .writeClipboard])
        let controller = SettingsWindowController(editor: editor, capabilityGrantStore: store)
        defer { controller.close() }
        controller.select(page: .privacyAndPermissions)
        let names = try shownTexts(in: controller)
        XCTAssertFalse(names.contains("What Plugins Can Reach"))
        XCTAssertFalse(names.contains { $0.contains("Read Selected Text") })
        XCTAssertTrue(store.allConsents.isEmpty)

        controller.model.showPluginSettings(PluginID("com.spinnet.fixture"))
        XCTAssertEqual(controller.model.privacy.pluginAwaitingAgreement?.id, PluginID("com.spinnet.fixture"))
        XCTAssertNil(controller.model.privacy.pluginSettingsManifest)
    }

    func testAboutPageExposesApplicationIdentityAndLinksAtSettingsBoundary() throws {
        let controller = try makeController()
        defer { controller.close() }
        controller.select(page: .about)

        let names = try shownTexts(in: controller)
        for expectedName in [
            "Spinnet",
            "Version 1.0.0 (Build Development)",
            "A mouse-first macOS action environment centered on a radial Menu.",
            "Source on GitHub",
            "Licence and Credits",
            "GPL-3.0-only",
            "Built with Swift, AppKit and Sparkle.",
            "© 2026 Vulpsecula Software"
        ] {
            XCTAssertTrue(names.contains { $0.contains(expectedName) }, "Missing \(expectedName) in \(names.sorted())")
        }
    }

    func testSettingsWindowClosesWithCommandW() throws {
        let controller = try makeController()
        defer { controller.close() }
        controller.present()

        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(window.isVisible)
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "w",
            charactersIgnoringModifiers: "w",
            isARepeat: false,
            keyCode: 13
        ))

        XCTAssertTrue(window.performKeyEquivalent(with: event))
        XCTAssertFalse(window.isVisible)
    }

    func testStatusItemMenuOnlyOffersSettingsAndQuitWithAccessibleNames() {
        let statusItem = StatusItemController(openSettings: {}, quit: {})
        let menu = statusItem.makeMenu()

        XCTAssertEqual(
            menu.items.filter { !$0.isSeparatorItem }.map(\.title),
            ["Settings", "Quit Spinnet"]
        )
        XCTAssertEqual(menu.items.first(where: { $0.title == "Settings" })?.keyEquivalent, ",")
        XCTAssertEqual(menu.items.first(where: { $0.title == "Quit Spinnet" })?.keyEquivalent, "q")
        XCTAssertEqual(
            menu.items.first(where: { $0.title == "Settings" })?.accessibilityLabel(),
            "Settings"
        )
        XCTAssertEqual(
            menu.items.first(where: { $0.title == "Quit Spinnet" })?.accessibilityLabel(),
            "Quit Spinnet"
        )
    }

    func testRuntimeActionMenuListsPrimaryAndAlternateActions() throws {
        let primaryID = ActionID("primary")
        let alternateID = ActionID("alternate")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(
                primaryActionID: primaryID,
                alternateActionIDs: [alternateID]
            ),
            primaryAction: MenuActionPresentation(
                actionID: primaryID,
                title: "Open URL",
                availability: .available
            ),
            alternateActions: [MenuActionPresentation(
                actionID: alternateID,
                title: "Transform Text",
                availability: .available
            )]
        )
        let controller = MenuPresentationController(items: [.occupied(item)])

        let menu = try XCTUnwrap(controller.makeActionMenu(for: 0))

        XCTAssertEqual(
            menu.items.filter { !$0.isSeparatorItem }.map(\.title),
            ["Open URL", "Transform Text"]
        )
    }

    func testRuntimeAlternateActionWaitsUntilMenuTrackingReturns() throws {
        let primaryID = ActionID("primary")
        let alternateID = ActionID("alternate")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(
                primaryActionID: primaryID,
                alternateActionIDs: [alternateID]
            ),
            primaryAction: MenuActionPresentation(
                actionID: primaryID,
                title: "Primary",
                availability: .available
            ),
            alternateActions: [MenuActionPresentation(
                actionID: alternateID,
                title: "Capture",
                availability: .available
            )]
        )
        let controller = MenuPresentationController(items: [.occupied(item)])
        let invoked = expectation(description: "Alternate Action invoked")
        var invokedActionID: ActionID?
        controller.onActionMenuSelection = { actionID in
            invokedActionID = actionID
            invoked.fulfill()
        }
        let menu = try XCTUnwrap(controller.makeActionMenu(for: 0))

        menu.performActionForItem(at: 2)

        XCTAssertNil(invokedActionID)
        wait(for: [invoked], timeout: 1)
        XCTAssertEqual(invokedActionID, alternateID)
    }

    func testRuntimeActionMenuRefreshesStaleResourceAvailability() throws {
        let actionID = ActionID("resource-action")
        let configuration = try MenuItemConfiguration(primaryActionID: actionID)
        var resourceAvailable = true

        func makeSlots() -> [MenuSlotPresentation] {
            let availability: ActionAvailability = resourceAvailable
                ? .available
                : .unavailable(.resourceMissing)
            return [.occupied(MenuItemPresentation(
                configuration: configuration,
                primaryAction: MenuActionPresentation(
                    actionID: actionID,
                    title: "Open File",
                    availability: availability
                ),
                alternateActions: []
            ))]
        }

        let controller = MenuPresentationController(items: makeSlots())
        controller.onRefresh = { _ in makeSlots() }

        let availableMenu = try XCTUnwrap(controller.makeActionMenu(for: 0))
        XCTAssertTrue(try XCTUnwrap(availableMenu.items.first).isEnabled)

        resourceAvailable = false
        let unavailableMenu = try XCTUnwrap(controller.makeActionMenu(for: 0))
        XCTAssertFalse(try XCTUnwrap(unavailableMenu.items.first).isEnabled)
        XCTAssertTrue(unavailableMenu.items.first?.title.contains("Unavailable") == true)
    }

    func testAlternateActionsSettingKeepsItsSavedValue() throws {
        let suiteName = TestDefaults.suite("SpinnetHostTests.AlternateActions")
        let defaults = TestDefaults.open(suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current, defaults: defaults)
        model.trigger.alternateActionMode = .alternateRing
        let reopened = SettingsWindowModel(editor: try makeEditor(), metadata: .current, defaults: defaults)
        XCTAssertEqual(reopened.trigger.alternateActionMode, .alternateRing)
    }

    func testSettingsAppearanceUpdatesTheRuntimeMenu() throws {
        let editor = try makeEditor()
        let suiteName = TestDefaults.suite("SpinnetHostTests.RuntimeAppearance")
        let defaults = TestDefaults.open(suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: defaults)
        let items = MenuPresentationFactory.makeSlots(configuration: editor.configuration,
                                                      plugins: editor.installedPlugins)
        let runtimeMenu = MenuPresentationController(items: items)
        model.appearance.onChange = runtimeMenu.applyAppearance

        model.appearance.theme = "Dark"
        model.appearance.menuSize = "Large"
        model.appearance.font = testMenuFontFamily
        model.appearance.fontWeight = "Bold"

        XCTAssertEqual(runtimeMenu.presentationSnapshot.theme, "Dark")
        XCTAssertEqual(runtimeMenu.presentationSnapshot.menuSize, "Large")
        XCTAssertEqual(runtimeMenu.presentationSnapshot.font, testMenuFontFamily)
        XCTAssertEqual(runtimeMenu.presentationSnapshot.fontWeight, "Bold")
        XCTAssertGreaterThan(runtimeMenu.presentationSnapshot.outerRadius, 142)
    }

    func testAppearanceUndoRedoAndClipboardPrivacyStatePersistAtTheSettingsSeam() throws {
        let suiteName = TestDefaults.suite("SpinnetHostTests.SettingsState")
        let defaults = TestDefaults.open(suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = SettingsWindowModel(
            editor: try makeEditor(),
            metadata: .current,
            defaults: defaults,
            accessibilityPermissionCheck: { false },
            mouseInputConflictCheck: { _ in [] }
        )

        model.appearance.theme = "Dark"
        model.appearance.menuSize = "Large"
        model.appearance.font = testMenuFontFamily
        model.appearance.fontWeight = "Bold"
        XCTAssertTrue(model.appearance.canUndo)
        model.appearance.undo()
        model.appearance.undo()
        model.appearance.undo()
        model.appearance.undo()
        XCTAssertEqual(model.appearance.configuration, MenuAppearanceConfiguration())
        XCTAssertTrue(model.appearance.canRedo)
        model.appearance.redo()
        model.appearance.redo()
        model.appearance.redo()
        model.appearance.redo()
        XCTAssertEqual(model.appearance.configuration.theme, "Dark")
        XCTAssertEqual(model.appearance.configuration.menuSize, "Large")
        XCTAssertEqual(model.appearance.configuration.font, testMenuFontFamily)
        XCTAssertEqual(model.appearance.configuration.fontWeight, "Bold")

        model.clipboardHistory.collectionEnabled = true
        model.clipboardHistory.retention = .oneWeek
        XCTAssertTrue(defaults.bool(forKey: "privacy.clipboard-collection-enabled"))
        XCTAssertEqual(defaults.string(forKey: "privacy.clipboard-retention"), "1 week")

        let restored = SettingsWindowModel(
            editor: try makeEditor(),
            metadata: .current,
            defaults: defaults,
            accessibilityPermissionCheck: { true },
            mouseInputConflictCheck: { _ in [] }
        )
        XCTAssertTrue(restored.clipboardHistory.collectionEnabled)
        XCTAssertEqual(restored.clipboardHistory.retention, .oneWeek)
    }

    func testResetAppearanceIsOneUndoableChange() throws {
        let suiteName = TestDefaults.suite("SpinnetHostTests.AppearanceReset")
        let defaults = TestDefaults.open(suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = SettingsWindowModel(
            editor: try makeEditor(),
            metadata: .current,
            defaults: defaults,
            accessibilityPermissionCheck: { true },
            mouseInputConflictCheck: { _ in [] }
        )

        model.appearance.theme = "Dark"
        model.appearance.menuSize = "Large"
        model.appearance.font = testMenuFontFamily
        model.appearance.fontWeight = "Bold"
        let customized = model.appearance.configuration

        model.appearance.reset()

        XCTAssertEqual(model.appearance.configuration, MenuAppearanceConfiguration())
        XCTAssertEqual(defaults.string(forKey: "appearance.theme"), "System")
        XCTAssertNil(defaults.string(forKey: "appearance.accent"), "The retired Accent Colour value is removed")
        XCTAssertEqual(defaults.string(forKey: "appearance.menu-size"), "Medium")
        XCTAssertEqual(defaults.string(forKey: "appearance.font"), "System")
        XCTAssertEqual(defaults.string(forKey: "appearance.font-weight"), "Semibold")

        model.appearance.undo()

        XCTAssertEqual(model.appearance.configuration, customized)
        XCTAssertTrue(model.appearance.canRedo)

        model.appearance.redo()
        XCTAssertEqual(model.appearance.configuration, MenuAppearanceConfiguration())
    }

    func testEverySettingsPageRendersAtTheWindowBoundary() throws {
        let defaults = UserDefaults.standard
        let appearanceKeys = [
            "appearance.theme",
            "appearance.menu-size",
            "appearance.font",
            "appearance.font-weight"
        ]
        let originalAppearance = Dictionary(uniqueKeysWithValues: appearanceKeys.map { ($0, defaults.object(forKey: $0)) })
        if let theme = ProcessInfo.processInfo.environment["SPINNET_UI_THEME"] {
            defaults.set(theme, forKey: "appearance.theme")
        }
        if let menuSize = ProcessInfo.processInfo.environment["SPINNET_UI_MENU_SIZE"] {
            defaults.set(menuSize, forKey: "appearance.menu-size")
        }
        if let font = ProcessInfo.processInfo.environment["SPINNET_UI_FONT"] {
            defaults.set(font, forKey: "appearance.font")
        }
        if let fontWeight = ProcessInfo.processInfo.environment["SPINNET_UI_FONT_WEIGHT"] {
            defaults.set(fontWeight, forKey: "appearance.font-weight")
        }
        defer {
            for key in appearanceKeys {
                if let value = originalAppearance[key] ?? nil {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }

        let launchLocale = HostLocalization.locale
        defer { HostLocalization.locale = launchLocale }
        if let language = ProcessInfo.processInfo.environment["SPINNET_UI_LANGUAGE"] {
            HostLocalization.locale = Locale(identifier: language)
        }
        let emptySlotCount = Int(
            ProcessInfo.processInfo.environment["SPINNET_UI_EMPTY_SLOTS"] ?? "0"
        ) ?? 0
        let controller = try makeController(emptySlotCount: emptySlotCount)
        guard let contentView = controller.window?.contentView else {
            return XCTFail("Settings window has no content view")
        }
        let artifactDirectory = ProcessInfo.processInfo.environment["SPINNET_UI_ARTIFACT_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let artifactDirectory {
            try FileManager.default.createDirectory(
                at: artifactDirectory,
                withIntermediateDirectories: true
            )
        }

        for page in SettingsPage.allCases {
            controller.select(page: page)
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            contentView.layoutSubtreeIfNeeded()
            let image = try render(contentView)
            let backingBounds = contentView.convertToBacking(contentView.bounds)
            XCTAssertEqual(image.pixelsWide, Int(backingBounds.width))
            XCTAssertEqual(image.pixelsHigh, Int(backingBounds.height))

            if let artifactDirectory,
               let data = image.representation(using: .png, properties: [:]) {
                try data.write(to: artifactDirectory.appendingPathComponent("settings-\(page.rawValue).png"))
            }
        }
    }

    func testAppearanceChangesPersistImmediatelyWithoutASaveButton() throws {
        let suiteName = TestDefaults.suite("SpinnetHostTests.Appearance")
        let defaults = TestDefaults.open(suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let editor = try makeEditor()
        let model = SettingsWindowModel(
            editor: editor,
            metadata: .current,
            defaults: defaults
        )
        var appliedAppearance: MenuAppearanceConfiguration?
        model.appearance.onChange = { appliedAppearance = $0 }

        model.appearance.theme = "Dark"
        model.appearance.menuSize = "Large"
        model.appearance.font = testMenuFontFamily
        model.appearance.fontWeight = "Bold"

        XCTAssertEqual(appliedAppearance?.theme, "Dark")
        XCTAssertEqual(appliedAppearance?.menuSize, "Large")
        XCTAssertEqual(appliedAppearance?.font, testMenuFontFamily)
        XCTAssertEqual(appliedAppearance?.fontWeight, "Bold")
        XCTAssertEqual(defaults.string(forKey: "appearance.theme"), "Dark")
        XCTAssertEqual(defaults.string(forKey: "appearance.menu-size"), "Large")
        XCTAssertEqual(defaults.string(forKey: "appearance.font"), testMenuFontFamily)
        XCTAssertEqual(defaults.string(forKey: "appearance.font-weight"), "Bold")

        let restored = SettingsWindowModel(
            editor: editor,
            metadata: .current,
            defaults: defaults
        )
        XCTAssertEqual(restored.appearance.theme, "Dark")
        XCTAssertEqual(restored.appearance.menuSize, "Large")
        XCTAssertEqual(restored.appearance.font, testMenuFontFamily)
        XCTAssertEqual(restored.appearance.fontWeight, "Bold")
    }

    func testRuntimeMenuCommitsTheHoveredItemForAReleaseGesture() throws {
        let actionID = ActionID("gesture-action")
        let item = MenuItemPresentation(
            configuration: try MenuItemConfiguration(primaryActionID: actionID),
            primaryAction: MenuActionPresentation(
                actionID: actionID,
                title: "Gesture Action",
                availability: .available
            ),
            alternateActions: []
        )
        let view = RadialMenuView(items: [item])
        var selectedIndex: Int?
        view.onPrimarySelection = { selectedIndex = $0 }

        view.updateRuntimeSelection(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY + 90))
        view.commitRuntimeSelection()

        XCTAssertEqual(selectedIndex, 0)
    }

    func testTurningCollectionOnFromItsWindowAsksTheFirstTimeOnly() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suiteName = TestDefaults.suite("SpinnetHostTests.TurnOn")
        let defaults = TestDefaults.open(suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName); try? FileManager.default.removeItem(at: directory) }
        let store = try ClipboardHistoryStore(fileURL: directory.appendingPathComponent("history.json"))
        let controller = SettingsWindowController(editor: try makeEditor(), defaults: defaults, clipboardHistoryStore: store)
        defer { controller.close() }

        controller.turnOnClipboardCollection()
        XCTAssertTrue(controller.model.clipboardHistory.asksBeforeCollecting)
        XCTAssertEqual(controller.currentPage, .privacyAndPermissions)
        XCTAssertTrue(controller.window?.isVisible == true)
        XCTAssertFalse(store.settings.enabled)
        controller.model.clipboardHistory.confirmCollecting()
        XCTAssertTrue(controller.model.clipboardHistory.collectionEnabled)

        controller.model.clipboardHistory.setCollecting(false)
        controller.close()
        controller.turnOnClipboardCollection()
        XCTAssertFalse(controller.model.clipboardHistory.asksBeforeCollecting)
        XCTAssertTrue(controller.model.clipboardHistory.collectionEnabled)
        XCTAssertFalse(controller.window?.isVisible == true)
    }

    func testAllEmptyRuntimeMenuOpensAndEmptySlotActivationOnlyGivesFeedback() throws {
        let runtimeMenu = MenuPresentationController(items: [.empty, .empty, .empty])
        var emptySlotIndex: Int?
        var actionCount = 0
        runtimeMenu.onEmptySlotActivated = { emptySlotIndex = $0 }
        runtimeMenu.onPrimaryAction = { _ in actionCount += 1 }
        let visibleFrame = try XCTUnwrap(NSScreen.main).visibleFrame
        let pointer = CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)

        runtimeMenu.open(at: pointer)
        XCTAssertTrue(runtimeMenu.isOpen)

        runtimeMenu.activateSlot(at: 1)

        XCTAssertFalse(runtimeMenu.isOpen)
        XCTAssertEqual(emptySlotIndex, 1)
        XCTAssertEqual(actionCount, 0)
    }

    func testSettingsSlotEditSurvivesRestartAndKeepsRuntimeAngularOutput() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpinnetRuntimeWorkflow-\(UUID().uuidString)")
        let store = HostConfigurationStore(
            fileURL: directory.appendingPathComponent("configuration.json")
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = SettingsWindowModel(editor: try makeEditor(), metadata: .current)
        model.menuEditor.onConfigurationChanged = { try? store.save($0) }

        model.menuEditor.addEmptySlot()

        let restartedConfiguration = try XCTUnwrap(store.load())
        let runtimeSlots = MenuPresentationFactory.makeSlots(
            configuration: restartedConfiguration,
            plugins: model.editor.installedPlugins
        )
        let runtimeMenu = MenuPresentationController(items: runtimeSlots)
        var invokedActionID: ActionID?
        var emptySlotIndex: Int?
        runtimeMenu.onPrimaryAction = { invokedActionID = $0 }
        runtimeMenu.onEmptySlotActivated = { emptySlotIndex = $0 }
        let visibleFrame = try XCTUnwrap(NSScreen.main).visibleFrame
        let pointer = CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)
        let layout = MenuAppearanceConfiguration().layout(slotCount: runtimeSlots.count)

        runtimeMenu.open(at: pointer)
        runtimeMenu.finishGesture(at: layout.itemCenter(index: 0, center: pointer))
        XCTAssertEqual(invokedActionID, ActionID("open-url"))

        runtimeMenu.open(at: pointer)
        runtimeMenu.finishGesture(at: layout.itemCenter(index: 1, center: pointer))
        XCTAssertEqual(emptySlotIndex, 1)
        XCTAssertEqual(invokedActionID, ActionID("open-url"))
        XCTAssertFalse(runtimeMenu.isOpen)
    }

    func testNewHostFeedbackReplacesThePreviousDismissalTimer() throws {
        var timers: [() -> Void] = []
        let presenter = HostFeedbackPresenter(displayDuration: 0.05, schedule: { delay, dismiss in
            XCTAssertEqual(delay, 0.05)
            timers.append(dismiss)
        })
        presenter.showMessage("First")
        let first = try XCTUnwrap(timers.first)
        presenter.showMessage("Second")
        XCTAssertEqual(timers.count, 2)

        first()
        XCTAssertTrue(presenter.presentationSnapshot.isVisible)
        XCTAssertEqual(presenter.presentationSnapshot.message, "Second")

        try XCTUnwrap(timers.last)()
        XCTAssertFalse(presenter.presentationSnapshot.isVisible)
    }

    func testHostFeedbackDismissesAfterItsDisplayDuration() {
        let presenter = HostFeedbackPresenter(displayDuration: 0.05)
        let dismissed = expectation(description: "Feedback dismissed")
        presenter.onDismiss = { dismissed.fulfill() }
        let start = DispatchTime.now()
        presenter.showMessage("First")
        XCTAssertTrue(presenter.presentationSnapshot.isVisible)
        wait(for: [dismissed], timeout: 1)
        XCTAssertGreaterThanOrEqual(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds, 50_000_000)
        XCTAssertFalse(presenter.presentationSnapshot.isVisible)
    }

    func testAccessibilityPromptIsRequestedOnlyOnceWhileSystemTrustIsReadLive() {
        var isTrusted = false
        var requestCount = 0
        let permission = AccessibilityPermissionController(
            isTrusted: { isTrusted },
            request: { requestCount += 1 }
        )

        permission.requestOnceIfNeeded()
        permission.requestOnceIfNeeded()

        XCTAssertEqual(requestCount, 1)
        XCTAssertFalse(permission.isAuthorized)

        isTrusted = true

        XCTAssertTrue(permission.isAuthorized)
        permission.requestOnceIfNeeded()
        XCTAssertEqual(requestCount, 1)
    }

    func testPrivacySettingsRefreshesAccessibilityFromTheSystemSourceOfTruth() throws {
        var isTrusted = false
        let model = SettingsWindowModel(
            editor: try makeEditor(),
            metadata: .current,
            accessibilityPermissionCheck: { isTrusted }
        )
        XCTAssertFalse(model.privacy.accessibilityPermissionGranted)

        isTrusted = true
        model.privacy.refreshSystemPermissionStatus()

        XCTAssertTrue(model.privacy.accessibilityPermissionGranted)
    }

}
