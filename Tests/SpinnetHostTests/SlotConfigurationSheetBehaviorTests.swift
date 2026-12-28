import AppKit
import Carbon
import SpinnetCore
import SpinnetTestSupport
import XCTest
import SpinnetWindowing
@testable import SpinnetHost

@MainActor
final class SlotConfigurationSheetBehaviorTests: XCTestCase {
    func testChooseIconOpensThePicker() throws {
        let picker = MenuItemIconPickerView(icon: nil, defaultIcon: MenuItemIcon(symbolName: "star"), onChange: { _, _ in })
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView?.addSubview(picker)
        picker.frame = NSRect(origin: NSPoint(x: 40, y: 80), size: picker.intrinsicContentSize)
        window.orderFront(nil)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        try find(PluginLibraryButton.self, in: picker).actionHandler()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let popover = try XCTUnwrap(NSApp.windows.first { !before.contains(ObjectIdentifier($0)) && $0.isVisible })
        let content = try XCTUnwrap(popover.contentView)
        let star = try find(NSButton.self, in: content) { $0.accessibilityLabel() == "star" }
        XCTAssertGreaterThan(star.convert(star.bounds, to: nil).width, 30)
        XCTAssertTrue(NSRect(origin: .zero, size: popover.frame.size).contains(star.convert(star.bounds, to: nil)))
    }

    func testSheetCheckBoxHeightAndBaselineFollowThePixelGrid() throws {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let pixels = window.backingScaleFactor
        for scale: CGFloat in [1, 1.5] {
            let title = "Use Plugin Setting (> )"
            let checkBox = PluginSheetCheckBox(title)
            window.contentView?.addSubview(checkBox)
            checkBox.updateHostEnvironment { $0.textScale = scale }
            let expectedHeight: CGFloat = scale == 1 ? checkBox.pixelRounded(16.5, .down) : 24
            XCTAssertEqual(checkBox.size(forWidth: 400).height, expectedHeight,
                           "scale \(scale) at \(pixels)x")

            let label = HostLabel("Prefix")
            let rowCheckBox = PluginSheetCheckBox(title)
            rowCheckBox.baselineFollowsTitle = true
            let row = PluginSheetRow([(label, .fixed(118)), (rowCheckBox, .remaining)], spacing: 12, baselineAligned: true)
            window.contentView?.addSubview(row)
            row.updateHostEnvironment { $0.textScale = scale }
            row.frame = NSRect(origin: .zero, size: row.size(forWidth: 400))
            row.layoutSubtreeIfNeeded()
            XCTAssertEqual(rowCheckBox.frame.minY, label.frame.minY, "scale \(scale) at \(pixels)x")
        }
    }

    func testAPluginWithOneActionShowsNoActionsToChoose() throws {
        func sections(_ editor: HostConfigurationEditor, _ privacy: PrivacyPermissionsModel) -> (actions: Bool, parameters: Bool) {
            let controller = SlotConfigurationSheetViewController(editor: editor, slotIndex: 0, permissionModel: privacy, onSaved: { _ in })
            let views = descendants(of: controller.view)
            return (views.contains { $0 is SlotActionSelectionView }, views.contains { $0 is SlotActionParametersView })
        }
        let one = try SlotSheetFixtures.simpleSheet()
        XCTAssertFalse(sections(one.editor, one.privacy).actions)
        XCTAssertFalse(sections(one.editor, one.privacy).parameters)
        let overriding = try SlotSheetFixtures.settingsOverrideSheet()
        XCTAssertTrue(sections(overriding.editor, overriding.privacy).parameters, "Its Plugin Settings can be overridden")
    }

    func testTheSheetIsAsTallAsItsContents() throws {
        struct Refusal: LocalizedError { var errorDescription: String? { "Not saved" } }
        let fixture = try SlotSheetFixtures.simpleSheet()
        let controller = SlotConfigurationSheetViewController(editor: fixture.editor, slotIndex: 0, onSaved: { _ in throw Refusal() })
        let window = HostWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        func isWhole(line: UInt = #line) throws {
            controller.view.layoutSubtreeIfNeeded()
            let scroll = try find(HostScrollView.self, in: content)
            let document = try XCTUnwrap(scroll.documentView)
            XCTAssertEqual(controller.view.frame.height, content.fittingSheetSize.height, accuracy: 0.5, line: line)
            let shown = scroll.isHidden ? 0 : scroll.frame.height
            XCTAssertEqual(shown, document.frame.height, accuracy: 1, "No empty space and nothing to scroll", line: line)
        }
        try isWhole()
        let opened = controller.view.frame.height
        XCTAssertLessThan(opened, HostStyle.Settings.configurationSheetSize.height / 2)

        try findButton("Save", in: content).performClick(nil)
        waitForWindowState { controller.view.frame.height > opened }
        XCTAssertGreaterThan(controller.view.frame.height, opened, "The reason stands in a taller sheet")
        try isWhole()
    }

    func testALongSheetKeepsItsTitleAndButtonsClearOfTheScrollingContent() throws {
        let fixture = try SlotSheetFixtures.keyedFieldsSheet()
        let controller = SlotConfigurationSheetViewController(editor: fixture.editor, slotIndex: 0,
                                                              permissionModel: fixture.privacy, onSaved: { _ in })
        let window = HostWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        controller.view.layoutSubtreeIfNeeded()
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        let scroll = try find(HostScrollView.self, in: content)
        let header = try find(SlotConfigurationHeaderView.self, in: content)
        let save = try findButton("Save", in: content)
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertGreaterThan(document.frame.height, scroll.frame.height)
        XCTAssertTrue(scroll.fadesEdges)
        let gap = HostStyle.Settings.configurationStackGap

        for offset in [0, document.frame.height - scroll.frame.height] {
            document.scroll(NSPoint(x: 0, y: offset))
            XCTAssertEqual(header.convert(header.bounds, to: content).maxY + gap, scroll.frame.minY, accuracy: 1)
            XCTAssertEqual(scroll.frame.maxY + gap, save.convert(save.bounds, to: content).minY, accuracy: 1)
        }
    }

    func testEveryAlternateActionShowsItsOwnIcon() throws {
        let commands = [("a", "keyboard"), ("b", "photo"), ("c", nil)].map { id, symbol in
            CommandDeclaration(id: CommandID(id), title: id, execution: .javascript, script: "run.js", icon: symbol.map { .symbol($0) })
        }
        let manifest = try PluginManifest(id: PluginID("com.example.icons"), name: "Icons", version: "1.0.0",
                                          icon: .symbol("globe"), commands: commands)
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: FileManager.default.temporaryDirectory, manifest: manifest))
        let action = try ActionConfiguration(id: ActionID("a"), pluginID: manifest.id, command: commands[0], input: .null)
        let item = try MenuItemConfiguration(primaryActionID: action.id, alternateActionIDs: [])
        let editor = HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(
            actions: [action], menu: MenuConfiguration(slots: [.occupied(item)] + Array(repeating: .empty, count: 7))))
        let controller = SlotConfigurationSheetViewController(editor: editor, slotIndex: 0, onSaved: { _ in })
        let window = HostWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        controller.view.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let icons = all(try find(SlotActionSelectionView.self, in: controller.view)).compactMap { $0 as? NSImageView }
        let expected = ["photo", "globe"].map {
            MenuItemIcon(symbolName: $0).menuImage(side: NSMenuItem.iconSide, appearance: controller.view.effectiveAppearance)?.tiffRepresentation
        }
        XCTAssertEqual(icons.map { $0.image?.tiffRepresentation }, expected, "Its own symbol, or its Plugin's")
        for icon in icons { XCTAssertEqual(icon.frame.width, NSMenuItem.iconSide) }
    }

    func testMenuEditorPresentsSlotSheetAndOnlySavePersists() throws {
        let fixture = try SlotSheetFixtures.simpleSheet()
        let before = fixture.editor.configuration
        let settings = SettingsWindowController(editor: fixture.editor, defaults: try SlotSheetFixtures.defaults())
        settings.present()
        defer { settings.close() }
        let window = try XCTUnwrap(settings.window)
        var writes: [HostConfiguration] = []
        settings.persistConfiguration = { writes.append($0) }

        func open(line: UInt = #line) throws -> (NSWindow, SlotConfigurationSheetContentView) {
            let menu = try find(RadialMenuView.self, in: try XCTUnwrap(window.contentView)) { $0.onEditorEditRequested != nil }
            try XCTUnwrap(menu.onEditorEditRequested)(0)
            XCTAssertEqual(settings.model.menuEditor.editingMenuIndex, 0, line: line)
            window.contentView?.layoutSubtreeIfNeeded()
            waitForWindowState { attachedSheet(to: window) != nil }
            let sheet = try XCTUnwrap(attachedSheet(to: window), line: line)
            let controller = try XCTUnwrap(sheet.contentViewController as? SlotConfigurationSheetViewController)
            controller.view.layoutSubtreeIfNeeded()
            return (sheet, try find(SlotConfigurationSheetContentView.self, in: controller.view))
        }

        let (first, firstContent) = try open()
        try edit(try alias(in: firstContent), value: "Abandoned")
        try findButton("Cancel", in: firstContent).performClick(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        waitForWindowState { attachedSheet(to: window) == nil }
        XCTAssertNil(settings.model.menuEditor.editingMenuIndex)
        XCTAssertTrue(writes.isEmpty)
        XCTAssertEqual(fixture.editor.configuration, before)
        XCTAssertNil(first.sheetParent)

        let (second, secondContent) = try open()
        try edit(try alias(in: secondContent), value: "Also abandoned")
        second.sendEvent(try key("\u{1b}", code: kVK_Escape, window: second))
        window.contentView?.layoutSubtreeIfNeeded()
        waitForWindowState { attachedSheet(to: window) == nil }
        XCTAssertNil(settings.model.menuEditor.editingMenuIndex)
        XCTAssertTrue(writes.isEmpty)

        let (sheet, content) = try open()
        try edit(try alias(in: content), value: "  My task  ")
        let expected = MenuItemConfigurationDraft(editor: fixture.editor, slotIndex: 0)
        expected.alias = "  My task  "
        XCTAssertEqual(fixture.editor.configuration, before)
        let save = try findButton("Save", in: content)
        XCTAssertTrue(save.isEnabled)
        XCTAssertFalse(save.frame.isEmpty)
        XCTAssertTrue(sheet.defaultButtonCell === save.cell)
        XCTAssertTrue(save.performKeyEquivalent(with: try key("\r", code: kVK_Return, window: sheet)))
        XCTAssertEqual(writes, [try expected.makeConfiguration()])
        XCTAssertEqual(fixture.editor.configuration, writes.last)
        XCTAssertNil(settings.model.menuEditor.editingMenuIndex)
    }

    func testSavePersistsTheEditedMenuItemThroughTheModel() throws {
        let fixture = try SlotSheetFixtures.simpleSheet()
        let model = SettingsWindowModel(editor: fixture.editor, metadata: .current, defaults: try SlotSheetFixtures.defaults())
        model.menuEditor.requestEdit(at: 0)
        let controller = SlotConfigurationSheetViewController(model: model)
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        let before = fixture.editor.configuration
        var writes: [HostConfiguration] = []
        model.menuEditor.persistConfiguration = { writes.append($0) }
        try edit(try alias(in: content), value: "  Renamed  ")
        XCTAssertEqual(fixture.editor.configuration, before)
        let expected = MenuItemConfigurationDraft(editor: fixture.editor, slotIndex: 0)
        expected.alias = "  Renamed  "
        try findButton("Save", in: content).performClick(nil)
        XCTAssertEqual(writes, [try expected.makeConfiguration()])
        XCTAssertEqual(fixture.editor.configuration, writes.last)
        XCTAssertNil(model.menuEditor.editingMenuIndex)
    }

    func testSettingUpAPresetInANewSlotAddsTheSlotOnSave() throws {
        let registry = PluginRegistry()
        let openApplication = try OfficialPluginFixtures.named("Open Application")
        try registry.register(openApplication)
        let editor = try MenuEditorModelTests.makeEditor(slots: 2, registry: registry)
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: try SlotSheetFixtures.defaults())
        XCTAssertFalse(model.menuEditor.insertPreset(pluginID: openApplication.manifest.id.rawValue, at: 2))
        let controller = SlotConfigurationSheetViewController(model: model)
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        XCTAssertEqual(content.draft.pluginID, openApplication.manifest.id)

        content.draft.setInputText("/System/Applications/TextEdit.app", for: openApplication.manifest.commands[0].id)
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(editor.configuration.menu.slots.count, 2)
        try findButton("Save", in: content).performClick(nil)

        XCTAssertEqual(editor.configuration.menu.slots.count, 3)
        XCTAssertNotNil(editor.configuration.menu.slots.last?.item)
        XCTAssertNil(model.menuEditor.editingMenuIndex)
    }

    func testDisabledSaveRejectsReturn() throws {
        let fixture = try SlotSheetFixtures.simpleSheet()
        var saves = 0
        let controller = SlotConfigurationSheetViewController(editor: fixture.editor, slotIndex: 0,
                                                              onSaved: { _ in saves += 1 })
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        content.draft.primaryCommandID = CommandID("missing")
        content.layoutSubtreeIfNeeded()
        let save = try findButton("Save", in: content)
        XCTAssertFalse(save.isEnabled)
        XCTAssertFalse(save.performKeyEquivalent(with: try key("\r", code: kVK_Return)))
        save.performClick(nil)
        XCTAssertEqual(saves, 0)
    }

    func testPluginSettingsAreNotOfferedWithoutAny() throws {
        for (fields, offered) in [([], false), ([CommandConfigurationField(kind: .text, title: "Name", key: "name")], true)] {
            let fixture = try SlotSheetFixtures.simpleSheet(settings: fields)
            let controller = SlotConfigurationSheetViewController(editor: fixture.editor, slotIndex: 0, permissionModel: fixture.privacy,
                                                                  onSaved: { _ in }, onOpenPluginSettings: { _ in })
            XCTAssertEqual(descendants(of: controller.view).contains { ($0 as? NSButton)?.title == "Plugin Settings" }, offered)
        }
    }

    func testPluginSettingsReturnsToTheSameDraft() throws {
        let fixture = try SlotSheetFixtures.simpleSheet(settings: [.init(kind: .text, title: "Name", key: "name")])
        let settings = SettingsWindowController(editor: fixture.editor, defaults: try SlotSheetFixtures.defaults())
        settings.present()
        defer { settings.close() }
        let window = try XCTUnwrap(settings.window)
        settings.model.menuEditor.requestEdit(at: 0)
        XCTAssertEqual(settings.model.menuEditor.editingMenuIndex, 0)
        window.contentView?.layoutSubtreeIfNeeded()
        waitForWindowState { attachedSheet(to: window) != nil }
        let sheet = try XCTUnwrap(attachedSheet(to: window))
        let controller = try XCTUnwrap(sheet.contentViewController)
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        try edit(try alias(in: content), value: "Still editing")
        try findButton("Plugin Settings", in: content).performClick(nil)
        waitForWindowState { attachedSheet(to: sheet) != nil }
        let settingsSheet = try XCTUnwrap(attachedSheet(to: sheet))
        let settingsController = try XCTUnwrap(settingsSheet.contentViewController as? PluginSettingsSheetViewController)
        try findButton("Done", in: settingsController.view).performClick(nil)
        waitForWindowState { settingsSheet.sheetParent == nil }
        XCTAssertNil(settingsSheet.sheetParent)
        XCTAssertTrue(attachedSheet(to: window) === sheet)
        XCTAssertEqual(content.draft.alias, "Still editing")
        XCTAssertNil(settings.model.privacy.pluginSettingsManifest)
    }

    func testKeyedFieldsAndActionSelectionEditOnlyTheDraft() throws {
        let fixture = try SlotSheetFixtures.keyedFieldsSheet()
        let before = fixture.editor.configuration
        var saved: MenuItemSaveDraft?
        let controller = SlotConfigurationSheetViewController(editor: fixture.editor, slotIndex: 0, onSaved: { saved = $0 })
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        content.layoutSubtreeIfNeeded()
        let command = content.draft.primaryCommandID

        try edit(try textField("Enter text", in: content), value: "Changed label")
        let editor = try find(ConfigurationTextEditorView.self, in: content)
        editor.textView.string = "Changed notes"
        editor.textView.delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: editor.textView))
        try edit(try textField("Folder", in: content), value: "/private/tmp")
        try edit(try textField("File", in: content), value: "/tmp/test-file")
        try edit(try find(NSSecureTextField.self, in: content), value: "Typed secret")
        let toggle = try find(NSSwitch.self, in: content)
        toggle.state = .off
        try sendAction(toggle)
        let choice = try find(PluginSheetPopUp.self, in: content) { $0.spokenTitle == "Mode" }
        choice.selectItem(withTitle: "Careful")
        try sendAction(choice)

        XCTAssertEqual(content.draft.fieldValue("label", for: command), .string("Changed label"))
        XCTAssertEqual(content.draft.fieldValue("notes", for: command), .string("Changed notes"))
        XCTAssertEqual(content.draft.fieldValue("folder", for: command), .string("/private/tmp"))
        XCTAssertEqual(content.draft.fieldValue("file", for: command), .string("/tmp/test-file"))
        XCTAssertEqual(content.draft.fieldValue("api_key", for: command), .string("main"))
        XCTAssertEqual(content.draft.fieldValue("verbose", for: command), .bool(false))
        XCTAssertEqual(content.draft.fieldValue("mode", for: command), .string("Careful"))
        XCTAssertEqual(fixture.editor.configuration, before)
        try findButton("Save", in: content).performClick(nil)
        XCTAssertEqual(saved?.secrets, ["main": "Typed secret"])
        XCTAssertEqual(saved?.configuration, try content.draft.makeConfiguration())

        let primary = try find(PluginSheetPopUp.self, in: content) { $0.spokenTitle == "Primary Action" }
        primary.selectItem(withTitle: "Secondary")
        try sendAction(primary)
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(content.draft.selectedCommands.first?.title, "Secondary")
        XCTAssertEqual(try alias(in: content).placeholderString, "Secondary")

        let picker = try find(MenuItemIconPickerView.self, in: content)
        let panel = picker.makePanel()
        panel.layoutSubtreeIfNeeded()
        try find(NSButton.self, in: panel) { $0.accessibilityLabel() == "star" }.performClick(nil)
        XCTAssertEqual(content.draft.ownIcon, .lucide("star"))
        try find(NSButton.self, in: panel) { $0.accessibilityLabel() == "Teal" }.performClick(nil)
        XCTAssertEqual(content.draft.iconColor, .teal)
        XCTAssertEqual(try content.draft.makeConfiguration().menu.slots[0].item?.iconColor, .teal)
        content.layoutSubtreeIfNeeded()
        try findButton("Reset Icon and Color", in: panel).performClick(nil)
        XCTAssertNil(content.draft.ownIcon)
        XCTAssertNil(content.draft.iconColor)
        XCTAssertEqual(fixture.editor.configuration, before)
        assertUnambiguous(in: content)
    }

    func testEndpointConsentFollowsTheConfiguredHost() throws {
        let fixture = try SlotSheetFixtures.endpointConsentSheet()
        var saved: MenuItemSaveDraft?
        let controller = SlotConfigurationSheetViewController(
            editor: fixture.editor, slotIndex: 0, permissionModel: fixture.privacy,
            onSaved: { saved = $0 }
        )
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        let check = try find(PluginSheetCheckBox.self, in: try find(EndpointConsentBoxView.self, in: content))
        check.performClick(nil)
        XCTAssertEqual(check.state, .on)
        let field = try find(ConfigurationTextFieldView.self, in: content) { $0.stringValue == "https://self.example.org/v1" }
        try edit(field, value: "https://other.example.org/v1")
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(check.state, .off)
        XCTAssertTrue(check.title.contains("other.example.org"))
        check.performClick(nil)
        try findButton("Save", in: content).performClick(nil)
        XCTAssertEqual(saved?.consent?.newHosts, ["other.example.org"])
        XCTAssertTrue(saved?.allowedHosts.contains("other.example.org") == true)
    }

    func testShortcutAndServiceNamesAndManualShortcutEditTheDraft() throws {
        let fixture = try SlotSheetFixtures.singleFieldsSheet()
        let controller = SlotConfigurationSheetViewController(editor: fixture.editor, slotIndex: 0, onSaved: { _ in })
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        try edit(try textField("Shortcut name", in: content), value: "Evening Routine")
        try edit(try textField("Service name", in: content), value: "Text/Summarize")
        XCTAssertEqual(content.draft.inputText(for: CommandID("single.shortcut")), "Evening Routine")
        XCTAssertEqual(content.draft.inputText(for: CommandID("single.service")), "Text/Summarize")

        let editor = try find(KeyboardShortcutEditorView.self, in: content)
        let command = CommandID("single.hotkey")
        editor.recorder.keyDown(with: try key("\u{7f}", code: kVK_Delete))
        XCTAssertNil(content.draft.keyboardShortcut(for: command))
        try findButton("Choose Manually", in: editor).performClick(nil)
        let set = try findButton("Set Shortcut", in: editor)
        XCTAssertFalse(set.isEnabled)
        try findButton("Option", in: editor).performClick(nil)
        XCTAssertTrue(set.isEnabled)
        let keys = try find(PluginSheetPopUp.self, in: editor)
        keys.selectItem(withTitle: "K")
        try sendAction(keys)
        set.performClick(nil)
        XCTAssertEqual(content.draft.keyboardShortcut(for: command), MenuKeyboardShortcut(manualText: "⌥K"))

        editor.recorder.mouseDown(with: try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        XCTAssertTrue(editor.recorder.performKeyEquivalent(with: try key("h", code: kVK_ANSI_H, modifiers: .command)))
        XCTAssertEqual(content.draft.keyboardShortcut(for: command), MenuKeyboardShortcut(manualText: "⌘H"))
    }

    func testUpdatingTheDraftKeepsTheFieldEditorAndMarkedText() throws {
        let fixture = try SlotSheetFixtures.keyedFieldsSheet()
        let controller = SlotConfigurationSheetViewController(editor: fixture.editor, slotIndex: 0, onSaved: { _ in })
        let window = HostWindow(contentViewController: controller)
        defer { window.close() }
        let content = try find(SlotConfigurationSheetContentView.self, in: controller.view)
        content.layoutSubtreeIfNeeded()
        let alias = try alias(in: content)
        let text = try textField("Enter text", in: content)
        let notes = try find(ConfigurationTextEditorView.self, in: content)
        window.recalculateKeyViewLoop()
        XCTAssertTrue(window.makeFirstResponder(alias))
        let fieldEditor = try XCTUnwrap(alias.currentEditor() as? NSTextView)
        fieldEditor.string = "Typing"
        content.draft.ownIcon = "star"
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(fieldEditor.string, "Typing")
        XCTAssertTrue(alias.currentEditor() === fieldEditor)

        fieldEditor.setMarkedText("文", selectedRange: NSRange(location: 1, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(fieldEditor.hasMarkedText())
        let composition = fieldEditor.string
        content.draft.alias = "External"
        content.layoutSubtreeIfNeeded()
        XCTAssertEqual(fieldEditor.string, composition)
        XCTAssertTrue(fieldEditor.hasMarkedText())

        fieldEditor.unmarkText()
        let folder = try textField("Folder", in: content)
        let file = try textField("File", in: content)
        let secret = try find(NSSecureTextField.self, in: content)
        XCTAssertTrue(window.makeFirstResponder(text))
        window.selectKeyView(following: text)
        XCTAssertTrue(window.firstResponder === notes.textView)
        XCTAssertTrue(notes.textView.delegate?.textView?(notes.textView, doCommandBy: #selector(NSResponder.insertTab(_:))) == true)
        XCTAssertTrue(window.firstResponder === folder.currentEditor() || window.firstResponder === folder)
        func stepToField(_ target: NSTextField, from start: NSView) {
            var current: NSView = start
            for _ in 0..<8 {
                window.selectKeyView(following: current)
                if window.firstResponder === target.currentEditor() || window.firstResponder === target { return }
                guard let next = window.firstResponder as? NSView else { break }
                current = next
            }
            XCTFail("Tab did not reach \(target.placeholderString ?? "field")")
        }
        XCTAssertTrue(file.isHidden)
        stepToField(secret, from: folder)
    }

    private func attachedSheet(to parent: NSWindow) -> NSWindow? {
        // Offscreen AppKit still sets sheetParent even when attachedSheet
        // cannot report a sheet on a display.
        NSApp.windows.first { $0.sheetParent === parent }
    }

    private func waitForWindowState(_ arrived: () -> Bool) {
        // The first sheet waits for the window's first drawing, which takes
        // longer while other test processes run.
        let deadline = Date().addingTimeInterval(5)
        while !arrived() && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func alias(in root: NSView) throws -> NSTextField {
        try find(NSTextField.self, in: root) { $0.accessibilityLabel() == "Menu Item Alias" }
    }

    private func textField(_ placeholder: String, in root: NSView) throws -> NSTextField {
        try find(NSTextField.self, in: root) { $0.placeholderString == placeholder }
    }

    private func findButton(_ title: String, in root: NSView) throws -> NSButton {
        try find(NSButton.self, in: root) { $0.title == title }
    }

    private func find<T: NSView>(_ type: T.Type, in root: NSView, where predicate: (T) -> Bool = { _ in true },
                                file: StaticString = #filePath, line: UInt = #line) throws -> T {
        try XCTUnwrap(descendants(of: root).compactMap { $0 as? T }.first(where: predicate), file: file, line: line)
    }

    private func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private func assertUnambiguous(in root: NSView) {
        for view in descendants(of: root) {
            XCTAssertFalse(view.hasAmbiguousLayout, "\(type(of: view)) has ambiguous layout")
        }
    }

    private func edit(_ field: NSTextField, value: String) throws {
        field.stringValue = value
        let delegate = try XCTUnwrap(field.delegate)
        delegate.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
    }

    private func sendAction(_ control: NSControl) throws {
        XCTAssertTrue(control.sendAction(try XCTUnwrap(control.action), to: control.target))
    }

    private func key(_ characters: String, code: Int, window: NSWindow? = nil,
                     modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window?.windowNumber ?? 0, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code)))
    }
}
