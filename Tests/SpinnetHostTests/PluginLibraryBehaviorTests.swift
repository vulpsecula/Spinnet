import AppKit
import SpinnetWindowing
@testable import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginLibraryBehaviorTests: XCTestCase {
    /// The options button opens a menu of actions, so it shows dotsThree.
    func testTheOptionsButtonShowsDotsThree() {
        XCTAssertEqual(PluginLibrarySearchRowView().options.icon, .dotsThree)
    }

    func testSearchAndTabFollowPanelAndModel() throws {
        let editor = try makeEditor()
        var tab = PluginLibraryPresentation.Tab.library
        var queries: [String] = []
        func inputs() -> PluginLibraryPanelView.Inputs {
            fixturePanelInputs(editor: editor, tab: tab, repositories: repositories, presets: { query, _ in
                queries.append(query)
                return []
            }, selectTab: { tab = $0 })
        }
        let repositories = fixtureRepositories()
        let panel = PluginLibraryPanelView(inputs: inputs())
        let window = mount(panel)
        defer { window.close() }
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40))
        XCTAssertTrue(panel.performKeyEquivalent(with: key))
        XCTAssertNotNil(panel.searchRow.field.currentEditor())
        panel.searchRow.field.stringValue = "clip"
        panel.searchRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        panel.layoutSubtreeIfNeeded()
        XCTAssertEqual(queries.last, "clip")
        _ = window.makeFirstResponder(nil)

        let marketplace = try XCTUnwrap(button("Marketplace", in: panel))
        marketplace.performClick(nil)
        XCTAssertEqual(tab, .marketplace)
        XCTAssertEqual(panel.tab, .marketplace)
        XCTAssertEqual(panel.searchText, "")
        XCTAssertEqual(panel.searchRow.field.stringValue, "")
        tab = .library
        panel.update(inputs())
        XCTAssertEqual(panel.tab, .library)
    }

    func testEditorBridgeSynchronizesTheSettingsModel() throws {
        let name = "test-library-bridge.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let controller = SettingsWindowController(editor: try makeEditor(), defaults: defaults)
        defer { controller.close() }
        let repositories = controller.model.pluginRepositories
        repositories.listReleases = { _, _ in PluginRepositoryListing(plugins: [], isTruncated: false) }
        repositories.runListingInBackground = { $0() }
        repositories.deliver = { $0() }
        controller.select(page: .menu)
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let panel = try XCTUnwrap(descendant(PluginLibraryPanelView.self, in: root))
        XCTAssertEqual(panel.tab, .library)
        XCTAssertEqual(panel.accessibilityLabel(), localized("Plugin Library"))
        try XCTUnwrap(button("Marketplace", in: panel)).performClick(nil)
        XCTAssertEqual(controller.model.pluginsPanelTab, .marketplace)
        controller.model.pluginsPanelTab = .library
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        root.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.tab, .library)
    }

    func testMarketplaceDetailsStayOpenWhenTheEditorRefreshesPlugins() throws {
        let editor = try makeEditor()
        let controller = SettingsWindowController(editor: editor)
        defer { controller.close() }
        let repositories = controller.model.pluginRepositories
        repositories.listReleases = { _, _ in
            PluginRepositoryListing(plugins: [
                PublishedPlugin(id: PluginID("com.example.plugin"), releaseTitle: "Fixture Plugin", version: "1.0.0")
            ], isTruncated: false)
        }
        repositories.runListingInBackground = { $0() }
        repositories.deliver = { $0() }
        controller.select(page: .menu)
        controller.model.pluginsPanelTab = .marketplace
        let root = try XCTUnwrap(controller.window?.contentView)
        root.layoutSubtreeIfNeeded()
        let panel = try XCTUnwrap(descendant(PluginLibraryPanelView.self, in: root))
        try XCTUnwrap(button("Fixture Plugin details", in: panel)).performClick(nil)
        controller.model.menuEditor.configurationDidChange(editor.configuration, alreadyPersisted: true)
        root.layoutSubtreeIfNeeded()
        XCTAssertTrue(descendant(PluginLibraryPanelView.self, in: root) === panel)
        XCTAssertNotNil(descendant(MarketplaceDetailsView.self, in: panel))
        try XCTUnwrap(button("Library", in: panel)).performClick(nil)
        XCTAssertNil(descendant(MarketplaceDetailsView.self, in: panel))
    }

    func testContextMenuCallbacksAndAvailability() throws {
        let preset = fixturePreset()
        var called: [String] = []
        let row = PluginLibraryRowView(preset: preset, version: "1", place: "Not in Menu", source: "Local file",
                                       updates: nil, help: "Help", canFillSelectedSlot: true,
                                       onFill: { called.append("fill") }, onSettings: { called.append("settings") },
                                       onRemove: { called.append("remove") })
        let menu = row.contextMenu()
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "-" : $0.title },
                       ["Add to Selected Slot", "-", "Plugin Settings…", "-", "Remove…"])
        for index in [0, 2, 4] {
            XCTAssertTrue(menu.items[index].isEnabled)
            menu.performActionForItem(at: index)
        }
        XCTAssertEqual(called, ["fill", "settings", "remove"])
        let unavailable = PluginLibraryRowView(preset: fixturePreset(reason: .externalAppMissing("Fixture")), version: "1",
                                               place: "Not in Menu", source: "Local file", updates: nil, help: "Help",
                                               canFillSelectedSlot: false, onFill: {}, onSettings: {}, onRemove: {})
        XCTAssertEqual(unavailable.contextMenu().items.map { $0.isSeparatorItem ? "-" : $0.title },
                       ["Plugin Settings…", "-", "Remove…"])
        XCTAssertNil(unavailable.dragPasteboardWriter())
        XCTAssertTrue(unavailable.gestureRecognizers.isEmpty)
        XCTAssertTrue(row.gestureRecognizers.first is NSPanGestureRecognizer)
        XCTAssertNil(MenuDragGhost.current, "Clicking a row action does not begin a drag")
    }

    func testMoreButtonPresentsTheContextMenuAndRingsTheCard() throws {
        let row = PluginLibraryRowView(preset: fixturePreset(), version: "1", place: "Not on the Menu",
                                       source: "Local file", updates: nil, help: "Help", canFillSelectedSlot: true,
                                       onFill: {}, onSettings: {}, onRemove: {})
        let more = try XCTUnwrap(button("More Actions for Fixture", in: row))
        let expected = row.contextMenu().items.map(\.title)
        var presented: [String]?
        row.presentContextMenu = { menu, _, _ in
            XCTAssertTrue(row.ringed)
            presented = menu.items.map(\.title)
        }
        more.performClick(nil)
        XCTAssertEqual(presented, expected)
        XCTAssertFalse(row.ringed)
    }

    func testTagPopUpFiltersCardsAndKeepsDiscoverLink() throws {
        let fixture = fixturePreset()
        let media = LibraryFilter.tag(.media)
        let other = MenuItemPreset(pluginID: PluginID("com.example.other"), name: "Other", commands: [], declaration: .init())
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: try makeEditor(), tab: .library,
                                                                      repositories: fixtureRepositories(),
                                                                      filters: [.all, media],
                                                                      presets: { _, filter in filter == media ? [fixture] : [fixture, other] }))
        let window = mount(panel)
        defer { window.close() }
        let picker = try XCTUnwrap(button("Filter Library by Plugin Tag", in: panel) as? SettingsColumnPopUpButton)
        let menu = picker.makeMenu()
        XCTAssertEqual(menu.items.first?.title, "All Plugins\t2")
        let index = try XCTUnwrap(menu.items.firstIndex { $0.title == "\(media.title)\t1" })
        XCTAssertTrue(menu.items[index].attributedTitle?.string.hasSuffix("1") == true)
        menu.performActionForItem(at: index)
        panel.layoutSubtreeIfNeeded()
        XCTAssertEqual(picker.value, media.title)
        XCTAssertEqual(descendant(PluginLibraryCardGrid.self, in: panel)?.cards.count, 1)
        XCTAssertEqual(descendant(PluginLibraryRowView.self, in: panel)?.preset.id, fixture.id)
        let discover = try XCTUnwrap(button("Discover More Plugins", in: panel))
        XCTAssertEqual(discover.accessibilityLabel(), "Discover More Plugins in the Marketplace")
        discover.performClick(nil)
        XCTAssertEqual(panel.tab, .marketplace)
    }

    func testUpdatesBlockUsesTheBulkUpdateReviewPath() throws {
        let (_, installed, offer) = try updateFixture()
        let otherID = PluginID("com.example.other")
        let other = try PluginManifest(id: otherID, name: "Other", version: "1.0.0", commands: installed.commands,
                                       updateSource: installed.updateSource)
        let otherNext = try PluginManifest(id: otherID, name: "Other", version: "2.0.0", commands: installed.commands,
                                           updateSource: installed.updateSource)
        let otherOffer = PluginUpdateOffer(tag: offer.tag, manifest: otherNext,
                                           review: PluginInstallationReview(manifest: otherNext, requestedAccess: []),
                                           packageURL: offer.packageURL)
        let suite = "test-library-update-all.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let updates = PluginUpdatesModel(manifests: { [installed, other] }, defaults: defaults)
        updates.runInBackground = { _, work in work() }
        updates.deliver = { $0() }
        updates.checkPluginUpdates = { ids, _ in
            let results = ids.map { id in
                let check = PluginUpdateCheck(pluginID: id, installedVersion: installed.version,
                                              update: id == installed.id ? offer : otherOffer, refusals: [])
                return (id, Result<PluginUpdateCheck, Error>.success(check))
            }
            return PluginUpdateRun(results: results, stoppedBy: nil, cancelled: false)
        }
        updates.checkNow()
        let initialReview = try XCTUnwrap(updates.pendingConfirmation)
        updates.declineConfirmation(initialReview.id)
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: try makeEditor(), tab: .library,
                                                                      repositories: fixtureRepositories(), updates: updates))
        let window = mount(panel)
        defer { window.close() }
        let block = try XCTUnwrap(descendant(PluginUpdatesBlockView.self, in: panel))
        let labels = block.subviews.flatMap(allLabels)
        XCTAssertTrue(labels.contains { $0.text == "2 updates" })
        XCTAssertTrue(labels.contains { $0.text.contains("Fixture") && $0.text.contains("Other") && !$0.text.contains("→") })
        XCTAssertNil(updates.pendingConfirmation)
        try XCTUnwrap(button("Update All", in: block)).performClick(nil)
        XCTAssertEqual(updates.pendingConfirmation?.items.map(\.id), [installed.id, other.id])
        XCTAssertNotEqual(updates.pendingConfirmation?.id, initialReview.id)
    }

    func testMarketplaceCardClickAndBackPreserveListingState() throws {
        let repositories = fixtureRepositories()
        let plugins = (0..<25).map {
            PublishedPlugin(id: PluginID("com.example.fixture-\($0)"), releaseTitle: "Fixture \($0)", version: "1.0.0")
        }
        repositories.listReleases = { _, _ in PluginRepositoryListing(plugins: Array(plugins.reversed()), isTruncated: false) }
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: try makeEditor(), tab: .marketplace,
                                                                      repositories: repositories))
        let window = mount(panel)
        defer { window.close() }
        panel.searchRow.field.stringValue = "Fixture"
        panel.searchRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        let filter = try XCTUnwrap(button("Filter Marketplace", in: panel) as? SettingsColumnPopUpButton)
        XCTAssertEqual(filter.value, "Not Installed")
        filter.makeMenu().performActionForItem(at: 0)
        panel.layoutSubtreeIfNeeded()
        let sort = try XCTUnwrap(button("Sort by: Newest", in: panel) as? SettingsColumnPopUpButton)
        sort.makeMenu().performActionForItem(at: 1)
        panel.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(descendant(MarketplaceListView.self, in: panel))
        let scroll = try XCTUnwrap(descendant(NSScrollView.self, in: list))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 25))
        let before = scroll.contentView.bounds.origin
        XCTAssertGreaterThan(before.y, 0)
        let row = try XCTUnwrap(descendant(MarketplaceCardView.self, in: list))
        XCTAssertEqual(row.accessibilityLabel(), "Fixture 0")
        let point = row.convert(NSPoint(x: 24, y: row.bounds.midY), to: nil)
        let hit = row.hitTest(row.superview?.convert(point, from: nil) ?? .zero)
        let openDetails = try XCTUnwrap(hit as? NSButton)
        XCTAssertEqual(openDetails.title, "Fixture 0 details")
        openDetails.performClick(nil)
        XCTAssertNotNil(descendant(MarketplaceDetailsView.self, in: panel))
        XCTAssertTrue(list.isHidden)
        XCTAssertFalse(try XCTUnwrap(button("Forward", in: panel)).isEnabled)
        try XCTUnwrap(button("Back to All Plugins", in: panel)).performClick(nil)
        XCTAssertFalse(list.isHidden)
        XCTAssertEqual(panel.searchText, "Fixture")
        XCTAssertEqual(panel.searchRow.field.stringValue, "Fixture")
        XCTAssertEqual(sort.value, "Name")
        XCTAssertEqual(filter.value, "All Plugins")
        XCTAssertEqual(scroll.contentView.bounds.origin, before)
        try XCTUnwrap(button("Forward", in: panel)).performClick(nil)
        XCTAssertNotNil(descendant(MarketplaceDetailsView.self, in: panel))
    }

    func testInstalledOffersRemovalOnTheCardAndInDetails() throws {
        var removed: [PluginID] = []
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: try makeEditor(), tab: .marketplace,
                                                                      repositories: fixtureRepositories(),
                                                                      remove: { removed.append($0) }))
        let window = mount(panel)
        defer { window.close() }
        let filter = try XCTUnwrap(button("Filter Marketplace", in: panel) as? SettingsColumnPopUpButton)
        filter.makeMenu().performActionForItem(at: 0)
        panel.layoutSubtreeIfNeeded()
        for step in ["card", "details"] {
            let installed = try XCTUnwrap(button("Installed", in: panel) as? PluginLibraryButton, step)
            XCTAssertEqual(installed.accessibilityHelp(), "More Actions for Smart Jump")
            let menu = installed.makeMenu()
            XCTAssertEqual(menu.items.map(\.title), ["Remove…"])
            menu.performActionForItem(at: 0)
            if step == "card" { try XCTUnwrap(button("Smart Jump details", in: panel)).performClick(nil) }
        }
        let id = PluginID("com.spinnet.smart-jump")
        XCTAssertEqual(removed, [id, id])
    }

    func testDragPayloadAndGhostLifecycle() throws {
        let preset = fixturePreset()
        let row = PluginLibraryRowView(preset: preset, version: "1", place: "Not in Menu", source: "Local file",
                                       updates: nil, help: "Help", canFillSelectedSlot: true,
                                       onFill: {}, onSettings: {}, onRemove: {})
        let window = mount(row)
        defer { window.close() }
        let writer = try XCTUnwrap(row.dragPasteboardWriter())
        let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
        defer { pasteboard.releaseGlobally() }
        XCTAssertTrue(writer.writableTypes(for: pasteboard).contains(.string))
        XCTAssertEqual(writer.pasteboardPropertyList(forType: .string) as? String, preset.id)
        XCTAssertEqual(row.alphaValue, 1)
        row.beginGhost(in: window, at: .zero)
        XCTAssertNotNil(MenuDragGhost.current)
        XCTAssertEqual(row.alphaValue, 0.4, accuracy: 0.001)
        MenuDragGhost.current?.cancel()
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        XCTAssertEqual(row.alphaValue, 1)
    }

    func testPresetPasteboardRoundTripIntoMenu() throws {
        let editor = try makeEditor()
        let model = SettingsWindowModel(editor: editor, metadata: .current)
        model.menuEditor.addEmptySlot()
        let preset = try XCTUnwrap(model.menuEditor.libraryPresets(matching: "", filter: .all).first)
        let row = PluginLibraryRowView(preset: preset, version: "1.0.0", place: "In Slot 1", source: "Local file",
                                       updates: nil, help: "Help", canFillSelectedSlot: true,
                                       onFill: {}, onSettings: {}, onRemove: {})
        let slots = model.menuEditor.editorSlots
        let menu = RadialMenuView(slots: slots.map(\.presentation), mode: .editor)
        menu.updateEditorSlots(slots, appearance: MenuAppearanceConfiguration())
        menu.onPresetDrop = model.menuEditor.placePreset
        menu.onPresetInsert = model.menuEditor.insertPreset
        let window = mount(menu)
        defer { window.close() }
        let pasteboard = NSPasteboard(name: .init(UUID().uuidString))
        defer { pasteboard.releaseGlobally() }
        let probe = UUID().uuidString
        guard pasteboard.setString(probe, forType: .string), pasteboard.string(forType: .string) == probe else {
            throw XCTSkip("The sandbox cannot write to the pasteboard.")
        }
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects([try XCTUnwrap(row.dragPasteboardWriter())]))
        XCTAssertEqual(RadialMenuView.libraryPresetID(from: pasteboard), preset.id)
        let hub = menu.convert(NSPoint(x: menu.bounds.midX, y: menu.bounds.midY), to: nil)
        let drag = SlotDraggingInfo(source: row, pasteboard: pasteboard, location: hub)
        XCTAssertEqual(menu.draggingEntered(drag), .copy)
        XCTAssertTrue(menu.performDragOperation(drag))
        XCTAssertNotNil(editor.configuration.menu.slots.last?.item)
    }

    func testAddRepositoryClosesByButtonEscapeAndAdding() throws {
        let editor = try makeEditor()
        let repositories = fixtureRepositories()
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: .marketplace, repositories: repositories))
        let window = mount(panel)
        defer { window.close() }
        window.makeKeyAndOrderFront(nil)
        func openSheet(_ phase: String) throws -> NSWindow {
            let menu = panel.searchRow.options.makeMenu()
            let add = try XCTUnwrap(menu.items.firstIndex(where: { $0.title == "Add Repository…" }))
            menu.performActionForItem(at: add)
            let deadline = Date().addingTimeInterval(1)
            while window.attachedSheet == nil && deadline > Date() {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            return try XCTUnwrap(window.attachedSheet, phase)
        }

        var sheet = try openSheet("Before Cancel")
        let cancel = try XCTUnwrap(button("Cancel", in: XCTUnwrap(sheet.contentView)))
        cancel.performClick(nil)
        XCTAssertNil(window.attachedSheet)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        sheet = try openSheet("After Cancel")
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: sheet.windowNumber, context: nil,
            characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        sheet.sendEvent(escape)
        XCTAssertNil(window.attachedSheet)

        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        sheet = try openSheet("After Escape")
        let content = try XCTUnwrap(sheet.contentView)
        let input = try XCTUnwrap(descendant(NSTextField.self, in: content))
        let add = try XCTUnwrap(button("Add Repository", in: content))
        XCTAssertFalse(add.isEnabled)
        input.stringValue = "example/plugins"
        input.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: input))
        XCTAssertTrue(add.isEnabled)
        // AppKit moves a sheet's Return key from the button to the window.
        XCTAssertTrue(sheet.defaultButtonCell === add.cell)
        add.performClick(nil)
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(repositories.selectedSource.github, "example/plugins")
    }

    func testOptionsAndRefreshReachModels() throws {
        let editor = try makeEditor()
        let repositories = fixtureRepositories()
        var installs = 0
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: .library, repositories: repositories,
                                                                      install: { installs += 1 }))
        let window = mount(panel)
        defer { window.close() }
        let library = panel.searchRow.options.makeMenu()
        XCTAssertEqual(library.items.map(\.title), ["Install or Update Plugin…"])
        library.performActionForItem(at: 0)
        XCTAssertEqual(installs, 1)
        panel.update(fixturePanelInputs(editor: editor, tab: .marketplace, repositories: repositories))
        panel.layoutSubtreeIfNeeded()
        let market = panel.searchRow.options.makeMenu()
        XCTAssertEqual(market.items.map { $0.isSeparatorItem ? "-" : $0.title },
                       [PluginRepositoryModel.official.github, "-", "Add Repository…", "Remove Repository", "-", "Install Plugin from File…"])
        XCTAssertFalse(market.items[3].isEnabled)
        var requests = 0
        repositories.listReleases = { _, _ in
            requests += 1
            return PluginRepositoryListing(plugins: [], isTruncated: false)
        }
        let refresh = try XCTUnwrap(panel.searchRow.refresh)
        refresh.performClick(nil)
        XCTAssertEqual(requests, 1)
    }

    func testUpdateChecksAndReviewReachTheModel() throws {
        let (updates, installed, offer) = try updateFixture()
        var checksAll = 0
        var checksOne = 0
        updates.checkPluginUpdates = { ids, _ in
            checksAll += 1
            XCTAssertEqual(ids, [installed.id])
            let result = PluginUpdateCheck(pluginID: installed.id, installedVersion: installed.version, update: nil, refusals: [])
            return PluginUpdateRun(results: [(installed.id, .success(result))], stoppedBy: nil, cancelled: false)
        }
        updates.checkPluginUpdate = { id in
            checksOne += 1
            return PluginUpdateCheck(pluginID: id, installedVersion: installed.version, update: offer, refusals: [])
        }

        let refresh = LibraryRefreshToolButton(updates: updates)
        refresh.performClick(nil)
        XCTAssertEqual(checksAll, 1)
        // Check All in progress owns the per-Plugin check until its result lands.
        XCTAssertFalse(updates.isCheckingAll)
        let controls = PluginUpdateControlsView(updates: updates, pluginID: installed.id, pluginName: installed.name)
        let window = mount(controls)
        defer { window.close() }
        let check = try XCTUnwrap(button("Check for Update", in: controls))
        check.performClick(nil)
        XCTAssertEqual(checksOne, 1)
        let confirmation = try XCTUnwrap(updates.pendingConfirmation)
        updates.declineConfirmation(confirmation.id)
        controls.layoutSubtreeIfNeeded()
        let update = try XCTUnwrap(button("Update to 2.0.0", in: controls))
        update.performClick(nil)
        XCTAssertEqual(updates.pendingConfirmation?.items.first?.id, installed.id)
    }

    func testUpdateReviewSheetClosesFromEscapeAndTheModel() throws {
        let name = "test-update-review.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let (_, installed, offer) = try updateFixture()
        let registry = PluginRegistry()
        try registry.register(PluginPackage(rootURL: offer.packageURL, manifest: installed))
        let config = try HostConfiguration(actions: [], menu: MenuConfiguration(slots: [.empty]))
        let editor = HostConfigurationEditor(registry: registry, configuration: config)
        let controller = SettingsWindowController(editor: editor, defaults: defaults)
        defer { controller.close() }
        let updates = controller.model.pluginUpdates
        updates.runInBackground = { _, work in work() }
        updates.deliver = { $0() }
        updates.checkPluginUpdate = { id in
            PluginUpdateCheck(pluginID: id, installedVersion: installed.version, update: offer, refusals: [])
        }
        controller.present()
        let window = try XCTUnwrap(controller.window)
        func waitForSheet() throws -> NSWindow {
            let deadline = Date().addingTimeInterval(1)
            while window.attachedSheet == nil && deadline > Date() {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            return try XCTUnwrap(window.attachedSheet)
        }
        updates.checkForUpdate(installed.id)
        let sheet = try waitForSheet()
        XCTAssertTrue(sheet.contentViewController is PluginUpdateReviewSheetViewController)
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: sheet.windowNumber, context: nil,
            characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        sheet.sendEvent(escape)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertNil(window.attachedSheet)
        XCTAssertNil(updates.pendingConfirmation)
        updates.reviewUpdate(for: installed.id)
        _ = try waitForSheet()
        updates.declineConfirmation(try XCTUnwrap(updates.pendingConfirmation?.id))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertNil(window.attachedSheet)
    }

    private func updateFixture() throws -> (PluginUpdatesModel, PluginManifest, PluginUpdateOffer) {
        let id = PluginID("com.example.update-fixture")
        let command = CommandDeclaration(id: CommandID("fixture.open"), title: "Open", hostServiceID: "open.url")
        let updateSource = try PluginUpdateSource(github: "example/plugins")
        let installed = try PluginManifest(id: id, name: "Fixture", version: "1.0.0", commands: [command], updateSource: updateSource)
        let next = try PluginManifest(id: id, name: "Fixture", version: "2.0.0", commands: [command], updateSource: updateSource)
        let offer = PluginUpdateOffer(tag: "v2.0.0", manifest: next,
                                     review: PluginInstallationReview(manifest: next, requestedAccess: []),
                                     packageURL: URL(fileURLWithPath: "/tmp/test-update-fixture.spinnetplugin"))
        let name = "test-library-check-updates.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let updates = PluginUpdatesModel(manifests: { [installed] }, defaults: defaults)
        updates.runInBackground = { _, work in work() }
        updates.deliver = { $0() }
        return (updates, installed, offer)
    }

    private func fixturePreset(reason: ActionUnavailableReason? = nil) -> MenuItemPreset {
        MenuItemPreset(pluginID: PluginID("com.example.fixture"), name: "Fixture", commands: [],
                       declaration: .init(), unavailableReason: reason)
    }

    private func mount(_ view: NSView) -> NSWindow {
        let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 452, height: 712),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func descendant<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        if let result = view as? View { return result }
        return view.subviews.lazy.compactMap { self.descendant(type, in: $0) }.first
    }

    private func button(_ title: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == title { return button }
        return view.subviews.lazy.compactMap { self.button(title, in: $0) }.first
    }

    private func allLabels(in view: NSView) -> [HostLabel] {
        ((view as? HostLabel).map { [$0] } ?? []) + view.subviews.flatMap(allLabels)
    }
}
