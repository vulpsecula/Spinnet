import AppKit
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class AppearanceSettingsPanelBehaviorTests: XCTestCase {
    func testControlsEditTheModelsAndHistory() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            try segment("Dark", in: "Menu Theme", panel: panel).performClick(nil)
            XCTAssertEqual(appearance.theme, "Dark")
            try segment("Icon Only", in: "Menu Item Names", panel: panel).performClick(nil)
            panel.layoutSubtreeIfNeeded()
            let typeface = try control(MenuFontPopUpButton.self, in: panel)
            let weight = try control(AppearanceMenuCapsuleButton.self, label: "Menu Font Weight", in: panel)
            let size = try control(AppearanceMenuCapsuleButton.self, label: "Menu Font Size", in: panel)
            for chooser in [typeface, weight, size] { XCTAssertFalse(chooser.isEnabled) }
            try segment("Icon and Name", in: "Menu Item Names", panel: panel).performClick(nil)
            panel.layoutSubtreeIfNeeded()
            for chooser in [typeface, weight, size] { XCTAssertTrue(chooser.isEnabled) }

            typeface.menuNeedsUpdate(try XCTUnwrap(typeface.menu))
            typeface.selectItem(withTitle: testMenuFontFamily)
            XCTAssertTrue(typeface.sendAction(typeface.action, to: typeface.target))
            XCTAssertEqual(appearance.font, testMenuFontFamily)
            try choose("Bold", from: weight)
            XCTAssertEqual(appearance.fontWeight, "Bold")
            try choose("16 pt", from: size)
            XCTAssertEqual(appearance.fontSize, "16")

            try segment("Alternate Ring", in: "Alternate Actions", panel: panel).performClick(nil)
            XCTAssertEqual(trigger.alternateActionMode, .alternateRing)
            try segment("150%", in: "Text Size", panel: panel).performClick(nil)
            XCTAssertEqual(appearance.textScale, 1.5)
            let motion = try control(NSSwitch.self, in: panel)
            motion.state = .on
            XCTAssertTrue(motion.sendAction(motion.action, to: motion.target))
            XCTAssertTrue(appearance.reducesMotion)

            panel.layoutSubtreeIfNeeded()
            let undo = try control(SettingsPaletteButton.self, label: "Undo Appearance change", in: panel)
            let redo = try control(SettingsPaletteButton.self, label: "Redo Appearance change", in: panel)
            undo.performClick(nil)
            XCTAssertEqual(appearance.fontSize, "13")
            panel.layoutSubtreeIfNeeded()
            redo.performClick(nil)
            XCTAssertEqual(appearance.fontSize, "16")
            try control(PanelPillButton.self, label: "Reset Appearance", in: panel).performClick(nil)
            XCTAssertEqual(appearance.configuration, .defaultConfiguration)
            XCTAssertEqual(appearance.textScale, 1.5)
            XCTAssertTrue(appearance.reducesMotion)
            XCTAssertEqual(trigger.alternateActionMode, .alternateRing)
        }
    }

    func testSliderAdjustmentSnapsAndCreatesOneUndoEntry() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let window = mount(panel)
            defer { window.close() }
            window.orderFrontRegardless()
            window.contentView?.layoutSubtreeIfNeeded()
            let sliderView = try control(MenuSizeSliderView.self, in: panel)
            let slider = sliderView.nativeSlider
            let travel = sliderView.nativeThumbTravel
            let start = try mouse(.leftMouseDown, on: slider, x: slider.bounds.midX)
            let target = travel.upperBound - (travel.upperBound - travel.lowerBound) * 0.04
            NSApp.postEvent(try mouse(.leftMouseUp, on: slider, x: target), atStart: true)
            NSApp.postEvent(try mouse(.leftMouseDragged, on: slider, x: target), atStart: true)
            NSApp.postEvent(try mouse(.leftMouseDragged, on: slider, x: slider.bounds.midX + 20), atStart: true)
            NSApp.postEvent(start, atStart: true)
            let down = try XCTUnwrap(NSApp.nextEvent(matching: .leftMouseDown, until: Date(), inMode: .default, dequeue: true))
            NSApp.sendEvent(down)
            // Without a WindowServer mouse target, AppKit can leave the synthetic
            // events in the queue. Keep them out of the next test.
            _ = NSApp.nextEvent(matching: .leftMouseDragged, until: Date(), inMode: .default, dequeue: true)
            _ = NSApp.nextEvent(matching: .leftMouseDragged, until: Date(), inMode: .default, dequeue: true)
            _ = NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true)
            XCTAssertEqual(appearance.menuSize, "Large")
            XCTAssertTrue(appearance.canUndo)
            appearance.undo()
            XCTAssertEqual(appearance.menuSize, "Medium")
            XCTAssertFalse(appearance.canUndo)
        }
    }

    func testSliderActionsCoalesceAndSnapAtTheEndOfTracking() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let sliderView = try control(MenuSizeSliderView.self, in: panel)
            let slider = sliderView.nativeSlider
            sliderView.onEditingChanged?(true)
            for value in [111.0, 127.0, 146.0] {
                slider.doubleValue = value
                XCTAssertTrue(slider.sendAction(slider.action, to: slider.target))
                XCTAssertFalse(appearance.canUndo)
            }
            sliderView.onEditingChanged?(false)
            XCTAssertEqual(appearance.menuSize, "Large")
            appearance.undo()
            XCTAssertEqual(appearance.menuSize, "Medium")
            XCTAssertFalse(appearance.canUndo)
        }
    }

    func testRemovingThePanelFinishesAnAdjustment() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let window = mount(panel)
            defer { window.close() }
            let slider = try control(MenuSizeSliderView.self, in: panel)
            slider.onEditingChanged?(true)
            slider.onValueChanged?(120)
            XCTAssertFalse(appearance.canUndo)
            panel.removeFromSuperview()
            XCTAssertTrue(appearance.canUndo)
            appearance.undo()
            XCTAssertEqual(appearance.menuSize, "Medium")
        }
    }

    func testPercentageCommitsAndFollowsChangesOutsideEditing() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let window = mount(panel)
            defer { window.close() }
            let field = try control(NSTextField.self, label: "Menu Size Percentage", in: panel)
            XCTAssertEqual(field.stringValue, "100")

            field.stringValue = " 117.5 "
            XCTAssertTrue(field.sendAction(field.action, to: field.target))
            XCTAssertEqual(appearance.menuSize, "117.5")
            field.stringValue = "not a number"
            XCTAssertTrue(field.sendAction(field.action, to: field.target))
            XCTAssertEqual(field.stringValue, "117.5")

            XCTAssertTrue(window.makeFirstResponder(field))
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            editor.insertText("125", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
            appearance.menuSize = "120"
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(editor.string, "125")
            XCTAssertTrue(window.makeFirstResponder(nil))
            XCTAssertEqual(appearance.menuSize, "125")
            appearance.menuSize = "Small"
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(field.stringValue, "50")
        }
    }

    func testHistoryShortcutsReachThePanelWhileTheFieldHasFocus() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let window = mount(panel)
            defer { window.close() }
            window.makeKeyAndOrderFront(nil)
            XCTAssertTrue(window.isKeyWindow)
            let field = try control(NSTextField.self, label: "Menu Size Percentage", in: panel)

            @MainActor func send(_ modifiers: NSEvent.ModifierFlags) throws {
                let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: modifiers.contains(.shift) ? "Z" : "z", charactersIgnoringModifiers: "z",
                    isARepeat: false, keyCode: 6))
                NSApp.sendEvent(event)
            }

            try send(.command)
            XCTAssertFalse(appearance.canRedo)
            appearance.theme = "Dark"
            try send(.command)
            XCTAssertEqual(appearance.theme, "System")
            try send(.command)
            XCTAssertEqual(appearance.theme, "System")

            XCTAssertTrue(window.makeFirstResponder(field))
            XCTAssertNotNil(field.currentEditor())
            try send([.command, .shift])
            XCTAssertEqual(appearance.theme, "Dark")
            try send([.command, .shift])
            XCTAssertEqual(appearance.theme, "Dark")
            try send(.command)
            XCTAssertEqual(appearance.theme, "System")
        }
    }

    func testTypefacePreviewsAreLoadedOnlyWhenTheMenuOpens() throws {
        let families = MenuAppearanceConfiguration.fontOptions
        let popup = MenuFontPopUpButton(selection: "System", options: families)
        XCTAssertEqual(popup.itemTitles, ["System"])
        popup.selection = testMenuFontFamily
        XCTAssertEqual(popup.itemTitles, [testMenuFontFamily])
        let menu = try XCTUnwrap(popup.menu)
        popup.menuNeedsUpdate(menu)
        XCTAssertEqual(popup.itemTitles, families)
        XCTAssertEqual(popup.titleOfSelectedItem, testMenuFontFamily)
        for item in menu.items {
            let title = try XCTUnwrap(item.attributedTitle)
            let font = try XCTUnwrap(title.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
            let expected = item.title == "System" ? NSFont.systemFont(ofSize: 13)
                : NSFontManager.shared.font(withFamily: item.title, traits: [], weight: 5, size: 13) ?? .systemFont(ofSize: 13)
            XCTAssertEqual(font, expected, item.title)
        }
    }

    func testModelChangesKeepViewsAndTextSizeUpdatesInOneLayout() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let window = mount(panel)
            defer { window.close() }
            let views = descendants(panel)
            let label = try XCTUnwrap(views.compactMap { $0 as? HostLabel }.first { $0.text == "Menu Appearance" })
            let height = label.frame.height
            appearance.theme = "Light"
            trigger.alternateActionMode = .alternateRing
            appearance.fontWeight = "Bold"
            panel.updateHostEnvironment { $0.textScale = 1.5 }
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(views.map(ObjectIdentifier.init), descendants(panel).map(ObjectIdentifier.init))
            XCTAssertTrue(try segment("Light", in: "Menu Theme", panel: panel).isAccessibilitySelected())
            XCTAssertTrue(try segment("Alternate Ring", in: "Alternate Actions", panel: panel).isAccessibilitySelected())
            XCTAssertEqual(try control(AppearanceMenuCapsuleButton.self, label: "Menu Font Weight", in: panel)
                .accessibilityValue() as? String, "Bold")
            XCTAssertEqual(try control(MenuFontPopUpButton.self, in: panel).font?.pointSize, 19.5)
            XCTAssertGreaterThan(label.frame.height, height)
            XCTAssertTrue(views.allSatisfy { !$0.hasAmbiguousLayout })
        }
    }

    func testEditorBridgeAppliesTextSizeInOneLayout() throws {
        let suite = "SpinnetHostTests.AppearanceEditorBridge.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = SettingsWindowController(editor: try makeEditor(), defaults: defaults, openURL: { _ in false })
        defer { controller.close() }
        controller.model.privacy.dismissPermissionGuide()
        controller.select(page: .appearance)

        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let panel = try control(AppearanceSettingsPanelView.self, in: root)
        let typeface = try control(MenuFontPopUpButton.self, in: panel)
        XCTAssertEqual(typeface.font?.pointSize, 13)

        controller.model.appearance.textScale = 1.5
        root.layoutSubtreeIfNeeded()
        XCTAssertTrue(try control(AppearanceSettingsPanelView.self, in: root) === panel)
        XCTAssertTrue(try control(MenuFontPopUpButton.self, in: panel) === typeface)
        XCTAssertEqual(panel.hostEnvironment.textScale, 1.5)
        XCTAssertEqual(typeface.font?.pointSize, 19.5)
    }

    private func makePanel(_ appearance: MenuAppearanceModel, _ trigger: MenuTriggerModel) -> AppearanceSettingsPanelView {
        let panel = AppearanceSettingsPanelView(appearance: appearance, trigger: trigger)
        panel.frame = NSRect(x: 0, y: 0, width: 340, height: 720)
        panel.layoutSubtreeIfNeeded()
        return panel
    }

    private func mount(_ panel: AppearanceSettingsPanelView) -> NSWindow {
        let window = HostWindow(contentRect: panel.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentMinSize = panel.bounds.size
        window.contentView?.addSubview(panel)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func segment(_ title: String, in group: String, panel: NSView) throws -> NSButton {
        let wrapper = try XCTUnwrap(descendants(panel).first { $0.accessibilityLabel() == group })
        let control = try self.control(CapsuleSegmentedControl.self, in: wrapper)
        return try XCTUnwrap(control.subviews.compactMap { $0 as? NSButton }.first { $0.title == title })
    }

    private func control<T: NSView>(_ type: T.Type, label: String? = nil, in root: NSView) throws -> T {
        try XCTUnwrap(descendants(root).compactMap { $0 as? T }.first { label == nil || $0.accessibilityLabel() == label })
    }

    private func descendants(_ root: NSView) -> [NSView] {
        [root] + root.subviews.flatMap(descendants)
    }

    private func mouse(_ type: NSEvent.EventType, on view: NSView, x: CGFloat) throws -> NSEvent {
        let window = try XCTUnwrap(view.window)
        let point = view.convert(NSPoint(x: x, y: view.bounds.midY), to: nil)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func choose(_ title: String, from button: AppearanceMenuCapsuleButton) throws {
        let menu = try XCTUnwrap(button.selectionMenu())
        let item = try XCTUnwrap(menu.item(withTitle: title))
        XCTAssertTrue(menu.items.contains { $0.state == .on })
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }
}
