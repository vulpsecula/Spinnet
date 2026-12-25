import AppKit
import SpinnetWindowing
@testable import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginLibraryBehaviorTests: XCTestCase {
    /// The options button opens a menu of actions, so it shows dotsThree.
    func testTheOptionsButtonShowsDotsThree() {
        XCTAssertEqual(PluginLibrarySearchRowView().options.icon, .ellipsis)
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
        XCTAssertEqual(panel.searchText, "clip", "What one tab does not have is often in the other")
        XCTAssertEqual(panel.searchRow.field.stringValue, "clip")
        let clear = try XCTUnwrap(button("Clear Search", in: panel))
        XCTAssertFalse(clear.isHidden)
        clear.performClick(nil)
        XCTAssertEqual(panel.searchText, "")
        XCTAssertEqual(panel.searchRow.field.stringValue, "")
        XCTAssertTrue(clear.isHidden)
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
        XCTAssertNotNil(descendant(PluginDetailsView.self, in: panel))
        try XCTUnwrap(button("Library", in: panel)).performClick(nil)
        XCTAssertNil(descendant(PluginDetailsView.self, in: panel))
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
                       ["Add to Selected Slot", "-", "Plugin Settings", "-", "Remove"])
        assertFollowsTheIconRule(menu)
        for index in [0, 2, 4] {
            XCTAssertTrue(menu.items[index].isEnabled)
            menu.performActionForItem(at: index)
        }
        XCTAssertEqual(called, ["fill", "settings", "remove"])
        let unavailable = PluginLibraryRowView(preset: fixturePreset(reason: .externalAppMissing("Fixture")), version: "1",
                                               place: "Not in Menu", source: "Local file", updates: nil, help: "Help",
                                               canFillSelectedSlot: false, onFill: {}, onSettings: {}, onRemove: {})
        XCTAssertEqual(unavailable.contextMenu().items.map { $0.isSeparatorItem ? "-" : $0.title },
                       ["Plugin Settings", "-", "Remove"])
        XCTAssertNil(unavailable.dragPasteboardWriter())
        XCTAssertTrue(unavailable.gestureRecognizers.isEmpty)
        XCTAssertTrue(row.gestureRecognizers.first is NSPanGestureRecognizer)
        XCTAssertNil(MenuDragGhost.current, "Clicking a row action does not begin a drag")
    }

    /// Go to Directory kept "Needs setup" after its directory was chosen and
    /// it was on the Menu.
    func testNeedsSetupLeavesOnceThePresetIsOnTheMenu() {
        func pill(slots: [Int], needsPluginSettings: Bool = false, readiness: MenuItemPresetReadiness = .setupRequired) -> String? {
            let preset = MenuItemPreset(pluginID: PluginID("com.example.fixture"), name: "Fixture", commands: [],
                                        declaration: .init(readiness: readiness), needsPluginSettings: needsPluginSettings)
            let row = PluginLibraryRowView(preset: preset, version: "1", place: "", slots: slots, source: "Local file", updates: nil,
                                           help: "", canFillSelectedSlot: true, onFill: {}, onRemove: nil)
            return descendant(SettingsStatusPill.self, in: row).flatMap { descendant(HostLabel.self, in: $0)?.text }
        }
        XCTAssertEqual(pill(slots: []), "Needs setup")
        XCTAssertNil(pill(slots: [4]))
        XCTAssertNil(pill(slots: [], readiness: .readyToUse))
        XCTAssertEqual(pill(slots: [4], needsPluginSettings: true), "Needs setup", "the Plugin's own settings are still empty")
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

    /// AppKit has the cards bring their tracking areas up to date at every
    /// step of a scroll. Cards that put a new area in place of the old one
    /// never heard that the pointer left, so each kept its hover look as it
    /// scrolled by.
    func testOnlyTheCardUnderAStillPointerHoversWhileTheLibraryScrolls() throws {
        let panel = try libraryPanel(cards: 24)
        let window = mount(panel)
        defer { window.close() }
        let list = try XCTUnwrap(descendant(PluginLibraryScrollView.self, in: panel)).contentView
        let pointer = try RestingPointer(over: XCTUnwrap(descendant(PluginLibraryRowView.self, in: panel)))
        var hovered: Set<String> = []
        for offset in stride(from: CGFloat(0), through: 520, by: 40) {
            list.scroll(to: NSPoint(x: 0, y: offset))
            try pointer.follow()
            XCTAssertEqual(list.bounds.minY, offset, "The list is too short to scroll this far")
            hovered.formUnion(try assertOnlyTheCardUnder(pointer, hoversIn: panel, "scrolled by \(offset)"))
        }
        XCTAssertGreaterThan(hovered.count, 4, "Too few cards scrolled by under the pointer")
    }

    /// A list that is rebuilt takes its cards out of the window and puts them
    /// back, in place or elsewhere. AppKit tells a card that left nothing, and
    /// the tracking area it left with stays silent when it is back in place.
    func testOnlyTheCardUnderAStillPointerHoversOnceTheLibraryIsRebuilt() throws {
        let panel = try libraryPanel(cards: 24)
        let window = mount(panel)
        defer { window.close() }
        let list = try XCTUnwrap(descendant(PluginLibraryScrollView.self, in: panel)).contentView
        let pointer = try RestingPointer(over: XCTUnwrap(descendant(PluginLibraryRowView.self, in: panel)))
        let steps: [(what: String, offset: CGFloat, query: String, card: String)] = [
            ("at first", 0, "", "Card 1"),
            ("back in place", 0, "1", "Card 1"),
            ("back in place again", 0, "", "Card 1"),
            ("then scrolled", 104, "", "Card 3"),
            ("then scrolled back", 0, "", "Card 1"),
            ("put in the first place", 0, "2", "Card 2"),
            ("put back from there", 0, "", "Card 1"),
            ("then scrolled again", 104, "", "Card 3")
        ]
        for step in steps {
            if panel.searchRow.field.stringValue != step.query {
                panel.searchRow.field.stringValue = step.query
                panel.searchRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            }
            if list.bounds.minY != step.offset { list.scroll(to: NSPoint(x: 0, y: step.offset)) }
            try pointer.follow()
            XCTAssertEqual(try assertOnlyTheCardUnder(pointer, hoversIn: panel, step.what), [step.card], step.what)
        }
    }

    /// A Library of cards named "Card 1" and so on, searched by name.
    private func libraryPanel(cards: Int) throws -> PluginLibraryPanelView {
        let presets = (1...cards).map {
            MenuItemPreset(pluginID: PluginID("com.example.card\($0)"), name: "Card \($0)", commands: [], declaration: .init())
        }
        return PluginLibraryPanelView(inputs: fixturePanelInputs(editor: try makeEditor(), tab: .library, presets: { query, _ in
            query.isEmpty ? presets : presets.filter { $0.name.contains(query) }
        }))
    }

    /// Checks the fill and the ⋯ button of every card, and names the card the
    /// pointer is over, if any.
    private func assertOnlyTheCardUnder(_ pointer: RestingPointer, hoversIn panel: NSView, _ when: String,
                                        line: UInt = #line) throws -> [String] {
        let cards = descendants(PluginLibraryRowView.self, in: panel)
        let under = cards.filter(pointer.isOver).map(\.preset.name)
        let deepened = try cards.filter { card in
            let chrome = try XCTUnwrap(card.layer?.sublayers?.first { $0 is SettingsRoundedChrome })
            let fill = try XCTUnwrap((chrome.sublayers?.first as? CAGradientLayer)?.colors?.first)
            var hover: CGColor?
            card.effectiveAppearance.performAsCurrentDrawingAppearance { hover = HostStyle.Chrome.well(0.07).cgColor }
            return fill as! CGColor == hover
        }
        let showingMore = cards.filter { descendant(PluginLibraryMoreButton.self, in: $0)?.content.alphaValue == 1 }
        XCTAssertEqual(deepened.map(\.preset.name), under, "The deeper fill, \(when)", line: line)
        XCTAssertEqual(showingMore.map(\.preset.name), under, "The ⋯ button, \(when)", line: line)
        return under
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
        let updates = PluginUpdatesModel(installed: { [installed, other].map(InstalledPlugin.init) }, defaults: defaults)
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
        var applied: [PluginID] = []
        updates.startUpdate = { offer, _ in applied.append(offer.manifest.id) }
        updates.checkNow()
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
        XCTAssertEqual(applied, [installed.id, other.id])
        XCTAssertNil(updates.pendingConfirmation, "Neither asks for more access")
    }

    /// What was updated stands over the list, not in an alert, until it is
    /// read or dismissed.
    func testWhatWasUpdatedStandsOnTopUntilReadOrDismissed() throws {
        let editor = try makeEditor()
        let manifest = try XCTUnwrap(editor.installedPlugins.manifests.first)
        let preset = try XCTUnwrap(editor.installedPlugins.menuItemPreset(manifest.id))
        let suite = "test-library-summary.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let updates = PluginUpdatesModel(installed: { [InstalledPlugin(manifest)] }, defaults: defaults)
        var opened: [PluginID] = []
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: .library, updates: updates,
                                                                      presets: { _, _ in [preset] }, openDetails: { opened.append($0) }))
        let window = mount(panel)
        defer { window.close() }
        XCTAssertNil(panel.updateSummary)
        let search = panel.searchRow.frame.minY

        updates.recordApplication(of: manifest, replacing: nil, error: nil)
        panel.applyModelState()
        panel.layoutSubtreeIfNeeded()
        let card = try XCTUnwrap(panel.updateSummary)
        XCTAssertTrue(allLabels(in: card).contains { $0.text == "\(manifest.name) updated" })
        XCTAssertLessThanOrEqual(card.frame.maxY, panel.searchRow.frame.minY)
        card.show.performClick(nil)
        XCTAssertEqual(opened, [manifest.id])
        XCTAssertTrue(updates.unshownUpdates.isEmpty)

        updates.recordApplication(of: manifest, replacing: nil, error: CocoaError(.fileWriteNoPermission))
        panel.applyModelState()
        let failure = try XCTUnwrap(panel.updateSummary)
        XCTAssertEqual(failure.show.title, "Details")
        failure.dismiss.performClick(nil)
        panel.applyModelState()
        panel.layoutSubtreeIfNeeded()
        XCTAssertNil(panel.updateSummary)
        XCTAssertEqual(panel.searchRow.frame.minY, search)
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
        XCTAssertEqual(filter.value, "All Plugins")
        let sort = try XCTUnwrap(button("Sort by: Newest", in: panel) as? SettingsColumnPopUpButton)
        sort.makeMenu().performActionForItem(at: 1)
        panel.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(descendant(MarketplaceListView.self, in: panel))
        let scroll = try XCTUnwrap(descendant(NSScrollView.self, in: list))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 25))
        let before = scroll.contentView.bounds.origin
        XCTAssertGreaterThan(before.y, 0)
        let row = try XCTUnwrap(descendant(MarketplaceRowView.self, in: list))
        XCTAssertEqual(row.accessibilityLabel(), "Fixture 0")
        let point = row.convert(NSPoint(x: 24, y: row.bounds.midY), to: nil)
        let hit = row.hitTest(row.superview?.convert(point, from: nil) ?? .zero)
        let openDetails = try XCTUnwrap(hit as? NSButton)
        XCTAssertEqual(openDetails.title, "Fixture 0 details")
        openDetails.performClick(nil)
        XCTAssertNotNil(descendant(PluginDetailsView.self, in: panel))
        XCTAssertTrue(list.isHidden)
        let back = try XCTUnwrap(button("Back to Published Plugins", in: panel))
        let listHeight = list.frame.height
        back.performClick(nil)
        XCTAssertNil(descendant(PluginDetailsView.self, in: panel))
        // User request: nothing leads forward again, and the list keeps its
        // whole height.
        XCTAssertTrue(back.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(list.frame.height, listHeight)
        XCTAssertEqual(list.frame.maxY, panel.bounds.maxY)
        XCTAssertFalse(list.isHidden)
        XCTAssertEqual(panel.searchText, "Fixture")
        XCTAssertEqual(panel.searchRow.field.stringValue, "Fixture")
        XCTAssertEqual(sort.value, "Name")
        XCTAssertEqual(filter.value, "All Plugins")
        XCTAssertEqual(scroll.contentView.bounds.origin, before)
        XCTAssertTrue(window.firstResponder === openDetails)
    }

    /// A search that finds nothing says where the Plugin is and leads there
    /// with the same words.
    func testASearchWithoutAMatchLeadsToTheOtherTab() throws {
        let installed = MenuItemPreset(pluginID: PluginID("com.spinnet.smart-jump"), name: "Smart Jump", commands: [], declaration: .init())
        let repositories = fixtureRepositories()
        repositories.open()
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: try makeEditor(), tab: .library, repositories: repositories,
                                                                      presets: { query, _ in
            query.isEmpty || installed.name.localizedCaseInsensitiveContains(query) ? [installed] : []
        }))
        let window = mount(panel)
        defer { window.close() }
        func search(_ text: String) {
            panel.searchRow.field.stringValue = text
            panel.searchRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            panel.layoutSubtreeIfNeeded()
        }
        search("Dictionary")
        XCTAssertTrue(allLabels(in: panel).contains { $0.text == "No installed Plugin matches “Dictionary”." })
        try XCTUnwrap(button("Search Marketplace", in: panel)).performClick(nil)
        panel.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.tab, .marketplace)
        XCTAssertEqual(panel.searchRow.field.stringValue, "Dictionary")
        XCTAssertEqual(descendants(MarketplaceRowView.self, in: panel).map(\.content.plugin.releaseTitle), ["Dictionary"])

        search("smart")
        XCTAssertEqual(descendants(MarketplaceRowView.self, in: panel).map(\.content.plugin.releaseTitle), ["Smart Jump"])
        try XCTUnwrap(button("Filter Marketplace", in: panel) as? SettingsColumnPopUpButton).makeMenu().performActionForItem(at: 1)
        panel.layoutSubtreeIfNeeded()
        XCTAssertTrue(allLabels(in: panel).contains { $0.text == "Smart Jump is installed." }, "Not Installed hides it")
        try XCTUnwrap(button("Show in Library", in: panel)).performClick(nil)
        panel.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.tab, .library)
        XCTAssertEqual(descendants(PluginLibraryRowView.self, in: panel).map(\.preset.name), ["Smart Jump"])
    }

    /// User request: the Marketplace lists every Plugin, and an installed
    /// one leads to its card in the Library.
    func testAnInstalledRowLeadsToItsCardInTheLibrary() throws {
        let editor = try makeEditor(), id = PluginID("com.spinnet.fixture")
        let preset = try XCTUnwrap(editor.installedPlugins.menuItemPreset(id))
        let plugins = [PublishedPlugin(id: id, releaseTitle: "Fixture", version: "1.0.0"),
                       PublishedPlugin(id: PluginID("com.example.clock"), releaseTitle: "Clock", version: "1.0.0")]
        var installed: Set<PluginID> = []
        let model = PluginRepositoryModel(defaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)), isInstalled: { installed.contains($0) },
                                          review: { _ in throw PluginUpdateError.offline }, install: { _ in })
        model.runListingInBackground = { $0() }
        model.deliver = { $0() }
        model.listReleases = { _, _ in PluginRepositoryListing(plugins: plugins, isTruncated: false) }
        model.open()
        installed = [id]
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: .marketplace, repositories: model,
                                                                      presets: { query, _ in query.isEmpty ? [preset] : [] }))
        let window = mount(panel)
        defer { window.close() }
        XCTAssertEqual(try XCTUnwrap(button("Filter Marketplace", in: panel) as? SettingsColumnPopUpButton).value, "All Plugins")
        let rows = descendants(MarketplaceRowView.self, in: panel)
        XCTAssertEqual(Set(rows.map(\.content.plugin.id)), Set(plugins.map(\.id)))

        // The Installed pill's menu, for one installed before.
        let row = try XCTUnwrap(rows.first { $0.content.plugin.id == id })
        let menu = try XCTUnwrap(row.trailing as? PluginLibraryButton).menuItems?() ?? []
        XCTAssertEqual(menu.map(\.title), ["Show in Library", "Remove"])

        // A button of its own, for one installed a moment ago.
        var new = row.content
        new.isNew = true
        row.update(new, actions: row.actions)
        panel.searchRow.field.stringValue = "fix"
        panel.searchRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        try XCTUnwrap(button("Show Fixture in the Library", in: row)).performClick(nil)
        XCTAssertEqual(panel.tab, .library)
        XCTAssertEqual(panel.searchRow.field.stringValue, "", "Nothing hides the card")
        let card = try XCTUnwrap(descendant(PluginLibraryRowView.self, in: panel))
        XCTAssertEqual(card.preset.pluginID, id)
        XCTAssertTrue(card.ringed)
        XCTAssertTrue(card.visibleRect.height > 0)
    }

    /// User request: the details list what a Plugin does, from the Library by
    /// a double-click and from the Marketplace.
    func testAllowCardBlocksPlacementUntilASuccessfulSave() throws {
        let manifest = try PluginSheetFixtures.manifest(access: true)
        let grants = PluginCapabilityGrantStore()
        grants.agree(only: .readSelectedText, to: manifest)
        let registry = PluginRegistry(grantStore: grants)
        try registry.register(PluginPackage(rootURL: URL(fileURLWithPath: "/tmp/fixture"), manifest: manifest))
        let configuration = try HostConfiguration(actions: [], menu: .init(slots: [.empty]))
        let model = SettingsWindowModel(editor: HostConfigurationEditor(registry: registry, configuration: configuration),
                                        metadata: .current, capabilityGrantStore: grants, defaults: try PluginSheetFixtures.defaults(),
                                        accessibilityPermissionCheck: { true })
        var fails = true
        let store = PluginInstallationStore(directory: FileManager.default.temporaryDirectory, registry: registry, grants: grants,
            persistGrants: { if fails { throw CocoaError(.fileWriteNoPermission) } })
        model.privacy.agreeToPlugin = { try store.agree(to: $0) }
        let preset = try XCTUnwrap(registry.menuItemPreset(for: manifest.id))
        XCTAssertEqual(preset.unavailableReason, .capabilityDenied)
        let card = PluginLibraryRowView(preset: preset, version: manifest.version, place: "", source: "", updates: nil,
                                        help: "", canFillSelectedSlot: false, onFill: { XCTFail("Unavailable") },
                                        onAllow: { model.privacy.reviewAccess(of: manifest.id) }, onRemove: {})
        XCTAssertFalse(card.contextMenu().items.contains { $0.title == "Add to Selected Slot" })
        XCTAssertFalse(model.menuEditor.placePreset(pluginID: manifest.id.rawValue, at: 0))
        XCTAssertNil(model.menuEditor.editedSlots[0].item)
        let allow = try XCTUnwrap(descendants(PluginLibraryButton.self, in: card).first { $0.accessibilityLabel() == "Allow Fixture" })
        let previous = grants.consent(for: manifest.id)
        allow.performClick(nil)
        XCTAssertEqual(model.privacy.pluginAwaitingAgreement, manifest)
        let missing = model.privacy.missingAccess(of: manifest)
        XCTAssertEqual(missing, [.writeClipboard, .contactHTTPS])
        let review = PluginReviewSheetViewController(allowing: missing, of: manifest, addedHosts: [], icon: nil,
                                                     onCancel: model.privacy.cancelAgreement, onAllow: model.privacy.agree)
        _ = review.view
        XCTAssertEqual(review.lists[manifest.id]?.access.map(\.capability), [.contactHTTPS, .writeClipboard])
        XCTAssertEqual(review.confirm.title, "Allow")
        review.cancel.performClick(nil)
        XCTAssertNil(model.privacy.pluginAwaitingAgreement)
        XCTAssertEqual(grants.consent(for: manifest.id), previous)

        allow.performClick(nil)
        model.privacy.agree()
        XCTAssertEqual(grants.consent(for: manifest.id), previous)
        XCTAssertEqual(registry.menuItemPreset(for: manifest.id)?.unavailableReason, .capabilityDenied)
        XCTAssertEqual(model.undo.shown?.title, "Fixture was not allowed")
        XCTAssertNotNil(model.undo.shown?.detail)

        fails = false
        allow.performClick(nil)
        model.privacy.agree()
        XCTAssertTrue(grants.missing(in: manifest).isEmpty)
        XCTAssertTrue(model.menuEditor.placePreset(pluginID: manifest.id.rawValue, at: 0))
        XCTAssertEqual(model.menuEditor.menuSlots.first?.item?.primaryAction.availability, .available)
    }

    func testDetailsListTheActionsAndAccessOfAPlugin() throws {
        let commands = (1...9).map { CommandDeclaration(id: CommandID("c\($0)"), title: "Command \($0)", execution: .javascript,
                                                        script: "c.js", explanation: "Does \($0).") }
        let manifest = try PluginManifest(id: PluginID("com.example.many"), name: "Many", explanation: "Does many things.", version: "1.2.0",
                                          capabilities: [.readSelectedText, .openURL], commands: commands,
                                          preset: .init(defaultPrimaryCommandID: CommandID("c3"),
                                                        defaultAlternateCommandIDs: [CommandID("c8")]))
        XCTAssertEqual(PluginDetails.ordered(manifest).prefix(3).map(\.title), ["Command 3", "Command 8", "Command 1"])
        let view = PluginDetailsView()
        let window = mount(view)
        defer { window.close() }
        view.show(PluginDetails(name: "Many", subtitle: "1.2.0", explanation: PluginDetails.explanation(of: manifest.id, manifest: manifest), icon: nil, contents: .known(manifest, packageRoot: nil),
                                facts: [.init(title: "Source", value: "example/plugins")]), control: NSView())
        func rows() -> [String] { descendants(SettingsControlRow.self, in: view).compactMap { $0.accessibilityLabel() } }
        XCTAssertEqual(PluginDetails.explanation(of: PluginID("com.spinnet.bob"), manifest: nil),
                       OfficialPlugin.all.first { $0.name == "Bob" }?.summary, "An Official Plugin that declares none")
        let about = try XCTUnwrap(descendants(HostLabel.self, in: view).first { $0.text == "Does many things." })
        let firstRow = try XCTUnwrap(descendant(SettingsControlRow.self, in: view))
        XCTAssertGreaterThan(about.convert(about.bounds, to: nil).minY, firstRow.convert(firstRow.bounds, to: nil).maxY,
                             "What the Plugin is for comes before its Actions")
        XCTAssertEqual(rows().filter { $0.hasPrefix("Command") }.count, PluginDetailsView.listedActions)
        XCTAssertEqual(view.accessList?.access.map(\.capability), [.readSelectedText, .openURL])
        try XCTUnwrap(button("Show All 9", in: view)).performClick(nil)
        XCTAssertEqual(rows().filter { $0.hasPrefix("Command") }.count, 9)
        XCTAssertNotNil(button("Show Fewer", in: view))
        XCTAssertNil(button("Change Access", in: view), "Access is read-only")
    }

    func testDoubleClickingALibraryCardOpensItsDetails() throws {
        let editor = try makeEditor()
        var presets = Array(MenuEditorModel(editor: editor).libraryPresets(matching: "").prefix(1))
        let manifest = try XCTUnwrap(presets.first.flatMap { editor.installedPlugins.manifest($0.pluginID) })
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: .library, presets: { _, _ in presets }))
        let window = mount(panel)
        defer { window.close() }
        let card = try XCTUnwrap(descendant(PluginLibraryRowView.self, in: panel))
        let click = try XCTUnwrap(card.gestureRecognizers.compactMap { $0 as? NSClickGestureRecognizer }.first)
        XCTAssertEqual(click.numberOfClicksRequired, 2)
        _ = click.target?.perform(try XCTUnwrap(click.action))
        let details = try XCTUnwrap(descendant(PluginDetailsView.self, in: panel))
        XCTAssertEqual(details.details?.name, manifest.name)
        XCTAssertNotNil(manifest.explanation)
        XCTAssertEqual(details.details?.explanation, manifest.explanation)
        XCTAssertEqual(descendants(SettingsControlRow.self, in: details).prefix(manifest.commands.count).compactMap { $0.accessibilityLabel() },
                       PluginDetails.ordered(manifest).map(\.title))
        XCTAssertTrue(card.isHiddenOrHasHiddenAncestor)
        let more = try XCTUnwrap(button("More Actions for \(manifest.name)", in: details) as? PluginLibraryButton)
        XCTAssertFalse(more.makeMenu().items.map(\.title).contains("Plugin Details"), "They are open")

        try XCTUnwrap(button("Back to All Plugins", in: panel)).performClick(nil)
        XCTAssertNil(descendant(PluginDetailsView.self, in: panel))
        XCTAssertFalse(card.isHiddenOrHasHiddenAncestor)
        let menu = card.contextMenu()
        menu.performActionForItem(at: try XCTUnwrap(menu.items.firstIndex { $0.title == "Plugin Details" }))
        XCTAssertNotNil(descendant(PluginDetailsView.self, in: panel))

        presets = []
        panel.applyModelState()
        XCTAssertNil(descendant(PluginDetailsView.self, in: panel), "A removed Plugin leaves its details")
    }

    func testInstalledOffersRemovalOnTheCardAndInDetails() throws {
        var removed: [PluginID] = []
        let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: try makeEditor(), tab: .marketplace,
                                                                      repositories: fixtureRepositories(),
                                                                      remove: { removed.append($0) }))
        let window = mount(panel)
        defer { window.close() }
        for step in ["card", "details"] {
            let shown: NSView = step == "card" ? panel : try XCTUnwrap(descendant(PluginDetailsView.self, in: panel))
            let installed = try XCTUnwrap(button("Installed", in: shown) as? PluginLibraryButton, step)
            XCTAssertEqual(installed.accessibilityHelp(), "More Actions for Smart Jump")
            let menu = installed.makeMenu()
            XCTAssertEqual(menu.items.map(\.title), step == "card" ? ["Show in Library", "Remove"] : ["Remove"])
            assertFollowsTheIconRule(menu)
            menu.performActionForItem(at: menu.numberOfItems - 1)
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
            let picker = try XCTUnwrap(button("Repository: \(repositories.selectedSource.github)", in: panel) as? SettingsColumnPopUpButton)
            let menu = picker.makeMenu()
            let add = try XCTUnwrap(menu.items.firstIndex(where: { $0.title == "Add Repository" }))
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
        let input = try XCTUnwrap(descendant(ConfigurationTextFieldView.self, in: content))
        let add = try XCTUnwrap(button("Add Repository", in: content))
        XCTAssertFalse(add.isEnabled)
        input.stringValue = "example/plugins"
        input.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: input))
        XCTAssertTrue(add.isEnabled)
        let enter = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: sheet.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        XCTAssertTrue(sheet.performKeyEquivalent(with: enter), "Return adds the repository")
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
        XCTAssertEqual(library.items.map(\.title), ["Install Plugin from File"])
        library.performActionForItem(at: 0)
        XCTAssertEqual(installs, 1)
        panel.update(fixturePanelInputs(editor: editor, tab: .marketplace, repositories: repositories))
        panel.layoutSubtreeIfNeeded()
        let market = panel.searchRow.options.makeMenu()
        XCTAssertEqual(market.items.map(\.title), ["Install Plugin from File"], "The repositories have a pop-up of their own")
        let picker = try XCTUnwrap(button("Repository: \(PluginRepositoryModel.official.github)", in: panel) as? SettingsColumnPopUpButton)
        let repository = picker.makeMenu()
        XCTAssertEqual(repository.items.map { $0.isSeparatorItem ? "-" : $0.title },
                       [PluginRepositoryModel.official.github, "-", "Add Repository", "Remove Repository"])
        XCTAssertFalse(repository.items[3].isEnabled)
        [library, market, repository].forEach { assertFollowsTheIconRule($0) }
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
        controls.layoutSubtreeIfNeeded()
        var applied: [PluginID] = []
        updates.startUpdate = { offer, _ in applied.append(offer.manifest.id) }
        let update = try XCTUnwrap(button("Update to 2.0.0", in: controls))
        update.performClick(nil)
        XCTAssertNil(updates.pendingConfirmation)
        XCTAssertEqual(applied, [installed.id])
    }

    func testUpdateReviewSheetClosesFromEscapeAndTheModel() throws {
        let name = "test-update-review.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let (_, installed, offer) = try updateFixture(asksForMore: true)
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
        updates.update(installed.id)
        let sheet = try waitForSheet()
        XCTAssertTrue(sheet.contentViewController is PluginReviewSheetViewController)
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: sheet.windowNumber, context: nil,
            characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        sheet.sendEvent(escape)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertNil(window.attachedSheet)
        XCTAssertNil(updates.pendingConfirmation)
        updates.update(installed.id)
        _ = try waitForSheet()
        updates.declineConfirmation(try XCTUnwrap(updates.pendingConfirmation?.id))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertNil(window.attachedSheet)
    }

    private func updateFixture(asksForMore: Bool = false) throws -> (PluginUpdatesModel, PluginManifest, PluginUpdateOffer) {
        let id = PluginID("com.example.update-fixture")
        let command = CommandDeclaration(id: CommandID("fixture.open"), title: "Open", hostServiceID: "open.url")
        let updateSource = try PluginUpdateSource(github: "example/plugins")
        let installed = try PluginManifest(id: id, name: "Fixture", version: "1.0.0", commands: [command], updateSource: updateSource)
        let access: [PluginCapability] = asksForMore ? [.writeClipboard] : []
        let next = try PluginManifest(id: id, name: "Fixture", version: "2.0.0", capabilities: access, commands: [command], updateSource: updateSource)
        let offer = PluginUpdateOffer(tag: "v2.0.0", manifest: next,
                                     review: PluginInstallationReview(manifest: next, requestedAccess: access),
                                     packageURL: URL(fileURLWithPath: "/tmp/test-update-fixture.spinnetplugin"))
        let name = "test-library-check-updates.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let updates = PluginUpdatesModel(installed: { [installed].map(InstalledPlugin.init) }, defaults: defaults)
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

    private func descendants<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
        ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { self.descendants(type, in: $0) }
    }

    private func button(_ title: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == title { return button }
        return view.subviews.lazy.compactMap { self.button(title, in: $0) }.first
    }

    private func allLabels(in view: NSView) -> [HostLabel] {
        ((view as? HostLabel).map { [$0] } ?? []) + view.subviews.flatMap(allLabels)
    }
}
