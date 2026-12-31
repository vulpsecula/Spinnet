import SpinnetTestSupport
import AppKit
import AVFoundation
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

    func testTabReachesTheControlsOfEveryPage() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentViewController as? SettingsRootViewController)
        XCTAssertTrue(window.autorecalculatesKeyViewLoop)
        controller.present()
        for page in SettingsPage.allCases {
            controller.select(page: page)
            root.view.layoutSubtreeIfNeeded()
            window.recalculateKeyViewLoop()
            var stops: [NSView] = []
            var next: NSView? = root.selectedNavigationButton
            while let view = next, !stops.contains(view) {
                stops.append(view)
                next = view.nextKeyView
            }
            let missing = descendants(of: root.view).filter {
                ($0 is HostFeedbackButton || $0 is GlassStateSwitch) && !$0.isHiddenOrHasHiddenAncestor && !stops.contains($0)
            }
            XCTAssertEqual(missing.map { "\(type(of: $0))" }, [], "\(page)")
            let sidebar = stops.indices.filter { stops[$0] is SettingsNavigationButton }
            XCTAssertEqual(sidebar.count, SettingsPage.allCases.count, "\(page)")
        }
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

    func testResizingTheMenuKeepsTheWallpaperFrameOnScreen() throws {
        try XCTSkipIf(FlowingStageLayerView.isStill, "Motion is disabled")
        let controller = try makeSettingsController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        let wallpaper = try XCTUnwrap(descendants(of: root).compactMap { $0 as? SettingsStageView }.first)
        let flow = try XCTUnwrap(wallpaper.subviews.compactMap { $0 as? FlowingStageLayerView }.first)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: appearance)
            root.layoutSubtreeIfNeeded()
            let original = try videoLayer(in: flow)
            let player = try XCTUnwrap(original.player)
            XCTAssertTrue(player === StageVideo.shared(dark: appearance == .darkAqua).player)
            for size in [CGSize(width: 1137, height: 810), CGSize(width: 1302, height: 718)] {
                let previous = wallpaper.bounds.size
                window.setContentSize(size)
                root.layoutSubtreeIfNeeded()
                XCTAssertNotEqual(wallpaper.bounds.size, previous)
                let video = try videoLayer(in: flow)
                XCTAssertTrue(video === original, "Replacing the layer discards the displayed frame")
                XCTAssertTrue(video.player === player)
                XCTAssertEqual(video.superlayer?.frame, wallpaper.bounds)
                XCTAssertEqual(video.frame, StageVideo.frame(in: wallpaper.bounds.size, picture: StageVideo.pictureSize))
            }
        }
    }

    func testStageGlassUpdatesItsFiltersWithoutDroppingTheVideo() throws {
        try XCTSkipIf(FlowingStageLayerView.isStill, "Motion is disabled")
        let flow = FlowingStageLayerView(frame: NSRect(x: 0, y: 0, width: 540, height: 680))
        flow.stage = .init(size: flow.bounds.size, dark: false, blur: 24, saturation: 1.7)
        let video = try videoLayer(in: flow)
        let content = try XCTUnwrap(video.superlayer)
        XCTAssertEqual(content.filters?.count, 2)
        flow.stage?.blur = 0
        XCTAssertEqual(content.filters?.count, 1)
        flow.stage?.saturation = 1
        XCTAssertTrue(content.filters?.isEmpty ?? true)
        XCTAssertTrue(try videoLayer(in: flow) === video)
        flow.stage = nil
        XCTAssertNil(video.superlayer)
    }

    private func videoLayer(in flow: FlowingStageLayerView) throws -> AVPlayerLayer {
        let layers = flow.layer?.sublayers?.flatMap { $0.sublayers ?? [] }
        return try XCTUnwrap(layers?.compactMap { $0 as? AVPlayerLayer }.first)
    }

    func testResizingTheStageKeepsItsSizeLiveWithoutRefreshingUnrelatedReaders() throws {
        final class Reader: HostView {
            var changes = 0
            override func hostEnvironmentDidChange() { changes += 1 }
        }
        let controller = try makeSettingsController()
        defer { controller.close() }
        let window = try XCTUnwrap(controller.window)
        let root = try XCTUnwrap(window.contentView)
        let stage = try XCTUnwrap(root.hostEnvironment.settingsStageSpace)
        let reader = Reader()
        root.addSubview(reader)
        root.layoutSubtreeIfNeeded()
        let initialChanges = reader.changes
        let initialSize = stage.bounds.size
        window.setContentSize(NSSize(width: root.bounds.width + 60, height: root.bounds.height + 40))
        root.layoutSubtreeIfNeeded()
        XCTAssertNotEqual(stage.bounds.size, initialSize)
        XCTAssertEqual(reader.hostEnvironment.settingsStage.size, stage.bounds.size)
        XCTAssertEqual(reader.changes, initialChanges)
        controller.select(page: .general)
        XCTAssertTrue(reader.hostEnvironment.settingsStage.soft)
        XCTAssertGreaterThan(reader.changes, initialChanges)
    }

    func testAnEditorOffTheStageDoesNotRebuildTheLibraryOrTakeARequestForTheNewEditor() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let root = try XCTUnwrap(controller.window?.contentView)
        let stage = try XCTUnwrap(root.hostEnvironment.settingsStageSpace)
        let old = try XCTUnwrap(stage.subviews.last as? SettingsEditorModeView)
        let library = try XCTUnwrap(old.column.subviews.first as? PluginLibraryPanelView)
        controller.select(page: .general)
        XCTAssertNil(old.superview)
        old.layoutSubtreeIfNeeded()

        let plugin = try XCTUnwrap(controller.model.menuEditor.libraryPresets(matching: "").first?.pluginID)
        controller.model.showPluginDetails(plugin)
        old.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.model.requestedPluginDetails, plugin)
        XCTAssertFalse(old.column.subviews.contains { $0 is PluginLibraryPanelView && $0 !== library })

        root.layoutSubtreeIfNeeded()
        XCTAssertFalse(stage.subviews.last === old)
        XCTAssertNil(controller.model.requestedPluginDetails)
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

    func testStageResetActsAtOnceAndKeepsHistory() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        controller.select(page: .appearance)
        let root = try XCTUnwrap(controller.window?.contentView)
        let model = controller.model
        model.appearance.theme = "Dark"
        root.layoutSubtreeIfNeeded()
        let actions = try XCTUnwrap(descendants(of: root).compactMap { $0 as? SettingsStageActionsView }.first)
        XCTAssertEqual(actions.primary.accessibilityLabel(), "Reset Appearance")
        actions.primary.performClick(nil)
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
        privacy.refreshSystemPermissionStatus()
        root.layoutSubtreeIfNeeded()
        XCTAssertEqual(button.accessibilityLabel(), label())

        button.performClick(nil)
        XCTAssertTrue(controller.model.isOpenMenuPanelOpen)
        button.performClick(nil)
        XCTAssertFalse(controller.model.isOpenMenuPanelOpen)
    }

    func testTurningOnFromTheCardPlaysOnceAndEndsAsOpenMenu() throws {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        let systemReducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for reduceMotion in [false, true] {
            let arguments = original.merging([HostStyle.reduceMotionDefaultsKey: reduceMotion]) { $1 }
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            let controller = try makeSettingsController()
            defer { controller.close() }
            let root = try XCTUnwrap(controller.window?.contentView)
            let card = try XCTUnwrap(descendants(of: root).compactMap { $0 as? SettingsTriggerStatusBarView }.first)
            let trigger = controller.model.trigger
            func shows(_ text: String) -> Bool {
                descendants(of: card).contains { ($0 as? HostLabel)?.text == text && !$0.isHiddenOrHasHiddenAncestor }
            }
            trigger.isEnabled = false
            root.layoutSubtreeIfNeeded()
            XCTAssertTrue(shows("Spinnet"))
            XCTAssertFalse(shows("Open Menu"))

            let button = try XCTUnwrap(descendants(of: card).compactMap { $0 as? NSButton }.first)
            button.performClick(nil)
            root.layoutSubtreeIfNeeded()
            XCTAssertEqual(card.isTurningOn, !systemReducesMotion && !reduceMotion)
            XCTAssertTrue(trigger.isEnabled, "Spinnet is on at once, not after the motion")
            let limit = Date().addingTimeInterval(6)
            while card.isTurningOn, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            XCTAssertFalse(card.isTurningOn)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            XCTAssertEqual(button.layer?.backgroundColor?.alpha, 0, "The pressed tint goes with the click")
            XCTAssertTrue(shows("Open Menu"))
            XCTAssertFalse(shows("Spinnet"))

            trigger.isEnabled = false
            root.layoutSubtreeIfNeeded()
            trigger.isEnabled = true
            root.layoutSubtreeIfNeeded()
            XCTAssertFalse(card.isTurningOn, "Turned on elsewhere, the card just changes")
        }
    }

    func testTurnOnMomentsStartAndEndAtRest() {
        for moment in [SettingsTurnOnMoment.start, .end] {
            XCTAssertEqual(moment.cardScale(from: 1), 1)
            XCTAssertEqual(moment.markScale, 1, accuracy: 0.0001)
            XCTAssertEqual(moment.dotScale, 1, accuracy: 0.0001)
            XCTAssertTrue((moment.rings + [moment.burst, moment.dotPulse]).allSatisfy { $0 == 0 || $0 == 1 })
        }
        XCTAssertEqual(SettingsTurnOnMoment.start.flood, 0)
        XCTAssertEqual(SettingsTurnOnMoment.end.reveal, 1)
        XCTAssertEqual(SettingsTurnOnMoment(time: 0.42).flood, 1, "The accent covers the card before Open Menu replaces the button")
        XCTAssertEqual(SettingsTurnOnMoment(time: 0.42).reveal, 0)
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

    func testQuittingRemovesTheShellAndRestoresModelState() throws {
        let controller = try makeSettingsController()
        defer { controller.close() }
        let root = try XCTUnwrap(controller.window?.contentView)
        controller.select(page: .about)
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
        XCTAssertTrue(root.subviews.contains { containsNavigation($0) })
        XCTAssertTrue(root.subviews.contains { $0 is SettingsOpenMenuPanelLayer })
    }

    private func containsNavigation(_ view: NSView) -> Bool {
        view is SettingsNavigationView || view.subviews.contains { containsNavigation($0) }
    }

    private func makeSettingsController(openURL: @escaping (URL) -> Bool = { _ in false },
                                        slotCount: Int = 2) throws -> SettingsWindowController {
        _ = NSApplication.shared
        let name = TestDefaults.suite("settings-shell")
        let defaults = TestDefaults.open(name)
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let editor = try makeEditor()
        for _ in 1..<slotCount { try editor.insertSlot(.empty, at: editor.configuration.menu.slots.count) }
        let controller = SettingsWindowController(editor: editor, defaults: defaults, openURL: openURL)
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
