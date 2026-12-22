import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetCore
@testable import SpinnetHost

@MainActor
final class WelcomeGuideSheetBehaviorTests: XCTestCase {
    func testFactoryCreatesNativeAppKitSheetWithNoHostingViewsAcrossSteps() throws {
        let model = try makeSettingsWindowModel()
        model.openWelcomeGuide()
        let controller = WelcomeGuideSheetViewController(
            model: model, openURL: { _ in true }, openAccessibilitySettings: {}
        )

        let window = mount(controller)
        defer { window.close() }

        for step in WelcomeGuideStep.allCases {
            while model.welcomeGuide.step != step { model.welcomeGuide.next() }
            controller.view.layoutSubtreeIfNeeded()
            // A text view's own subviews are AppKit's to lay out.
            let all = descendants(controller.view).filter { view in
                sequence(first: view.superview, next: { $0?.superview }).allSatisfy { !($0 is NSTextView) }
            }
            XCTAssertFalse(all.contains { String(describing: type(of: $0)).contains("NSHosting") },
                           "Unexpected hosting view on step \(step)")
            XCTAssertEqual(all.filter(\.hasAmbiguousLayout).map { String(describing: type(of: $0)) }, [], "\(step)")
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
        XCTAssertEqual(fixture.guide.step, .tryIt)
        settle(controller.view)

        // Try It step — no Skip; Open Menu Editor disabled while installs are under way.
        XCTAssertNil(optionalButton(spoken: "Skip Welcome Guide", in: controller.view))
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
        try button(spoken: "Skip Welcome Guide", in: controller.view).performClick(nil)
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

        // The switch on the stage: the Menu's start.
        let start = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? GlassStateSwitch }.first)
        XCTAssertFalse(start.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(start.isOn)
        start.onChange(false)
        XCTAssertEqual(fixture.guide.menuStart, .empty)
        settle(controller.view)
        XCTAssertFalse(start.isOn)
        fixture.offersStarterMenu = false
        fixture.guide.menuStart = .starterMenu
        settle(controller.view)
        XCTAssertTrue(start.isHiddenOrHasHiddenAncestor)
    }

    func testPermissionsPollEverySecondOnlyOnTheStepsThatShowThemWhileMounted() throws {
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
        let skipButton = try button(spoken: "Skip Welcome Guide", in: rootView)
        let nextButton = try button("Continue", in: rootView)

        // Step change replaces only the step body, keeping root and footer controls identical.
        fixture.advance(to: .systemPermissions)
        settle(rootView)
        XCTAssertIdentical(controller.view, rootView)
        XCTAssertIdentical(try button(spoken: "Skip Welcome Guide", in: rootView), skipButton)
        XCTAssertIdentical(try button("Continue", in: rootView), nextButton)
        let permissionsView = try XCTUnwrap(descendants(rootView).compactMap { $0 as? WelcomeGuidePermissionsView }.first)

        // Model change on System Permissions updates the existing permissions view in place.
        granted = true
        fixture.privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
        settle(rootView)
        XCTAssertIdentical(descendants(rootView).compactMap { $0 as? WelcomeGuidePermissionsView }.first, permissionsView)
        XCTAssertTrue(accessibilityDump(of: rootView).contains("Granted"))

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

        // Step change to Try It replaces body; progress updates it in place.
        fixture.advance(to: .tryIt)
        settle(rootView)
        let practiceView = try XCTUnwrap(descendants(rootView).compactMap { $0 as? WelcomeGuidePracticeView }.first)
        fixture.guide.practice.menuDidOpen()
        settle(rootView)
        XCTAssertIdentical(descendants(rootView).compactMap { $0 as? WelcomeGuidePracticeView }.first, practiceView)
        XCTAssertIdentical(try button("Open Menu Editor", in: rootView), nextButton)
    }

    // Regression: in English the Plugins step's long button covered Skip.
    func testTheFooterButtonsNeverOverlap() throws {
        for scale: CGFloat in [1, 1.5] {
            for language in [InterfaceLanguage.english, .simplifiedChinese] {
                try HostLocalization.withLanguage(language) {
                    let fixture = try BehaviorFixture()
                    let controller = fixture.makeController()
                    let window = mount(controller)
                    defer { window.close() }
                    controller.view.updateHostEnvironment { $0.textScale = scale }
                    for step in WelcomeGuideStep.allCases {
                        fixture.advance(to: step)
                        settle(controller.view)
                        let frames = controller.view.subviews.compactMap { $0 as? PanelPillButton }.filter { !$0.isHidden }
                            .map(\.frame).sorted { $0.minX < $1.minX }
                        XCTAssertGreaterThan(frames.count, 1)
                        for (left, right) in zip(frames, frames.dropFirst()) {
                            XCTAssertLessThanOrEqual(left.maxX, right.minX, "\(step) \(language) \(scale)")
                        }
                    }
                }
            }
        }
    }

    func testTheMenuOpeningAndItsActionsTickOffThePractice() throws {
        let fixture = try BehaviorFixture(accessibilityCheck: { true })
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }

        fixture.advance(to: .menuTrigger)
        settle(controller.view)
        XCTAssertTrue(spokenRows(in: controller.view).contains { $0.hasPrefix("Try it now") })
        fixture.guide.practice.menuDidOpen()
        settle(controller.view)
        XCTAssertTrue(spokenRows(in: controller.view).contains { $0.hasPrefix("The Menu opened") })

        fixture.advance(to: .tryIt)
        settle(controller.view)
        let practice = fixture.guide.practice
        XCTAssertEqual(practice.parts, [.openMenu, .copy, .paste])
        XCTAssertEqual(practice.done, [], "The run starts from its first part")
        let texts = descendants(controller.view).compactMap { $0 as? NSTextView }
        let source = try XCTUnwrap(texts.first { !$0.isEditable })
        let box = try XCTUnwrap(texts.first(where: \.isEditable))
        XCTAssertTrue(drain { source.selectedRange().length == (source.string as NSString).length }, "There is something to copy")

        practice.menuDidOpen()
        practice.actionWillRun(of: OfficialPlugin.copySelectedText)
        settle(controller.view)
        XCTAssertEqual(practice.current, .copy, "Nothing has reached the clipboard yet")
        fixture.clipboardChanges += 1
        XCTAssertTrue(drain { practice.current == .paste })
        settle(controller.view)
        XCTAssertIdentical(window.firstResponder, box, "The paste goes into the empty box")

        box.insertText("typed", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(practice.current, .paste, "Typing is not the Paste Action")
        practice.actionWillRun(of: OfficialPlugin.paste)
        box.insertText("pasted", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertNil(practice.current)
        XCTAssertTrue(practice.ranAction)
        settle(controller.view)
        XCTAssertEqual(spokenRows(in: controller.view).filter { $0.contains(", done") }.count, 3)

        // The practice is an offer: the button never waits for it.
        practice.reset()
        settle(controller.view)
        XCTAssertTrue(try button("Open Menu Editor", in: controller.view).isEnabled)
    }

    // Regression: opening a Menu with nothing to run on it read as the end of
    // the whole run, over an empty stage.
    func testOnlyOpeningTheMenuIsNotTheWholeRun() throws {
        let fixture = try BehaviorFixture(accessibilityCheck: { false })
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }
        fixture.advance(to: .tryIt)
        settle(controller.view)
        let stage = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? WelcomeGuideStageView }.first)
        let hint = try XCTUnwrap(descendants(XCTUnwrap(stage.overlay)).compactMap { $0 as? StageHintChipView }.first)
        XCTAssertEqual(fixture.guide.practice.parts, [.openMenu])
        XCTAssertEqual(stage.content, .menu)

        fixture.guide.practice.menuDidOpen()
        settle(controller.view)
        XCTAssertFalse(fixture.guide.practice.ranAction)
        XCTAssertEqual(hint.text, "The Menu opened")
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
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled],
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

    private func spokenRows(in view: NSView) -> [String] {
        descendants(view).compactMap { ($0 as? WelcomeGuideRowView)?.accessibilityValue() as? String }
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
    var clipboardChanges = 0
    private let slots = (0..<8).map { _ in EditorMenuSlot(id: UUID(), presentation: .empty) }

    init(
        accessibilityCheck: @escaping () -> Bool = { false },
        accessibilityPermissionRequest: @escaping () -> Void = {},
        screenRecordingPermissionRequest: @escaping () -> Bool = { false },
        review: @escaping (URL) throws -> PluginInstallationReview = { _ in preconditionFailure("Unexpected review") },
        install: @escaping (PendingPluginInstallation) throws -> Void = { _ in }
    ) throws {
        suiteName = "WelcomeGuideBehavior.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        var changes: () -> Int = { 0 }
        guide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { false }, clipboardChangeCount: { changes() })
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
        changes = { [weak self] in self?.clipboardChanges ?? 0 }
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
            menu: WelcomeGuideMenuSource(
                offersStarterMenu: { [weak self] in self?.offersStarterMenu ?? true },
                stageSlots: { [slots] in slots },
                practiceMenu: { WelcomeGuideMenu(copySlot: 0, pasteSlot: 2, isEmpty: false) }
            ),
            continueGuide: continueGuide ?? { [weak guide] in guide?.next() }
        )
    }
}
