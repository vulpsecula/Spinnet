import AppKit
import XCTest
import SpinnetTestSupport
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

        XCTAssertNil(optionalButton("Back", in: controller.view))
        let continueButton = try button("Continue", in: controller.view)
        XCTAssertEqual(continueButton.keyEquivalent, "\r")

        XCTAssertTrue(window.performKeyEquivalent(with: try key("\r", code: 36, window: window)))
        XCTAssertEqual(continues, 1)
        XCTAssertEqual(fixture.guide.step, .systemPermissions)
        settle(controller.view)

        try button("Back", in: controller.view).performClick(nil)
        XCTAssertEqual(fixture.guide.step, .welcome)
        settle(controller.view)

        while fixture.guide.step != .officialPlugins { fixture.guide.next() }
        settle(controller.view)
        let installContinue = try button(fixture.officialPlugins.continueTitle, in: controller.view)
        XCTAssertEqual(installContinue.keyEquivalent, "\r")
        installContinue.performClick(nil)
        XCTAssertEqual(continues, 2)
        XCTAssertEqual(fixture.guide.step, .addPlugin)
        fixture.advance(to: .moreActions)
        settle(controller.view)

        XCTAssertNil(optionalButton(spoken: "Skip Welcome Guide", in: controller.view))
        let openEditor = try button("Open Menu Editor", in: controller.view)
        XCTAssertEqual(openEditor.keyEquivalent, "\r")
        XCTAssertTrue(openEditor.isEnabled)
        XCTAssertTrue(window.performKeyEquivalent(with: try key("\r", code: 36, window: window)))
        XCTAssertEqual(completed, 1)
        XCTAssertFalse(fixture.guide.isPresented)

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

        fixture.advance(to: .systemPermissions)
        settle(controller.view)

        try button(spoken: "Open Accessibility Settings", in: controller.view).performClick(nil)
        XCTAssertEqual(accessibilityRequests, 1)
        try button(spoken: "Open Accessibility Settings", in: controller.view).performClick(nil)
        XCTAssertEqual(openedURLs.count, 1)

        try button(spoken: "Enable Screen Recording", in: controller.view).performClick(nil)
        XCTAssertEqual(screenRequests, 1)
        settle(controller.view)
        XCTAssertTrue(fixture.privacy.offersRestart(for: .screenRecording))
        let restartLink = try button(spoken: "Restart Spinnet to finish enabling Screen Recording", in: controller.view)
        restartLink.performClick(nil)
        XCTAssertEqual(restarts, 1)

        let first = OfficialPlugin.all[0]
        let second = OfficialPlugin.all[1]
        var retried: [PluginID] = []
        fixture.officialPlugins.runInBackground = { $0() }
        fixture.officialPlugins.deliver = { $0() }
        fixture.officialPlugins.lookUpRelease = { plugin in
            retried.append(plugin.id)
            return PluginReleaseLookup(offer: nil, refusals: [])
        }
        for plugin in fixture.officialPlugins.plugins {
            fixture.officialPlugins.setSelected(plugin.id == second.id, for: plugin.id)
        }
        fixture.officialPlugins.installSelected()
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

        checks = 0
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        XCTAssertEqual(checks, 0, "Should not poll on Welcome step")

        fixture.advance(to: .systemPermissions)
        settle(controller.view)
        checks = 0
        XCTAssertTrue(drain(timeout: 1.5) { checks > 0 }, "Should poll on System Permissions step")

        fixture.advance(to: .menuTrigger)
        settle(controller.view)
        checks = 0
        XCTAssertTrue(drain(timeout: 1.5) { checks > 0 }, "Should poll on Open the Menu step")

        fixture.advance(to: .officialPlugins)
        settle(controller.view)
        checks = 0
        RunLoop.main.run(until: Date().addingTimeInterval(1.15))
        XCTAssertEqual(checks, 0, "Should not poll on Install Plugins step")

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
        let plugins = Array(OfficialPlugin.all.filter { !$0.isStarter }.prefix(2))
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
        let store = FakePluginStore { url in try XCTUnwrap(offers.first { $0.packageURL == url }?.review) }
        let fixture = try BehaviorFixture(store: store)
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
        settings.styleMask = [.borderless]
        settings.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        settings.orderFrontRegardless()
        presenter.update(isPresented: true, over: parent) { controller }
        let window = try XCTUnwrap(attachedSheet(to: settings))

        fixture.advance(to: .officialPlugins)
        for plugin in fixture.officialPlugins.plugins {
            fixture.officialPlugins.setSelected(plugins.contains { $0.id == plugin.id }, for: plugin.id)
        }
        fixture.officialPlugins.installSelected()
        XCTAssertEqual(fixture.officialPlugins.pendingReview.count, 2)
        settle(controller.view)
        let cancelSheet = try XCTUnwrap(attachedSheet(to: window))
        XCTAssertTrue(cancelSheet.contentViewController is PluginReviewSheetViewController)
        try button("Cancel", in: try XCTUnwrap(cancelSheet.contentView)).performClick(nil)
        XCTAssertTrue(drain { fixture.officialPlugins.pendingReview.isEmpty && self.currentSheet(on: window) == nil })
        XCTAssertTrue(store.installed.map(\.review.manifest.id).isEmpty)

        fixture.officialPlugins.installSelected()
        XCTAssertEqual(fixture.officialPlugins.pendingReview.count, 2)
        settle(controller.view)
        let dismissSheet = try XCTUnwrap(attachedSheet(to: window))
        window.endSheet(dismissSheet)
        XCTAssertTrue(drain { fixture.officialPlugins.pendingReview.isEmpty && self.currentSheet(on: window) == nil })
        XCTAssertTrue(store.installed.map(\.review.manifest.id).isEmpty)

        fixture.officialPlugins.installSelected()
        XCTAssertEqual(fixture.officialPlugins.pendingReview.count, 2)
        settle(controller.view)
        let installSheet = try XCTUnwrap(attachedSheet(to: window))
        let review = try XCTUnwrap(installSheet.contentViewController as? PluginReviewSheetViewController)
        XCTAssertEqual(Set(review.lists.keys), Set(plugins.map(\.id)))
        XCTAssertTrue(review.lists.values.allSatisfy { $0.access.map(\.capability) == [.readSelectedText] })
        try button("Install", in: try XCTUnwrap(installSheet.contentView)).performClick(nil)
        XCTAssertTrue(drain { fixture.officialPlugins.pendingReview.isEmpty && self.currentSheet(on: window) == nil })
        XCTAssertEqual(store.installed.map(\.review.manifest.id), plugins.map(\.id))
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

        fixture.advance(to: .systemPermissions)
        settle(rootView)
        XCTAssertIdentical(controller.view, rootView)
        XCTAssertIdentical(try button(spoken: "Skip Welcome Guide", in: rootView), skipButton)
        XCTAssertIdentical(try button("Continue", in: rootView), nextButton)
        let permissionsView = try XCTUnwrap(descendants(rootView).compactMap { $0 as? WelcomeGuidePermissionsView }.first)

        granted = true
        fixture.privacy.refreshSystemPermissionStatus()
        settle(rootView)
        XCTAssertIdentical(descendants(rootView).compactMap { $0 as? WelcomeGuidePermissionsView }.first, permissionsView)
        XCTAssertTrue(accessibilityDump(of: rootView).contains("Granted"))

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

        fixture.advance(to: .tryIt)
        settle(rootView)
        let practiceView = try XCTUnwrap(descendants(rootView).compactMap { $0 as? WelcomeGuidePracticeView }.first)
        fixture.guide.practice.menuDidOpen()
        settle(rootView)
        XCTAssertIdentical(descendants(rootView).compactMap { $0 as? WelcomeGuidePracticeView }.first, practiceView)
        XCTAssertIdentical(try button("Continue", in: rootView), nextButton)
    }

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
        XCTAssertEqual(practice.parts, [.selectText, .openMenu, .copy, .paste])
        XCTAssertEqual(practice.done, [], "The run starts from its first part")
        let texts = descendants(controller.view).compactMap { $0 as? NSTextView }
        let source = try XCTUnwrap(texts.first { !$0.isEditable })
        let box = try XCTUnwrap(texts.first(where: \.isEditable))
        XCTAssertTrue(drain { window.firstResponder === source })
        XCTAssertEqual(source.selectedRange().length, 0, "The user selects it")
        source.selectAll(nil)
        XCTAssertEqual(practice.current, .openMenu)
        source.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertEqual(practice.current, .selectText, "Nothing is left to copy")
        source.selectAll(nil)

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
        XCTAssertEqual(spokenRows(in: controller.view).filter { $0.contains(", done") }.count, 4)

        practice.reset()
        settle(controller.view)
        XCTAssertTrue(try button("Continue", in: controller.view).isEnabled)
    }

    func testSmartJumpWorksOnATextWithALink() throws {
        let fixture = try BehaviorFixture(accessibilityCheck: { true })
        fixture.menu.openLinkSlot = 6
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }
        fixture.advance(to: .tryIt)
        settle(controller.view)
        let practice = fixture.guide.practice
        XCTAssertEqual(practice.parts, [.selectText, .openMenu, .copy, .paste, .openLink])
        func shownTexts() -> [NSTextView] {
            descendants(controller.view).compactMap { $0 as? NSTextView }.filter { !$0.isHiddenOrHasHiddenAncestor }
        }
        XCTAssertFalse(shownTexts().contains { $0.string.contains(WelcomeGuidePracticeStageView.website) })

        try XCTUnwrap(shownTexts().first).selectAll(nil)
        practice.menuDidOpen()
        practice.actionWillRun(of: OfficialPlugin.copySelectedText)
        fixture.clipboardChanges += 1
        practice.checkCopy()
        practice.actionWillRun(of: OfficialPlugin.paste)
        practice.boxDidChange(to: "pasted")
        XCTAssertEqual(practice.current, .openLink)
        settle(controller.view)
        let text = try XCTUnwrap(shownTexts().first)
        XCTAssertEqual(shownTexts().count, 1)
        XCTAssertTrue(text.string.contains(WelcomeGuidePracticeStageView.website))
        XCTAssertIdentical(window.firstResponder, text)
        XCTAssertEqual(text.selectedRange().length, 0, "The user selects it")

        practice.actionWillRun(of: OfficialPlugin.smartJump)
        XCTAssertNil(practice.current)
    }

    func testTheAddAPluginStepInstallsThenPlacesThePlugin() throws {
        let fixture = try BehaviorFixture()
        let package = try OfficialPluginFixtures.named("Smart Jump")
        let registry = PluginRegistry()
        try registry.register(package)
        var looked: [PluginID] = []
        fixture.officialPlugins.runInBackground = { $0() }
        fixture.officialPlugins.deliver = { $0() }
        fixture.officialPlugins.lookUpRelease = { plugin in
            looked.append(plugin.id)
            return PluginReleaseLookup(offer: nil, refusals: [])
        }
        fixture.menu = WelcomeGuideMenu()
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }
        fixture.advance(to: .addPlugin)
        settle(controller.view)

        let stage = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? WelcomeGuideStageView }.first)
        XCTAssertEqual(stage.content, .addPlugin)
        try button(spoken: "Install Smart Jump", in: controller.view).performClick(nil)
        XCTAssertEqual(looked, [OfficialPlugin.smartJump])
        settle(controller.view)
        XCTAssertTrue(spokenRows(in: controller.view).contains { $0.hasPrefix("Install Smart Jump") && !$0.contains(", done") })
        XCTAssertFalse(accessibilityDump(of: controller.view).contains("Go back to try again."), "Its row says it failed, and has Retry")

        fixture.preset = registry.menuItemPreset(for: OfficialPlugin.smartJump)
        controller.setNeedsModelUpdate()
        settle(controller.view)
        let card = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginLibraryRowView }.first)
        XCTAssertNotNil(card.dragPasteboardWriter())
        XCTAssertNil(descendants(controller.view).first { $0 is MarketplaceRowView })
        XCTAssertFalse(card.contextMenu().items.contains { $0.title == "Remove" })
        XCTAssertEqual(stage.hint, "Drag Smart Jump here")

        let menu = try XCTUnwrap(descendants(stage).compactMap { $0 as? RadialMenuView }.first)
        XCTAssertTrue(menu.takesPresetsOnly)
        XCTAssertFalse(menu.acceptsFirstResponder, "Nothing on it is edited")
        let centre = menu.geometryLayout.itemCenter(index: 2, center: CGPoint(x: menu.bounds.midX, y: menu.bounds.midY))
        XCTAssertEqual(menu.presetTarget(at: centre), .fill(2))
        XCTAssertEqual(menu.onPresetDrop?(OfficialPlugin.smartJump.rawValue, 2), true)
        XCTAssertEqual(fixture.dropped, [2])

        fixture.menu.openLinkSlot = 2
        controller.setNeedsModelUpdate()
        settle(controller.view)
        XCTAssertEqual(stage.hint, "Smart Jump is on your Menu")
        XCTAssertNil(try XCTUnwrap(descendants(controller.view).compactMap { $0 as? PluginLibraryRowView }.first).dragPasteboardWriter())
        XCTAssertEqual(spokenRows(in: controller.view).filter { $0.contains(", done") }.count, 2)
    }

    func testTheGuidesMenuNeverReplacesAMenuItem() throws {
        let item = try XCTUnwrap(RadialMenuView.previewSlot(title: "Mine", icon: .neutral))
        func menu(_ count: Int) -> RadialMenuView {
            let menu = RadialMenuView(slots: Array(repeating: item, count: count), mode: .editor, allowsEditing: false, previewCanvasDiameter: 400)
            menu.takesPresetsOnly = true
            menu.updateEditorSlots((0..<count).map { _ in EditorMenuSlot(id: UUID(), presentation: item) }, appearance: .defaultConfiguration)
            return menu
        }
        for (count, expected) in [(8, RadialMenuView.PresetDropTarget.insert(3)), (12, .full)] {
            let menu = menu(count)
            let point = menu.geometryLayout.itemCenter(index: 3, center: CGPoint(x: menu.bounds.midX, y: menu.bounds.midY))
            XCTAssertEqual(menu.presetTarget(at: point), expected)
        }
    }

    func testTheLessonsPlayWithoutTouchingTheMenuAndReplayALine() throws {
        let fixture = try BehaviorFixture()
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }
        fixture.advance(to: .moreActions)
        settle(controller.view)
        for index in [2, WelcomeGuideLesson.acts.count - 1] {
            let stage = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? WelcomeGuideStageView }.first)
            XCTAssertEqual(stage.content, .lesson)
            let scene = try XCTUnwrap(descendants(stage).compactMap { $0 as? WelcomeGuideSceneView }.first)
            XCTAssertFalse(scene.isHidden)

            let act = WelcomeGuideLesson.acts[index]
            let menu = try XCTUnwrap(descendants(stage).compactMap { $0 as? RadialMenuView }.first)
            XCTAssertFalse(menu.takesPresetsOnly)
            let line = try button(spoken: "\(act.title). \(act.detail)", in: controller.view)
            for text in [act.title, act.detail] {
                let label = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? HostLabel }.last { $0.text == text })
                let point = label.convert(NSPoint(x: 4, y: label.bounds.midY), to: nil)
                XCTAssertTrue(window.contentView?.superview?.hitTest(point) === line, "A click on \"\(text)\" plays the line")
            }
            line.performClick(nil)
            XCTAssertEqual(scene.scene, FlowingStageLayerView.isStill ? act.after.last : act.before)
            XCTAssertEqual(menu.slots.map(\.title), act.front.slots.map(\.presentation.title))
            XCTAssertTrue(drain(timeout: 8) { scene.scene == act.after.last }, "\(act.title) is played to its end")
        }
        XCTAssertEqual(fixture.dropped, [])
    }

    func testEachLessonsActsFollowOn() throws {
        for act in WelcomeGuideLesson.acts {
            XCTAssertEqual(act.front.slots[act.slot].presentation.title, act.title)
            XCTAssertEqual(act.before.front, act.front)
            XCTAssertTrue(act.after.allSatisfy { $0.front == act.front })
        }
        for (first, second) in zip(WelcomeGuideLesson.acts, WelcomeGuideLesson.acts.dropFirst()) where first.front == second.front {
            XCTAssertEqual(first.after.last, second.before)
        }
        let own = zip(WelcomeGuideLesson.FrontApp.finder.slots, WelcomeGuideLesson.FrontApp.any.slots)
            .filter { $0.presentation.title != $1.presentation.title }
        XCTAssertFalse(own.isEmpty, "An App Override changes some Slots")
        XCTAssertLessThan(own.count, 8, "and the others keep the default Menu's")
    }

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

    private func waitPastAutoContinue() {
        RunLoop.main.run(until: Date().addingTimeInterval(WelcomeGuideSheetViewController.autoContinueDelay + 0.3))
    }

    func testAStepWhoseConditionsAreMetContinuesByItselfButNotAfterGoingBack() throws {
        var accessibility = false, screenRecording = false
        let fixture = try BehaviorFixture(accessibilityCheck: { accessibility }, screenRecordingCheck: { screenRecording })
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .welcome, "A step with nothing to do waits for the button")

        fixture.advance(to: .systemPermissions)
        accessibility = true
        fixture.privacy.refreshSystemPermissionStatus()
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .systemPermissions, "One permission is still missing")
        screenRecording = true
        fixture.privacy.refreshSystemPermissionStatus()
        settle(controller.view)
        XCTAssertEqual(fixture.guide.step, .systemPermissions, "The check is seen first")
        XCTAssertTrue(try button("Continue", in: controller.view).isEnabled)
        XCTAssertTrue(drain { fixture.guide.step == .menuTrigger })

        settle(controller.view)
        fixture.guide.back()
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .systemPermissions, "Going back is not undone")

        fixture.guide.next()
        settle(controller.view)
        fixture.isMenuOpen = true
        fixture.guide.practice.menuDidOpen()
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .menuTrigger, "The open Menu is not taken away")
        fixture.isMenuOpen = false
        XCTAssertTrue(drain { fixture.guide.step == .officialPlugins })
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .officialPlugins, "What to install is the user's choice")
    }

    func testPlacingThePluginAndRunningItContinueByThemselves() throws {
        let fixture = try BehaviorFixture(accessibilityCheck: { true })
        fixture.menu = WelcomeGuideMenu(isEmpty: false)
        let controller = fixture.makeController()
        let window = mount(controller)
        defer { window.close() }
        fixture.advance(to: .addPlugin)
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .addPlugin)
        fixture.menu.openLinkSlot = 3
        controller.setNeedsModelUpdate()
        XCTAssertTrue(drain { fixture.guide.step == .tryIt })

        settle(controller.view)
        XCTAssertEqual(fixture.guide.practice.parts, [.selectText, .openMenu, .openLink])
        let text = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? NSTextView }.first { $0.string.contains(WelcomeGuidePracticeStageView.website) })
        text.setSelectedRange(NSRange(location: 0, length: 3))
        XCTAssertEqual(fixture.guide.practice.current, .selectText, "The link has to be in it")
        text.selectAll(nil)
        XCTAssertEqual(fixture.guide.practice.current, .openMenu)
        XCTAssertTrue(spokenRows(in: controller.view).contains { $0.hasPrefix("Choose Smart Jump. Click it") },
                      "The first Action says how to run it")
        fixture.isAppActive = false
        fixture.guide.practice.menuDidOpen()
        fixture.guide.practice.actionWillRun(of: OfficialPlugin.smartJump)
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .tryIt, "The browser is in front")
        fixture.isAppActive = true
        XCTAssertTrue(drain { fixture.guide.step == .moreActions })
        waitPastAutoContinue()
        XCTAssertEqual(fixture.guide.step, .moreActions, "A lesson waits for the button")
    }

    func testInstalledRecommendedPluginsContinueByThemselvesUnlessMoreAreChecked() throws {
        let registry = PluginRegistry()
        for package in try OfficialPluginFixtures.all() where OfficialPlugin.all.contains(where: { $0.id == package.manifest.id && $0.isStarter }) {
            try registry.register(package)
        }
        for checksAnother in [true, false] {
            let fixture = try BehaviorFixture(registry: registry)
            let controller = fixture.makeController()
            let window = mount(controller)
            defer { window.close() }
            fixture.advance(to: .officialPlugins)
            settle(controller.view)
            if checksAnother {
                let other = try XCTUnwrap(OfficialPlugin.all.first { !$0.isStarter })
                fixture.officialPlugins.setSelected(true, for: other.id)
                settle(controller.view)
                fixture.officialPlugins.setSelected(false, for: other.id)
            }
            waitPastAutoContinue()
            XCTAssertEqual(fixture.guide.step, checksAnother ? .officialPlugins : .addPlugin)
        }
    }

    private func makeSettingsWindowModel() throws -> SettingsWindowModel {
        let suiteName = TestDefaults.suite("WelcomeGuideBehavior.Settings")
        let defaults = TestDefaults.open(suiteName)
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
    var offersStarterMenu = true
    var clipboardChanges = 0
    var menu = WelcomeGuideMenu(copySlot: 0, pasteSlot: 2, isEmpty: false)
    var preset: MenuItemPreset?
    var isMenuOpen = false
    var isAppActive = true
    private(set) var dropped: [Int] = []
    private let slots = (0..<8).map { _ in EditorMenuSlot(id: UUID(), presentation: .empty) }

    init(
        accessibilityCheck: @escaping () -> Bool = { false },
        screenRecordingCheck: @escaping () -> Bool = { false },
        accessibilityPermissionRequest: @escaping () -> Void = {},
        screenRecordingPermissionRequest: @escaping () -> Bool = { false },
        registry: PluginRegistry = PluginRegistry(),
        store: PluginInstallerStore? = nil
    ) throws {
        suiteName = TestDefaults.suite("WelcomeGuideBehavior")
        defaults = TestDefaults.open(suiteName)
        var changes: () -> Int = { 0 }
        guide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { false }, clipboardChangeCount: { changes() })
        officialPlugins = OfficialPluginInstallModel(installer: try .fixture(registry: registry, store: store))
        privacy = PrivacyPermissionsModel(
            grantStore: PluginCapabilityGrantStore(),
            manifests: { [] },
            accessibilityPermissionCheck: accessibilityCheck,
            accessibilityPermissionRequest: accessibilityPermissionRequest,
            defaults: defaults,
            screenRecordingPermissionCheck: screenRecordingCheck,
            screenRecordingPermissionRequest: screenRecordingPermissionRequest
        )
        trigger = MenuTriggerModel(defaults: defaults, conflictCheck: { _, _ in [] },
                                   trackpadConflictCheck: { _ in [] })
        changes = { [weak self] in self?.clipboardChanges ?? 0 }
        guide.open()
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
                practiceMenu: { [weak self] in self?.menu ?? WelcomeGuideMenu() },
                preset: { [weak self] in $0 == OfficialPlugin.smartJump ? self?.preset : nil },
                onPresetDrop: { [weak self] in
                    self?.dropped.append($1)
                    return true
                },
                isMenuOpen: { [weak self] in self?.isMenuOpen ?? false }
            ),
            isAppActive: { [weak self] in self?.isAppActive ?? false },
            continueGuide: continueGuide ?? { [weak guide] in guide?.next() }
        )
    }
}
