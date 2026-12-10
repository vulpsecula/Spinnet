import AppKit
import SwiftUI
import XCTest
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class WelcomeGuideSheetBehaviorTests: XCTestCase {
    func testFactoryCreatesNativeAppKitSheetWithNoHostingViewsAcrossSteps() throws {
        let model = try makeSettingsWindowModel()
        model.openWelcomeGuide()
        let controller = makeWelcomeGuideSettingsSheet(
            model: model, openURL: { _ in true }, openAccessibilitySettings: {}
        )
        XCTAssertTrue(controller is WelcomeGuideSheetViewController)

        let window = mount(controller)
        defer { window.close() }

        for step in WelcomeGuideStep.allCases {
            while model.welcomeGuide.step != step { model.welcomeGuide.next() }
            controller.view.layoutSubtreeIfNeeded()
            let all = descendants(controller.view)
            XCTAssertFalse(all.contains { String(describing: type(of: $0)).contains("NSHosting") },
                           "Unexpected hosting view on step \(step)")
            XCTAssertTrue(all.allSatisfy { !$0.hasAmbiguousLayout },
                          "Ambiguous layout on step \(step)")
        }
    }

    func testNavigationControlsReturnKeyAndCompletionEnablement() throws {
        let fixture = try BehaviorFixture()
        var continues = 0
        var completed = 0
        fixture.guide.onComplete = { completed += 1 }
        let controller = fixture.makeController(continueGuide: {
            continues += 1
            fixture.guide.next()
        })
        let window = mount(controller)
        defer { window.close() }

        // Step 1: Welcome — Skip and Continue (default), no Back.
        XCTAssertNil(optionalButton("Back", in: controller.view))
        let continueButton = try button("Continue", in: controller.view)
        XCTAssertEqual(continueButton.keyEquivalent, "\r")

        // Return invokes the default button (Continue).
        XCTAssertTrue(window.performKeyEquivalent(with: try key("\r", code: 36, window: window)))
        XCTAssertEqual(continues, 1)
        XCTAssertEqual(fixture.guide.step, .systemPermissions)
        settle(controller.view)

        // Back is visible on step 2 and steps back to Welcome.
        try button("Back", in: controller.view).performClick(nil)
        XCTAssertEqual(fixture.guide.step, .welcome)
        settle(controller.view)

        // Advance to Official Plugins — Continue uses officialPlugins.continueTitle.
        while fixture.guide.step != .officialPlugins { fixture.guide.next() }
        settle(controller.view)
        let installContinue = try button(fixture.officialPlugins.continueTitle, in: controller.view)
        XCTAssertEqual(installContinue.keyEquivalent, "\r")
        installContinue.performClick(nil)
        XCTAssertEqual(continues, 2)
        XCTAssertEqual(fixture.guide.step, .finish)
        settle(controller.view)

        // Finish step — no Skip; Open Menu Editor disabled while installs are under way.
        XCTAssertNil(optionalButton("Skip Welcome Guide", in: controller.view))
        fixture.installsUnderWay = true
        fixture.guide.menuStart = .empty // trigger model update
        settle(controller.view)
        let openEditor = try button("Open Menu Editor", in: controller.view)
        XCTAssertEqual(openEditor.keyEquivalent, "\r")
        XCTAssertFalse(openEditor.isEnabled)
        openEditor.performClick(nil)
        XCTAssertEqual(completed, 0)

        // Once installs finish, Open Menu Editor enables and Return completes the guide.
        fixture.installsUnderWay = false
        fixture.guide.menuStart = .starterMenu
        settle(controller.view)
        XCTAssertTrue(openEditor.isEnabled)
        XCTAssertTrue(window.performKeyEquivalent(with: try key("\r", code: 36, window: window)))
        XCTAssertEqual(completed, 1)
        XCTAssertFalse(fixture.guide.isPresented)

        // Skip closes the guide from an earlier step.
        fixture.guide.open()
        settle(controller.view)
        try button("Skip Welcome Guide", in: controller.view).performClick(nil)
        XCTAssertFalse(fixture.guide.isPresented)
    }

    func testPermissionActionsRestartLinkCheckboxesRetryAndStarterMenuOptions() throws {
        var openedURLs: [URL] = []
        var accessibilityRequests = 0
        var screenRequests = 0
        var restarts = 0

        let fixture = try BehaviorFixture(
            accessibilityPermissionRequest: { accessibilityRequests += 1 },
            screenRecordingPermissionRequest: { screenRequests += 1; return false }
        )
        fixture.privacy.canRelaunch = true
        fixture.privacy.relaunch = { restarts += 1 }
        let controller = fixture.makeController(openURL: { openedURLs.append($0); return true })
        let window = mount(controller)
        defer { window.close() }

        // Step 2: System Permissions.
        fixture.advance(to: .systemPermissions)
        settle(controller.view)

        try button(spoken: "Open Accessibility Settings", in: controller.view).performClick(nil)
        XCTAssertEqual(accessibilityRequests, 1)
        // Second click opens System Settings URL directly.
        try button(spoken: "Open Accessibility Settings", in: controller.view).performClick(nil)
        XCTAssertEqual(openedURLs.count, 1)

        try button(spoken: "Enable Screen Recording", in: controller.view).performClick(nil)
        XCTAssertEqual(screenRequests, 1)
        settle(controller.view)
        XCTAssertTrue(fixture.privacy.offersRestart(for: .screenRecording))
        let restartLink = try button(spoken: "Restart Spinnet to finish enabling Screen Recording", in: controller.view)
        restartLink.performClick(nil)
        XCTAssertEqual(restarts, 1)

        // Step 4: Install Plugins — checkboxes and Retry.
        let first = OfficialPlugin.all[0]
        let second = OfficialPlugin.all[1]
        var retried: [PluginID] = []
        fixture.officialPlugins.runInBackground = { $0() }
        fixture.officialPlugins.deliver = { $0() }
        fixture.officialPlugins.lookUpRelease = { plugin in
            retried.append(plugin.id)
            return PluginReleaseLookup(offer: nil, refusals: [])
        }
        fixture.officialPlugins.retry(second.id)
        retried.removeAll()
        fixture.advance(to: .officialPlugins)
        settle(controller.view)

        let wasSelected = fixture.officialPlugins.isSelected(first.id)
        let firstBox = try button(spoken: first.name, in: controller.view)
        firstBox.performClick(nil)
        XCTAssertEqual(fixture.officialPlugins.isSelected(first.id), !wasSelected)

        let retry = try button(spoken: "Retry \(second.name)", in: controller.view)
        retry.performClick(nil)
        XCTAssertEqual(retried, [second.id])

        // Step 5: Starter Menu options.
        fixture.advance(to: .finish)
        settle(controller.view)
        XCTAssertEqual(fixture.guide.menuStart, .starterMenu)
        try button(spoken: "Empty Menu", in: controller.view).performClick(nil)
        XCTAssertEqual(fixture.guide.menuStart, .empty)
        try button(spoken: "Starter Menu", in: controller.view).performClick(nil)
        XCTAssertEqual(fixture.guide.menuStart, .starterMenu)
    }

    func testPermissionsPollEverySecondOnlyOnPermissionAndTriggerStepsWhileMounted() throws {
        var checks = 0
        let fixture = try BehaviorFixture(accessibilityCheck: {
            checks += 1
            return false
        })
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }

        // Welcome step: no polling.
        checks = 0
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        XCTAssertEqual(checks, 0, "Should not poll on Welcome step")

        // System Permissions step: polls every second.
        fixture.advance(to: .systemPermissions)
        settle(controller.view)
        checks = 0
        XCTAssertTrue(drain(timeout: 1.5) { checks > 0 }, "Should poll on System Permissions step")

        // Open the Menu step: continues polling every second.
        fixture.advance(to: .menuTrigger)
        settle(controller.view)
        checks = 0
        XCTAssertTrue(drain(timeout: 1.5) { checks > 0 }, "Should poll on Open the Menu step")

        // Install Plugins step: stops polling.
        fixture.advance(to: .officialPlugins)
        settle(controller.view)
        checks = 0
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        XCTAssertEqual(checks, 0, "Should not poll on Install Plugins step")

        // Back to System Permissions, then remove the sheet: polling stops.
        fixture.guide.back()
        settle(controller.view)
        XCTAssertEqual(fixture.guide.step, .menuTrigger)
        controller.viewWillDisappear()
        controller.view.removeFromSuperview()
        window.close()
        checks = 0
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        XCTAssertEqual(checks, 0, "Should not poll after sheet closes")
    }

    func testPendingReviewPresentsInstallSheetAndHandlesInstallCancelAndDismiss() throws {
        let plugins = Array(OfficialPlugin.all.prefix(2))
        let command = CommandDeclaration(id: CommandID("copy.run"), title: "Copy", hostServiceID: "clipboard.write")
        let offers = try plugins.map { plugin in
            let manifest = try PluginManifest(id: plugin.id, name: plugin.name, version: "1.0.0",
                                              capabilities: [.readSelectedText], commands: [command])
            let review = PluginInstallationReview(manifest: manifest, requestedAccess: [.readSelectedText],
                                                  prerequisites: [.init(
                kind: .externalApp(bundleID: "com.example.missing", displayName: "Example App"),
                commandIDs: [command.id],
                isSatisfied: false
            )])
            return PluginUpdateOffer(tag: "v1.0.0", manifest: manifest, review: review,
                                     packageURL: URL(fileURLWithPath: "/tmp/\(plugin.id.rawValue).spinnetplugin"))
        }
        var installed: [PluginID] = []
        let fixture = try BehaviorFixture(
            review: { url in try XCTUnwrap(offers.first { $0.packageURL == url }?.review) },
            install: { installed.append($0.review.manifest.id) }
        )
        fixture.officialPlugins.runInBackground = { $0() }
        fixture.officialPlugins.deliver = { $0() }
        fixture.officialPlugins.lookUpRelease = { plugin in
            PluginReleaseLookup(offer: offers.first { $0.manifest.id == plugin.id }, refusals: [])
        }

        let controller = fixture.makeController()
        let parent = HostViewController()
        let settings = mount(parent)
        let presenter = HostSheetPresenter()
        defer {
            presenter.dismissFromSheet()
            settings.close()
        }
        settings.orderFrontRegardless()
        presenter.update(isPresented: true, over: parent) { controller }
        let window = try XCTUnwrap(attachedSheet(to: settings))

        // 1. Cancel path.
        fixture.officialPlugins.retry(plugins[0].id)
        XCTAssertNotNil(fixture.officialPlugins.pendingReview)
        settle(controller.view)
        let cancelSheet = try XCTUnwrap(attachedSheet(to: window))
        XCTAssertTrue(cancelSheet.contentViewController is PluginInstallSheetViewController)
        try button("Cancel", in: try XCTUnwrap(cancelSheet.contentView)).performClick(nil)
        XCTAssertTrue(drain { fixture.officialPlugins.pendingReview == nil && self.currentSheet(on: window) == nil })
        XCTAssertTrue(installed.isEmpty)

        // 2. Ending the sheet without a Cancel response still cancels the review.
        fixture.officialPlugins.retry(plugins[0].id)
        XCTAssertNotNil(fixture.officialPlugins.pendingReview)
        settle(controller.view)
        let dismissSheet = try XCTUnwrap(attachedSheet(to: window))
        window.endSheet(dismissSheet)
        XCTAssertTrue(drain { fixture.officialPlugins.pendingReview == nil && self.currentSheet(on: window) == nil })
        XCTAssertTrue(installed.isEmpty)

        // 3. Install advances to the next queued review after the first sheet closes.
        fixture.officialPlugins.retry(plugins[0].id)
        fixture.officialPlugins.retry(plugins[1].id)
        XCTAssertNotNil(fixture.officialPlugins.pendingReview)
        settle(controller.view)
        let installSheet = try XCTUnwrap(attachedSheet(to: window))
        try button("Install", in: try XCTUnwrap(installSheet.contentView)).performClick(nil)
        XCTAssertTrue(drain {
            fixture.officialPlugins.pendingReview?.review.manifest.id == plugins[1].id
                && self.currentSheet(on: window).map { $0 !== installSheet } == true
        })
        XCTAssertEqual(installed, [plugins[0].id])
        let secondSheet = try XCTUnwrap(currentSheet(on: window))
        try button("Install", in: try XCTUnwrap(secondSheet.contentView)).performClick(nil)
        XCTAssertTrue(drain { fixture.officialPlugins.pendingReview == nil && self.currentSheet(on: window) == nil })
        XCTAssertEqual(installed, plugins.map(\.id))
    }

    func testTriggerStepEmbedsOpenMenuPanelAndUpdatesTriggerModel() throws {
        let fixture = try BehaviorFixture()
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }

        fixture.advance(to: .menuTrigger)
        settle(controller.view)

        let panel = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? OpenMenuPanelView }.first)
        XCTAssertFalse(descendants(controller.view).contains { String(describing: type(of: $0)).contains("NSHosting") })

        let wasClickDrag = fixture.trigger.mouseClickDragEnabled
        let toggle = try XCTUnwrap(descendants(panel).compactMap { $0 as? NSSwitch }.first)
        toggle.state = wasClickDrag ? .off : .on
        NSApp.sendAction(try XCTUnwrap(toggle.action), to: toggle.target, from: toggle)
        XCTAssertEqual(fixture.trigger.mouseClickDragEnabled, !wasClickDrag)

        // Pointer leave does not close the panel or guide on the trigger step.
        panel.pointerMoved(inside: true)
        panel.pointerMoved(inside: false)
        RunLoop.main.run(until: Date().addingTimeInterval(OpenMenuPanel.leaveDelay + 0.05))
        XCTAssertTrue(fixture.guide.isPresented)
        XCTAssertEqual(fixture.guide.step, .menuTrigger)
    }

    func testModelChangesUpdateInPlaceAndStepChangesReplaceOnlyBody() throws {
        var granted = false
        let fixture = try BehaviorFixture(accessibilityCheck: { granted })
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }

        let rootView = controller.view
        let skipButton = try button("Skip Welcome Guide", in: rootView)
        let nextButton = try button("Continue", in: rootView)

        // Step change replaces only the step body, keeping root and footer controls identical.
        fixture.advance(to: .systemPermissions)
        settle(rootView)
        XCTAssertIdentical(controller.view, rootView)
        XCTAssertIdentical(try button("Skip Welcome Guide", in: rootView), skipButton)
        XCTAssertIdentical(try button("Continue", in: rootView), nextButton)
        let permissionsView = try XCTUnwrap(descendants(rootView).compactMap { $0 as? WelcomeGuidePermissionsView }.first)

        // Model change on System Permissions updates the existing permissions view in place.
        granted = true
        fixture.privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
        settle(rootView)
        XCTAssertIdentical(descendants(rootView).compactMap { $0 as? WelcomeGuidePermissionsView }.first, permissionsView)
        XCTAssertNil(optionalButton(spoken: "Open Accessibility Settings", in: rootView))

        // Step change to Official Plugins replaces body; model change updates existing checkboxes in place.
        fixture.advance(to: .officialPlugins)
        settle(rootView)
        let pluginsView = try XCTUnwrap(descendants(rootView).compactMap { $0 as? WelcomeGuidePluginsView }.first)
        let firstPlugin = OfficialPlugin.all[0]
        let checkBox = try button(spoken: firstPlugin.name, in: rootView)
        fixture.officialPlugins.setSelected(!fixture.officialPlugins.isSelected(firstPlugin.id), for: firstPlugin.id)
        settle(rootView)
        XCTAssertIdentical(descendants(rootView).compactMap { $0 as? WelcomeGuidePluginsView }.first, pluginsView)
        XCTAssertIdentical(try button(spoken: firstPlugin.name, in: rootView), checkBox)
        XCTAssertIdentical(try button(fixture.officialPlugins.continueTitle, in: rootView), nextButton)

        // Step change to Finish replaces body; choosing menuStart updates options in place.
        fixture.advance(to: .finish)
        settle(rootView)
        let finishView = try XCTUnwrap(descendants(rootView).compactMap { $0 as? WelcomeGuideFinishView }.first)
        let starterButton = try button(spoken: "Starter Menu", in: rootView)
        fixture.guide.menuStart = .empty
        settle(rootView)
        XCTAssertIdentical(descendants(rootView).compactMap { $0 as? WelcomeGuideFinishView }.first, finishView)
        XCTAssertIdentical(try button(spoken: "Starter Menu", in: rootView), starterButton)
        XCTAssertIdentical(try button("Open Menu Editor", in: rootView), nextButton)
    }

    // Regression: the checkbox's 0.08 pt baseline fraction, which SwiftUI
    // has only on a 1x screen, was added at every scale, so on a 2x screen the
    // rows drifted half a point lower down the list than SwiftUI's.
    func testOfficialPluginRowsFollowTheScreensCheckboxBaseline() throws {
        let fixture = try BehaviorFixture()
        fixture.advance(to: .officialPlugins)
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }
        settle(controller.view)

        let rows = descendants(controller.view).compactMap { $0 as? WelcomeGuidePluginRowView }
            .sorted { $0.frame.minY < $1.frame.minY }
        XCTAssertGreaterThan(rows.count, 6)
        let scale = window.backingScaleFactor
        let natural = try XCTUnwrap(rows.first).size(forWidth: rows[0].frame.width).height
        XCTAssertEqual(natural - natural.rounded(.down), scale >= 2 ? 0 : 0.08, accuracy: 0.001)
        for (index, row) in rows.enumerated() {
            let expected = rows[0].frame.minY + ((CGFloat(index) * (natural + 1)) * scale).rounded() / scale
            XCTAssertEqual(row.frame.minY, expected, "row \(index) top at \(scale)x")
        }
    }

    // Regression: the You're Ready options' title symbols took NSImage's
    // whole-point height, half a point taller than SwiftUI lays them out on
    // a 2x screen.
    func testMenuStartTitleSymbolsTakeSwiftUIsHeight() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for symbol in WelcomeGuideMenuStartOptionButton.titleSymbolHeights.keys.sorted() {
            let original = NSHostingView(rootView: Image(systemName: symbol).font(.headline).fixedSize())
            window.contentView?.addSubview(original)
            let icon = WelcomeGuideSymbolView()
            window.contentView?.addSubview(icon)
            icon.configure(symbol: symbol, color: .labelColor, font: PluginSheetTypography.headline.font, weight: .bold)
            icon.layoutHeight = WelcomeGuideMenuStartOptionButton.titleSymbolHeights[symbol]
            XCTAssertEqual(icon.intrinsicContentSize.height, original.fittingSize.height, symbol)
            XCTAssertEqual(icon.intrinsicContentSize.width, original.fittingSize.width, symbol)
        }
    }

    // MARK: - Helpers

    private func makeSettingsWindowModel() throws -> SettingsWindowModel {
        let suiteName = "WelcomeGuideBehavior.Settings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }
        return SettingsWindowModel(
            editor: try makeEditor(), metadata: .current, defaults: defaults,
            accessibilityPermissionCheck: { false }, mouseInputConflictCheck: { _ in [] }
        )
    }

    private func mount(_ controller: NSViewController) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 600), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        controller.view.layoutSubtreeIfNeeded()
        return window
    }

    private func settle(_ view: NSView) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        view.updateConstraintsForSubtreeIfNeeded()
        view.layoutSubtreeIfNeeded()
    }

    private func currentSheet(on window: NSWindow) -> NSWindow? {
        window.attachedSheet ?? NSApp.windows.first { $0.sheetParent === window && $0.isVisible }
    }

    private func attachedSheet(to window: NSWindow) -> NSWindow? {
        _ = drain { self.currentSheet(on: window) != nil }
        return currentSheet(on: window)
    }

    private func drain(timeout: TimeInterval = 2, until predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return predicate()
    }

    private func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private func optionalButton(_ title: String, in view: NSView) -> NSButton? {
        descendants(view).compactMap { $0 as? NSButton }.first {
            $0.title == title && !$0.isHiddenOrHasHiddenAncestor
        }
    }

    private func button(_ title: String, in view: NSView) throws -> NSButton {
        try XCTUnwrap(optionalButton(title, in: view), "Button titled '\(title)'")
    }

    private func optionalButton(spoken label: String, in view: NSView) -> NSButton? {
        descendants(view).compactMap { $0 as? NSButton }.first {
            $0.accessibilityLabel() == label && !$0.isHiddenOrHasHiddenAncestor
        }
    }

    private func button(spoken label: String, in view: NSView) throws -> NSButton {
        try XCTUnwrap(optionalButton(spoken: label, in: view), "Button labelled '\(label)'")
    }

    private func key(_ characters: String, code: UInt16, window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code
        ))
    }
}

@MainActor
private final class BehaviorFixture {
    let suiteName: String
    let defaults: UserDefaults
    let guide: WelcomeGuideModel
    let officialPlugins: OfficialPluginInstallModel
    let privacy: PrivacyPermissionsModel
    let trigger: MenuTriggerModel
    var installsUnderWay = false
    var offersStarterMenu = true

    init(
        accessibilityCheck: @escaping () -> Bool = { false },
        accessibilityPermissionRequest: @escaping () -> Void = {},
        screenRecordingPermissionRequest: @escaping () -> Bool = { false },
        review: @escaping (URL) throws -> PluginInstallationReview = { _ in preconditionFailure("Unexpected review") },
        install: @escaping (PendingPluginInstallation) throws -> Void = { _ in }
    ) throws {
        suiteName = "WelcomeGuideBehavior.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        guide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { false })
        officialPlugins = OfficialPluginInstallModel(isInstalled: { _ in false }, review: review, install: install)
        privacy = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(),
            manifests: { [] },
            accessibilityPermissionCheck: accessibilityCheck,
            accessibilityPermissionRequest: accessibilityPermissionRequest,
            defaults: defaults,
            screenRecordingPermissionCheck: { false },
            screenRecordingPermissionRequest: screenRecordingPermissionRequest,
            backgroundOperationsCheck: { .notEnabled }
        )
        trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] },
                                   trackpadConflictCheck: { _ in [] })
        guide.open()
        guide.hasInstallsUnderWay = { [weak self] in
            (self?.installsUnderWay ?? false) || (self?.officialPlugins.hasInstallsUnderWay ?? false)
        }
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func advance(to step: WelcomeGuideStep) {
        while guide.step != step { guide.next() }
    }

    func makeController(
        openURL: @escaping (URL) -> Bool = { _ in false },
        openAccessibilitySettings: @escaping () -> Void = {},
        continueGuide: (() -> Void)? = nil
    ) -> WelcomeGuideSheetViewController {
        WelcomeGuideSheetViewController(
            guide: guide, officialPlugins: officialPlugins, privacy: privacy, trigger: trigger,
            openURL: openURL, openAccessibilitySettings: openAccessibilitySettings,
            offersStarterMenu: { [weak self] in self?.offersStarterMenu ?? true },
            continueGuide: continueGuide ?? { [weak guide] in guide?.next() }
        )
    }
}
