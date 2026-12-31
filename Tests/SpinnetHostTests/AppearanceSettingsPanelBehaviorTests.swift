import SpinnetTestSupport
import AppKit
import XCTest
@testable import SpinnetHost

@MainActor
final class AppearanceSettingsPanelBehaviorTests: XCTestCase {
    func testControlsEditTheModelsAndHistory() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            try segment("Dark", in: "Menu Theme", panel: panel).performClick(nil)
            XCTAssertEqual(appearance.theme, "Dark")
            let typeface = try control(AppearanceMenuCapsuleButton.self, label: "Menu Font", in: panel)
            let weight = try control(AppearanceMenuCapsuleButton.self, label: "Menu Font Weight", in: panel)
            let size = try control(AppearanceMenuCapsuleButton.self, label: "Menu Font Size", in: panel)
            try segment("Icon Only", in: "Menu Item Names", panel: panel).performClick(nil)
            panel.layoutSubtreeIfNeeded()
            for chooser in [typeface, weight, size] {
                XCTAssertFalse(chooser.isDescendant(of: panel), "The Menu Font shows only while the Menu shows names")
            }
            try segment("Icon and Name", in: "Menu Item Names", panel: panel).performClick(nil)
            panel.layoutSubtreeIfNeeded()
            for chooser in [typeface, weight, size] { XCTAssertTrue(chooser.isDescendant(of: panel)) }

            try choose(testMenuFontFamily, from: typeface)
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
            appearance.undo()
            XCTAssertEqual(appearance.fontSize, "13")
            appearance.redo()
            XCTAssertEqual(appearance.fontSize, "16")
            XCTAssertEqual(appearance.textScale, 1.5)
            XCTAssertTrue(appearance.reducesMotion)
            XCTAssertEqual(trigger.alternateActionMode, .alternateRing)
        }
    }

    func testSliderAdjustmentSnapsAndCreatesOneUndoEntry() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            panel.frame.size.height = 320
            let window = mount(panel)
            defer { window.close() }
            let sliderView = try control(MenuSizeSliderView.self, in: panel)
            let slider = sliderView.nativeSlider
            let travel = sliderView.nativeThumbTravel
            let target = travel.upperBound - (travel.upperBound - travel.lowerBound) * 0.04
            try drag(slider, to: target)
            XCTAssertEqual(appearance.menuSize, "Large")
            XCTAssertTrue(appearance.canUndo)
            appearance.undo()
            XCTAssertEqual(appearance.menuSize, "Medium")
            XCTAssertFalse(appearance.canUndo)
        }
    }

    func testHubSizeSnapsOnlyOnReleaseAndAcceptsPreciseInputIndependently() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let field = try control(NSTextField.self, label: "Hub Size Percentage", in: panel)
            let slider = try control(MenuSizeSliderView.self, in: XCTUnwrap(field.superview))
            XCTAssertEqual(slider.nativeSlider.minValue, 60)
            XCTAssertEqual(slider.nativeSlider.maxValue, 140)
            XCTAssertTrue(slider.nativeSlider.accessibilityPerformIncrement())
            XCTAssertEqual(appearance.hubSize, 105)
            XCTAssertTrue(slider.nativeSlider.accessibilityPerformDecrement())
            XCTAssertEqual(appearance.hubSize, 100)
            for (drag, expected) in [(64.0, 60.0), (95, 95), (96, 100), (136, 140)] {
                slider.onEditingChanged?(true)
                slider.onValueChanged?(drag)
                XCTAssertEqual(appearance.draggedHubSize, drag)
                XCTAssertEqual(field.stringValue, String(Int(drag)))
                slider.onEditingChanged?(false)
                XCTAssertEqual(appearance.hubSize, expected)
            }
            for (input, expected) in [("101.5", 101.5), ("nan", 101.5), ("42", 60), ("201", 140)] {
                field.stringValue = input
                XCTAssertTrue(field.sendAction(field.action, to: field.target))
                XCTAssertEqual(appearance.hubSize, expected)
            }
            XCTAssertEqual(appearance.menuSize, "Medium")
            let menu = try control(MenuSizeSliderView.self, in: panel)
            XCTAssertTrue(menu.nativeSlider.accessibilityPerformIncrement())
            XCTAssertEqual(appearance.menuSize, "105")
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
            XCTAssertTrue(window.finishTestEditing())
            XCTAssertEqual(appearance.menuSize, "125")
            appearance.menuSize = "Small"
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(field.stringValue, "50")
        }
    }

    func testOnlyARealChangeInTheSizeFieldMakesAnUndoStep() throws {
        try withAppearanceModels { appearance, trigger in
            let panel = makePanel(appearance, trigger)
            let window = mount(panel)
            defer { window.close() }
            let field = try control(NSTextField.self, label: "Menu Size Percentage", in: panel)

            @MainActor func edit(_ text: String? = nil) throws {
                XCTAssertTrue(window.makeFirstResponder(field))
                if let text {
                    let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
                    editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
                }
                XCTAssertTrue(window.finishTestEditing())
                window.contentView?.layoutSubtreeIfNeeded()
            }

            XCTAssertTrue(window.makeFirstResponder(nil))
            appearance.theme = "Dark"
            appearance.undo()
            for text in [nil, "100"] {
                try edit(text)
                XCTAssertEqual(appearance.menuSize, "Medium")
                XCTAssertFalse(appearance.canUndo, "The size did not change")
                XCTAssertTrue(appearance.canRedo, "The undone theme can still come back")
            }

            try edit("120")
            XCTAssertFalse(appearance.canRedo)
            try edit("100")
            XCTAssertEqual(appearance.menuSize, "100")
            appearance.undo()
            XCTAssertEqual(appearance.menuSize, "120")
            appearance.undo()
            XCTAssertEqual(appearance.menuSize, "Medium")
            XCTAssertFalse(appearance.canUndo, "Each change made one step")
        }
    }

    func testNativeSliderArrowStepsCanBeUndoneIndividually() throws {
        try withAppearanceModels { appearance, trigger in
            appearance.menuSize = "110"
            let panel = makePanel(appearance, trigger)
            let window = mount(panel)
            defer { window.close() }
            window.makeKeyAndOrderFront(nil)
            let slider = try control(MenuSizeSliderView.self, in: panel).nativeSlider
            slider.scrollToVisible(slider.bounds)
            XCTAssertTrue(window.makeFirstResponder(slider))
            @MainActor func rightArrow(_ type: NSEvent.EventType) throws -> NSEvent {
                try XCTUnwrap(NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [.numericPad, .function], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "\u{F703}",
                    charactersIgnoringModifiers: "\u{F703}", isARepeat: false, keyCode: 124))
            }

            for value in ["115", "120"] {
                slider.keyDown(with: try rightArrow(.keyDown))
                slider.keyUp(with: try rightArrow(.keyUp))
                XCTAssertEqual(appearance.menuSize, value)
            }
            for value in ["115", "110", "Medium"] {
                appearance.undo()
                XCTAssertEqual(appearance.menuSize, value)
            }
            XCTAssertFalse(appearance.canUndo)
        }
    }

    func testPressingTheSliderWithoutMovingItMakesNoUndoStep() throws {
        try withAppearanceModels { appearance, trigger in
            appearance.menuSize = "100"
            appearance.theme = "Dark"
            appearance.undo()
            let panel = makePanel(appearance, trigger)
            let slider = try control(MenuSizeSliderView.self, in: panel)
            slider.onEditingChanged?(true)
            slider.onValueChanged?(100)
            slider.onEditingChanged?(false)
            XCTAssertEqual(appearance.menuSize, "100")
            XCTAssertTrue(appearance.canRedo)

            slider.onEditingChanged?(true)
            slider.onValueChanged?(130)
            slider.onEditingChanged?(false)
            XCTAssertEqual(appearance.menuSize, "130")
            appearance.undo()
            XCTAssertEqual(appearance.menuSize, "100")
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
        var asked = 0
        let popup = AppearanceMenuCapsuleButton(label: "Menu Font", titles: families, selectedIndex: 0, onSelect: { _ in })
        popup.preview = { asked += 1; return MenuFontPreview.title(families[$0]) }
        popup.selectedIndex = try XCTUnwrap(families.firstIndex(of: testMenuFontFamily))
        XCTAssertEqual(popup.accessibilityValue() as? String, testMenuFontFamily)
        XCTAssertEqual(asked, 0)
        let menu = try XCTUnwrap(popup.selectionMenu())
        XCTAssertEqual(menu.items.map(\.title), families)
        XCTAssertEqual(menu.items.first { $0.state == .on }?.title, testMenuFontFamily)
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
            let label = try XCTUnwrap(views.compactMap { $0 as? HostLabel }.first { $0.text == "Menu Theme" })
            let height = label.frame.height
            let chooserHeight = try control(AppearanceMenuCapsuleButton.self, label: "Menu Font", in: panel).frame.height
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
            XCTAssertGreaterThan(try control(AppearanceMenuCapsuleButton.self, label: "Menu Font", in: panel).frame.height, chooserHeight)
            XCTAssertGreaterThan(label.frame.height, height)
            XCTAssertTrue(views.allSatisfy { !$0.hasAmbiguousLayout })
        }
    }

    func testEditorBridgeAppliesTextSizeInOneLayout() throws {
        let suite = TestDefaults.suite("SpinnetHostTests.AppearanceEditorBridge")
        let defaults = TestDefaults.open(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = SettingsWindowController(editor: try makeEditor(), defaults: defaults, openURL: { _ in false })
        defer { controller.close() }
        controller.select(page: .appearance)

        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let panel = try control(AppearanceSettingsPanelView.self, in: root)
        let typeface = try control(AppearanceMenuCapsuleButton.self, label: "Menu Font", in: panel)
        let height = typeface.intrinsicContentSize.height

        controller.model.appearance.textScale = 1.5
        root.layoutSubtreeIfNeeded()
        XCTAssertTrue(try control(AppearanceSettingsPanelView.self, in: root) === panel)
        XCTAssertTrue(try control(AppearanceMenuCapsuleButton.self, label: "Menu Font", in: panel) === typeface)
        XCTAssertEqual(panel.hostEnvironment.textScale, 1.5)
        XCTAssertGreaterThan(typeface.intrinsicContentSize.height, height)
    }

    private func makePanel(_ appearance: MenuAppearanceModel, _ trigger: MenuTriggerModel) -> AppearanceSettingsPanelView {
        let panel = AppearanceSettingsPanelView(appearance: appearance, trigger: trigger)
        panel.frame = NSRect(x: 0, y: 0, width: 392, height: 738)
        panel.layoutSubtreeIfNeeded()
        return panel
    }

    private func mount(_ panel: AppearanceSettingsPanelView) -> NSWindow {
        let window = makeKeyboardWindow(size: panel.frame.size)
        window.contentMinSize = panel.bounds.size
        window.contentView?.addSubview(panel)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func segment(_ title: String, in group: String, panel: NSView) throws -> NSButton {
        let wrapper = try XCTUnwrap(descendants(panel).first { $0.accessibilityLabel() == group })
        return try XCTUnwrap(descendants(wrapper).compactMap { $0 as? NSButton }.first { $0.title == title })
    }

    private func control<T: NSView>(_ type: T.Type, label: String? = nil, in root: NSView) throws -> T {
        try XCTUnwrap(descendants(root).compactMap { $0 as? T }.first { label == nil || $0.accessibilityLabel() == label })
    }

    private func descendants(_ root: NSView) -> [NSView] {
        [root] + root.subviews.flatMap(descendants)
    }

    private func choose(_ title: String, from button: AppearanceMenuCapsuleButton) throws {
        let menu = try XCTUnwrap(button.selectionMenu())
        let item = try XCTUnwrap(menu.item(withTitle: title))
        XCTAssertTrue(menu.items.contains { $0.state == .on })
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }
}
