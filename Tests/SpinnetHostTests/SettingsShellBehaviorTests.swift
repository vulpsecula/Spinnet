import AppKit
import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class SettingsShellBehaviorTests: XCTestCase {
    func testNavigationFocusAndKeyOrder() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentViewController as? SettingsRootViewController)
        let buttons = try XCTUnwrap(descendants(of: root.view).compactMap { $0 as? SettingsNavigationView }.first).buttons
        XCTAssertEqual(buttons.map(\.page), SettingsPage.allCases)
        XCTAssertTrue(window.initialFirstResponder === buttons[1])
        for (button, next) in zip(buttons, buttons.dropFirst()) {
            XCTAssertTrue(button.nextKeyView === next)
            XCTAssertTrue(button.canBecomeKeyView)
        }

        controller.present()
        XCTAssertTrue(window.firstResponder === buttons[1])
        buttons[0].performClick(nil)
        XCTAssertEqual(controller.currentPage, .general)
        XCTAssertTrue(window.firstResponder === buttons[0])

        controller.model.selectPage(.appearance)
        root.view.layoutSubtreeIfNeeded()
        XCTAssertTrue(window.firstResponder === buttons[2])
        controller.select(page: .about)
        XCTAssertTrue(window.firstResponder === buttons[4])

        window.makeFirstResponder(buttons[1])
        controller.present()
        XCTAssertTrue(window.firstResponder === buttons[4])
    }

    func testPagesHostOnTheStageAndShareEditorMode() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let root = try XCTUnwrap(controller.window?.contentView)
        let stage = try XCTUnwrap(root.hostEnvironment.settingsStageSpace)
        func hostedPage() throws -> NSView {
            root.layoutSubtreeIfNeeded()
            let hosted = try XCTUnwrap(stage.subviews.last)
            XCTAssertEqual(hosted.frame, stage.bounds)
            XCTAssertFalse(hosted.hasAmbiguousLayout)
            return hosted
        }

        let editor = try hostedPage()
        XCTAssertTrue(editor is SettingsEditorModeView)
        XCTAssertNotNil(findRadialMenu(in: editor))
        controller.select(page: .appearance)
        XCTAssertTrue(try hostedPage() === editor)
        XCTAssertFalse(root.hostEnvironment.settingsStage.soft)

        var previous = editor
        for page in [SettingsPage.general, .privacyAndPermissions, .about] {
            controller.select(page: page)
            let hosted = try hostedPage()
            XCTAssertFalse(hosted === previous)
            XCTAssertNil(previous.superview)
            XCTAssertTrue(root.hostEnvironment.settingsStage.soft)
            XCTAssertEqual(root.hostEnvironment.settingsStage.size, stage.bounds.size)
            previous = hosted
        }
        controller.select(page: .menu)
        XCTAssertFalse(try hostedPage() === editor)
        XCTAssertNotNil(findRadialMenu(in: root))
    }

    func testStagePagesPlaceTheSideColumnAndCardsAtBoardSize() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        window.setContentSize(NSSize(width: 1_280, height: 800))
        let root = try XCTUnwrap(window.contentView)
        for page in [SettingsPage.menu, .appearance] {
            controller.select(page: page)
            root.layoutSubtreeIfNeeded()
            let views = descendants(of: root)
            let editor = try XCTUnwrap(views.compactMap { $0 as? SettingsEditorModeView }.first)
            let stage = try XCTUnwrap(root.hostEnvironment.settingsStageSpace)
            let detail = try XCTUnwrap(stage.superview)
            XCTAssertTrue(editor.column.superview === detail)
            XCTAssertEqual(editor.column.frame.width, 392)
            XCTAssertEqual(detail.bounds.maxX - editor.column.frame.maxX, 20)
            XCTAssertEqual(editor.column.frame.minX - stage.frame.maxX, 16)
            XCTAssertEqual(stage.frame.minX, 10)
            XCTAssertEqual(stage.frame.minY, 10)
            let actions = try XCTUnwrap(views.compactMap { $0 as? SettingsStageActionsView }.first)
            let controls: [NSButton] = [actions.primary, actions.undo, actions.redo]
                + views.compactMap { $0 as? MenuAppSwitcherButton }
            for control in controls {
                XCTAssertEqual(window.contentView!.bounds.maxY - control.convert(control.bounds, to: nil).midY, 32)
                XCTAssertEqual(control.bounds.height, 28)
            }
            let heading = try XCTUnwrap(detail.subviews.compactMap { $0 as? HostLabel }.first)
            XCTAssertEqual(heading.text, page.title)
            let scroll = try XCTUnwrap(descendants(of: editor.column).compactMap { $0 as? NSScrollView }.first)
            XCTAssertEqual(detail.bounds.maxY - stage.frame.maxY, 10)
            if page == .menu {
                XCTAssertEqual(heading.frame, .zero)
                let library = try XCTUnwrap(views.compactMap { $0 as? PluginLibraryPanelView }.first)
                XCTAssertEqual(window.contentView!.bounds.maxY - library.searchRow.convert(library.searchRow.bounds, to: nil).maxY, 56)
                let card = try XCTUnwrap(views.compactMap { $0 as? PluginLibraryRowView }.first)
                XCTAssertEqual(card.frame.size, NSSize(width: 192, height: 96))
            } else {
                XCTAssertEqual(heading.frame.minY, 22)
                XCTAssertEqual(window.contentView!.bounds.maxY - scroll.convert(scroll.bounds, to: nil).maxY, 56)
                XCTAssertNotNil(views.first { $0 is AppearanceSettingsPanelView })
            }
        }
    }

    func testStageResetRequiresConfirmationAndKeepsHistory() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        controller.select(page: .appearance)
        let root = try XCTUnwrap(controller.window?.contentView)
        let model = controller.model
        model.appearance.theme = "Dark"
        root.layoutSubtreeIfNeeded()
        let actions = try XCTUnwrap(descendants(of: root).compactMap { $0 as? SettingsStageActionsView }.first)
        let presentations = SettingsPresentations(model: model, openURL: { _ in false }, openAccessibilitySettings: {})
        XCTAssertEqual(actions.primary.accessibilityLabel(), "Reset Appearance")
        actions.primary.performClick(nil)
        XCTAssertEqual(model.appearance.theme, "Dark")
        XCTAssertEqual(presentations.nextAlert?.title, "Reset Appearance?")
        presentations.performAlertAction("cancel-appearance-reset")
        XCTAssertEqual(model.appearance.theme, "Dark")
        XCTAssertNil(presentations.nextAlert)

        actions.primary.performClick(nil)
        presentations.performAlertAction("reset-appearance")
        XCTAssertEqual(model.appearance.configuration, .defaultConfiguration)
        root.layoutSubtreeIfNeeded()
        actions.undo.performClick(nil)
        XCTAssertEqual(model.appearance.theme, "Dark")
        root.layoutSubtreeIfNeeded()
        actions.redo.performClick(nil)
        XCTAssertEqual(model.appearance.configuration, .defaultConfiguration)
    }

    func testTextSizeUpdatesShellAndPageEnvironment() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        controller.select(page: .general)
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let title = try XCTUnwrap(descendants(of: root).compactMap { $0 as? HostLabel }.first { $0.text == "General" })
        let sidebar = try XCTUnwrap(descendants(of: root).compactMap { $0 as? HostLabel }.first { $0.text == "Spinnet" })
        let before = (title.frame.height, sidebar.frame.height)
        let stage = try XCTUnwrap(root.hostEnvironment.settingsStageSpace)
        let beforePage = accessibilityDump(of: stage)

        controller.model.appearance.textScale = 1.5
        root.layoutSubtreeIfNeeded()
        XCTAssertEqual(title.hostEnvironment.textScale, 1.5)
        XCTAssertGreaterThan(title.frame.height, before.0)
        XCTAssertGreaterThan(sidebar.frame.height, before.1)
        XCTAssertNotEqual(accessibilityDump(of: stage), beforePage)
    }

    func testTriggerStatusActionsAndAccessibility() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let root = try XCTUnwrap(controller.window?.contentView)
        let trigger = controller.model.trigger
        let privacy = controller.model.privacy
        let status = try XCTUnwrap(descendants(of: root).compactMap { $0 as? SettingsTriggerStatusBarView }.first)
        trigger.isEnabled = false
        root.layoutSubtreeIfNeeded()
        XCTAssertTrue(accessibilityDump(of: status).contains("Spinnet is off. Turn it on"))
        let button = try XCTUnwrap(descendants(of: status).compactMap { $0 as? NSButton }.first)
        button.performClick(nil)
        XCTAssertTrue(trigger.isEnabled)
        root.layoutSubtreeIfNeeded()

        func label() -> String {
            let state = SettingsTriggerStatusBar.state(enabled: true,
                accessibilityGranted: privacy.accessibilityPermissionGranted,
                hasMouseConflict: !trigger.mouseInputConflicts.isEmpty, usesAccessibility: true)
            return SettingsTriggerStatusBar.accessibilityLabel(state: state,
                mouse: MouseTriggerButton.displayName(for: trigger.mouseButton),
                shortcut: trigger.keyboardShortcut?.displayValue, fingers: trigger.trackpadTrigger.fingerCount)
        }
        XCTAssertEqual(button.accessibilityLabel(), label())
        trigger.trackpadTrigger = .threeFingers
        privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
        root.layoutSubtreeIfNeeded()
        XCTAssertEqual(button.accessibilityLabel(), label())

        button.performClick(nil)
        XCTAssertTrue(controller.model.isOpenMenuPanelOpen)
        button.performClick(nil)
        XCTAssertFalse(controller.model.isOpenMenuPanelOpen)
    }

    func testTriggerCardSizeAndSidebarInsets() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        window.setContentSize(NSSize(width: 1280, height: 800))
        let root = try XCTUnwrap(window.contentView)
        root.layoutSubtreeIfNeeded()

        XCTAssertEqual(root.bounds.size, NSSize(width: 1280, height: 800))
        let sidebar = try XCTUnwrap(descendants(of: root).compactMap { $0 as? SettingsNavigationView }.first)
        let card = sidebar.statusBar
        XCTAssertEqual(card.frame.size, NSSize(width: 200, height: 52))
        XCTAssertEqual(card.frame.minX, 10)
        XCTAssertEqual(sidebar.bounds.maxX - card.frame.maxX, 10)
        XCTAssertEqual(sidebar.bounds.maxY - card.frame.maxY, 10)

        let point = card.convert(NSPoint(x: 190, y: 40), to: sidebar)
        XCTAssertTrue(card.hitTest(point) is NSButton)
    }

    func testOpenMenuPanelCapturesOnlyTheOutsideClick() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        controller.select(page: .general)
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        let point = NSPoint(x: 720, y: 300)
        func hit() -> NSView? { root.hitTest(root.convert(point, to: root.superview)) }
        root.layoutSubtreeIfNeeded()
        let originalHit = try XCTUnwrap(hit())

        controller.model.isOpenMenuPanelOpen = true
        root.layoutSubtreeIfNeeded()
        let layer = try XCTUnwrap(root.subviews.compactMap { $0 as? SettingsOpenMenuPanelLayer }.first)
        XCTAssertTrue(hit() === layer)
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
        XCTAssertTrue(accessibilityDump(of: layer).contains("Menu Trigger"))
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: root.convert(point, to: nil),
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1))
        hit()?.mouseDown(with: click)
        XCTAssertFalse(controller.model.isOpenMenuPanelOpen)
        XCTAssertEqual(controller.currentPage, .general)
        XCTAssertTrue(hit() === originalHit)
        XCTAssertFalse(accessibilityDump(of: root).contains("Menu Trigger"))

        controller.model.isOpenMenuPanelOpen = true
        root.layoutSubtreeIfNeeded()
        controller.model.isOpenMenuPanelOpen = false
        root.layoutSubtreeIfNeeded()
        XCTAssertNil(root.subviews.first { $0 is SettingsOpenMenuPanelLayer })
    }

    func testEscapeClosesTheOpenMenuPanel() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        controller.present()
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        controller.model.isOpenMenuPanelOpen = true
        root.layoutSubtreeIfNeeded()
        let layer = try XCTUnwrap(root.subviews.compactMap { $0 as? SettingsOpenMenuPanelLayer }.first)
        let panel = try XCTUnwrap(descendants(of: layer).first { $0 is OpenMenuPanelView })
        XCTAssertTrue(window.makeFirstResponder(panel))
        window.sendEvent(try keyEvent("\u{1B}", code: 53, in: window))
        XCTAssertFalse(controller.model.isOpenMenuPanelOpen)
    }

    func testPermissionGuideBannerVisibilityAndActions() throws {
        var opened: URL?
        let controller = try makeSettingsController(openURL: { opened = $0; return true })
        defer { controller.close() }
        let model = controller.model
        let root = try XCTUnwrap(controller.window?.contentView)
        func banner() -> PermissionGuideBannerView? {
            root.layoutSubtreeIfNeeded()
            return root.subviews.compactMap { $0 as? PermissionGuideBannerView }.first
        }

        model.privacy.permissionGuidePresented = true
        let shown = try XCTUnwrap(banner())
        XCTAssertEqual(root.bounds.maxY - shown.frame.maxY, 16)
        XCTAssertEqual(root.bounds.maxX - shown.frame.maxX, 16)
        let buttons = shown.subviews.compactMap { $0 as? NSButton }
        try XCTUnwrap(buttons.first { $0.title == "Open Accessibility Settings" }).performClick(nil)
        XCTAssertEqual(opened?.absoluteString, "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

        model.openWelcomeGuide()
        XCTAssertNil(banner())
        XCTAssertTrue(model.privacy.permissionGuidePresented)
        model.welcomeGuide.skip()
        XCTAssertTrue(banner() === shown)
        try XCTUnwrap(buttons.first { $0.title == "Skip for now" }).performClick(nil)
        XCTAssertFalse(model.privacy.permissionGuidePresented)
        XCTAssertNil(banner())
    }

    func testQuittingRemovesTheShellAndRestoresModelState() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let root = try XCTUnwrap(controller.window?.contentView)
        controller.select(page: .about)
        controller.model.privacy.permissionGuidePresented = true
        controller.model.isOpenMenuPanelOpen = true
        root.layoutSubtreeIfNeeded()

        controller.prepareToQuit(relaunching: false)
        XCTAssertTrue(root.subviews.isEmpty)
        root.effectiveAppearance.performAsCurrentDrawingAppearance {
            XCTAssertEqual(root.layer?.backgroundColor, NSColor.windowBackgroundColor.cgColor)
        }
        controller.cancelQuit()
        root.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.currentPage, .about)
        // The sidebar sits in the native split view's sidebar item.
        XCTAssertTrue(root.subviews.contains { containsNavigation($0) })
        XCTAssertTrue(root.subviews.contains { $0 is SettingsOpenMenuPanelLayer })
        XCTAssertTrue(root.subviews.contains { $0 is PermissionGuideBannerView })
    }

    private func containsNavigation(_ view: NSView) -> Bool {
        view is SettingsNavigationView || view.subviews.contains { containsNavigation($0) }
    }

    private func makeSettingsController(openURL: @escaping (URL) -> Bool = { _ in false },
                                        slotCount: Int = 2) throws -> SettingsWindowController {
        _ = NSApplication.shared
        let name = "settings-shell.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let editor = try makeEditor()
        for _ in 1..<slotCount { try editor.addEmptySlot() }
        let controller = SettingsWindowController(editor: editor, defaults: defaults, openURL: openURL)
        controller.model.privacy.dismissPermissionGuide()
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        return controller
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap(descendants)
    }

    private func keyEvent(_ characters: String, code: UInt16, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }
}
