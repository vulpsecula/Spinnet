import AppKit
import SpinnetWindowing
@testable import SpinnetCore
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginLibraryTwinTests: XCTestCase {
    func testTabsAndSearch() throws {
        for tab: PluginLibraryPresentation.Tab in [.library, .marketplace] {
            for query in ["", "Clipboard"] {
                // SwiftUI's borderless options Menu drops its label and help
                // from the dump; the port exposes them, checked below.
                try checkAppearance("library-search/\(tab)/\(query.isEmpty ? "empty" : "filled")", width: 420,
                         compareAccessibility: false) {
                    let search = PluginLibrarySearchRowView()
                    search.update(tab: tab)
                    search.field.stringValue = query
                    search.options.menuItems = { [] }
                    return search
                }
            }
            let search = PluginLibrarySearchRowView()
            search.update(tab: tab)
            search.options.menuItems = { [] }
            let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 60), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSView()
            window.contentView?.addSubview(search)
            search.frame = NSRect(x: 0, y: 0, width: 420, height: search.fittingSize.height)
            search.layoutSubtreeIfNeeded()
            let options = localized(tab == .library ? "Install Plugins and update settings" : "Repositories")
            // The role reads as a pop-up or a menu button depending on the client.
            XCTAssertTrue(accessibilityDump(of: search).contains("=\"\(options)\" help=\"\(options)\""),
                          accessibilityDump(of: search))
        }
    }

    func testIconButtons() throws {
        let label = localized("Remove Plugin")
        try checkAppearance("library-tool-button") {
            PluginLibraryToolButton(icon: .trash, label: label, size: 30, action: {})
        }
        try checkAppearance("library-icon-button") {
            PluginLibraryIconButton(icon: .trash, label: label, action: {})
        }
    }

    func testFilterSetsAndDiscoverLink() throws {
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("library-filters/scale=\(scale)", width: 392, scale: scale) {
                SettingsColumnPopUpButton(label: "Filter Library by Plugin Tag", width: 112, value: "All Plugins")
            }
            try checkAppearance("library-discover/scale=\(scale)", scale: scale) {
                SettingsTextLinkButton(title: "Discover More Plugins", action: {})
            }
        }
    }

    func testCardSectionsAndStates() throws {
        let installed = try updateManifest(version: "1.0.0")
        let next = try updateManifest(version: "2.0.0")
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let updates = PluginUpdatesModel(installed: { [installed].map(InstalledPlugin.init) }, defaults: defaults)
        updates.runInBackground = { _, work in work() }
        updates.deliver = { $0() }
        updates.checkPluginUpdate = { id in
            PluginUpdateCheck(pluginID: id, installedVersion: installed.version, update: self.makeOffer(next), refusals: [])
        }
        updates.checkForUpdate(installed.id)
        XCTAssertEqual(updates.status(for: installed.id), .available)

        let ready = MenuItemPreset(pluginID: PluginID("com.example.ready"), name: "Ready", commands: [],
                                   declaration: .init(readiness: .readyToUse))
        let update = MenuItemPreset(pluginID: installed.id, name: "Update Available", commands: [], declaration: .init())
        let setup = MenuItemPreset(pluginID: PluginID("com.example.setup"), name: "Needs Setup", commands: [],
                                   declaration: .init())
        let allow = MenuItemPreset(pluginID: PluginID("com.example.allow"), name: "Needs Access", commands: [],
                                   declaration: .init(), unavailableReason: .capabilityDenied)
        let unavailable = MenuItemPreset(pluginID: PluginID("com.example.unavailable"), name: "Unavailable", commands: [],
                                         declaration: .init(), unavailableReason: .externalAppMissing("Fixture"))
        for scale: CGFloat in [1, 1.5] {
            try checkAppearance("library-card-grid/scale=\(scale)", width: 392, scale: scale) {
                let row = [ready, update, setup, allow, unavailable].enumerated().map { index, preset in
                    PluginLibraryRowView(preset: preset, version: "1.0.0", place: index == 0 ? "Slots 2, 5" : "Not on the Menu",
                                         slots: index == 0 ? [2, 5] : [], source: "Local file", updates: updates, help: "Help",
                                         canFillSelectedSlot: preset.isAvailable, onFill: {}, onSettings: {}, onRemove: {})
                }
                return PluginLibrarySectionView(title: "On the Menu", count: row.count, content: PluginLibraryCardGrid(row))
            }
        }
    }

    func testLibraryRowsAndEmptyStates() throws {
        for reason: ActionUnavailableReason? in [nil, .externalAppMissing("Spotify")] {
            let preset = MenuItemPreset(pluginID: PluginID("com.example.spotify"), name: "Spotify",
                                        commands: [], declaration: .init(), unavailableReason: reason)
            let help = localized("Add to selected empty Slot or drag it to a Slot")
            try checkAppearance("library-row/\(preset.isAvailable)", width: 192) {
                PluginLibraryRowView(preset: preset, version: "1.3.0", place: "In Slot 1, 7", source: "Local file",
                                     updates: nil, help: help, canFillSelectedSlot: preset.isAvailable,
                                     onFill: {}, onSettings: {}, onRemove: {})
            }
        }
        let refused = RefusedPlugin(id: PluginID("com.example.refused"), installed: nil, reason: "This Plugin needs a newer Spinnet.")
        try checkAppearance("library-row/refused", width: 420) {
            RefusedPluginRowView(plugin: refused, source: PluginInstallationSource.unknown.localizedTitle, updates: nil, remove: {})
        }
        for (title, detail) in [("No Plugins Installed", "Browse the Marketplace or install a Plugin from a file."),
                                ("No Presets Found", "Try a different search.")] {
            try checkAppearance("library-empty/\(title)", width: 420) {
                PluginLibraryEmptyStateView(title: title, detail: detail)
            }
        }
    }

    func testMarketplaceRows() throws {
        let plugin = PublishedPlugin(id: PluginID("com.spinnet.dictionary"), releaseTitle: "Dictionary", version: "0.4.1")
        for state: PluginRepositoryModel.InstallState in [.available, .waiting, .installed, .awaitingReview, .failed("Could not connect.")] {
            try checkAppearance("marketplace-row/\(state)", width: 420) {
                MarketplaceRowView(.init(plugin: plugin, state: state, explanation: "Looks up the selected word."))
            }
        }
        try checkAppearance("marketplace-row/add", width: 420) {
            MarketplaceRowView(.init(plugin: plugin, state: .installed, canAdd: true, isNew: true))
        }
    }

    func testPluginDetails() throws {
        let manifest = try PluginManifest(id: PluginID("com.example.dictionary"), name: "Dictionary", version: "1.0.0",
                                          capabilities: [.readSelectedText], commands: [
            .init(id: CommandID("look-up"), title: "Look Up", execution: .javascript, script: "look-up.js",
                  explanation: "Looks up the selected word."),
            .init(id: CommandID("open"), title: "Open Dictionary", execution: .javascript, script: "open.js")])
        for contents: PluginDetails.Contents in [.known(manifest, packageRoot: nil), .unavailable, .failed] {
            let name = if case .known = contents { "known" } else { "\(contents)" }
            try checkAppearance("plugin-details/\(name)", width: 392) {
                let view = PluginDetailsView()
                view.show(PluginDetails(name: "Dictionary", subtitle: "1.0.0", explanation: "Looks up words in Dictionary.",
                                        icon: nil, contents: contents,
                                        releaseNotes: "Look up the selected word in Dictionary.",
                                        facts: [.init(title: "Source", value: "example/plugins")]),
                          control: NSView())
                view.heightAnchor.constraint(equalToConstant: 620).isActive = true
                return view
            }
        }
        try checkAppearance("plugin-details-navigation") {
            let navigation = PluginDetailsNavigationView(back: {}, forward: {})
            navigation.update(list: "Published Plugins", showingDetails: true, canGoForward: false)
            return navigation
        }
    }

    func testMarketplaceFiltersAndSort() throws {
        let repositories = fixtureRepositories()
        repositories.open()
        for filter in PluginLibraryPresentation.MarketplaceFilter.allCases {
            for sort: PluginLibraryPresentation.MarketplaceSort in [.newest, .name] {
                try checkAppearance("marketplace/\(filter)/\(sort)", width: 420) {
                    let view = MarketplaceListView(repositories: repositories, search: "", filter: filter, sort: sort)
                    view.heightAnchor.constraint(equalToConstant: 360).isActive = true
                    return view
                }
            }
        }
    }

    func testUpdateControlsListAndBanner() throws {
        let installed = try updateManifest(version: "1.0.0")
        let next = try updateManifest(version: "2.0.0")
        let updates = PluginUpdatesModel(installed: { [installed].map(InstalledPlugin.init) }, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        updates.runInBackground = { _, work in work() }
        updates.deliver = { $0() }
        let checkDate = Date().addingTimeInterval(-2 * 24 * 60 * 60)
        updates.now = { checkDate }
        let offer = makeOffer(next)
        for status: PluginUpdatesModel.Status in [.notChecked, .upToDate, .refused, .failed, .available, .checking] {
            if status != .notChecked {
                updates.checkPluginUpdate = { id in
                    if status == .failed { throw PluginUpdateError.offline }
                    let refusals = status == .refused
                        ? [PluginUpdateRefusal(tag: "v2.0.0", version: "2.0.0", reason: HostText("Requires a newer Spinnet."))]
                        : []
                    return PluginUpdateCheck(pluginID: id, installedVersion: installed.version,
                                             update: status == .available ? offer : nil, refusals: refusals)
                }
                if status == .checking {
                    updates.runInBackground = { _, _ in }
                    updates.checkPluginUpdates = { _, _ in PluginUpdateRun(results: [], stoppedBy: nil, cancelled: false) }
                    updates.checkNow()
                } else if status == .failed {
                    updates.checkPluginUpdates = { _, _ in
                        PluginUpdateRun(results: [(installed.id, .failure(PluginUpdateError.offline))], stoppedBy: nil, cancelled: false)
                    }
                    updates.checkNow()
                } else {
                    updates.checkForUpdate(installed.id)
                }
            }
            if status == .checking {
                let spinner = NSRect(x: 0, y: 0, width: 16, height: 16)
                let background = HostStyle.dynamic(light: 0xE5EAF4, dark: 0x292B30)
                try checkAppearance("plugin-update-controls/checking") {
                    let controls = PluginUpdateControlsView(updates: updates, pluginID: installed.id, pluginName: installed.name)
                    return PluginLibrarySpinnerMask(controls, frame: spinner, tint: background)
                }
            } else {
                try checkAppearance("plugin-update-controls/\(status)") {
                    PluginUpdateControlsView(updates: updates, pluginID: installed.id, pluginName: installed.name)
                }
            }
            if status == .available {
                try checkAppearance("plugin-updates-block", width: 392) {
                    PluginUpdatesBlockView(updates: updates, available: updates.availableUpdates)
                }
            }
            if status == .checking {
                let spinner = NSRect(x: 27, y: 12, width: 16, height: 16)
                let backdrop = HostStyle.dynamic(light: 0xE5EAF4, dark: 0x292B30)
                let tint = backdrop.blended(withFraction: 0.08, of: .controlAccentColor) ?? backdrop
                try checkAppearance("plugin-updates-banner/checking", width: 420) {
                    PluginLibrarySpinnerMask(PluginUpdatesBannerView(updates: updates), frame: spinner, tint: tint)
                }
            } else {
                try checkAppearance("plugin-updates-banner/\(status)", width: 420) {
                    PluginUpdatesBannerView(updates: updates)
                }
            }
        }
    }

    func testSheets() throws {
        let repositories = fixtureRepositories()
        for value in ["", "example/plugins"] {
            try checkAppearance("add-repository/\(value.isEmpty ? "empty" : "filled")", width: 440) {
                let sheet = AddRepositorySheetViewController(repositories: repositories, onClose: {})
                sheet.repositoryField.stringValue = value
                return sheet.view
            }
        }

        let installed = try updateManifest(version: "1.0.0")
        let next = try updateManifest(version: "2.0.0")
        let item = PluginUpdatesModel.Confirmation.Item(installed: InstalledPlugin(installed), offer: makeOffer(next))
        let installedOther = try updateManifest(version: "1.0.0", id: "com.example.other")
        let nextOther = try updateManifest(version: "2.0.0", id: "com.example.other")
        let other = PluginUpdatesModel.Confirmation.Item(installed: InstalledPlugin(installedOther), offer: makeOffer(nextOther))
        let confirmation = PluginUpdatesModel.Confirmation(items: [item, other])
        try checkAppearance("review-plugin-updates", width: 600) {
            PluginReviewSheetViewController(confirmation: confirmation, onDecline: {}, onUpdate: {}).view
        }
    }

    func testWholePanel() throws {
        let editor = try boardEditor()
        let name = "test-library-twin.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = SettingsWindowModel(editor: editor, metadata: .current, defaults: defaults)
        let order = ["com.spinnet.builtin.screenshot", "com.spinnet.clipboard-history", "com.spinnet.window-position",
                     "com.spinnet.external.spotify", "com.spinnet.coffee", "com.spinnet.translator", "com.spinnet.homebrew",
                     "com.spinnet.system-monitor"]
        for (index, id) in order.enumerated() where id != "com.spinnet.external.spotify" {
            _ = model.menuEditor.placePreset(pluginID: id, at: index)
            if model.menuEditor.editingMenuIndex != nil { model.menuEditor.cancelPresetSetup() }
        }
        model.menuEditor.selectMenuItem(at: 0)
        let repositories = fixtureRepositories()
        repositories.open()
        for tab: PluginLibraryPresentation.Tab in [.library, .marketplace] {
            let presets = model.menuEditor.libraryPresets(matching: "", filter: .all)
            for scale: CGFloat in [1, 1.5] {
                // SwiftUI's borderless options Menu drops its label and help
                // from the dump; the port exposes them, checked below.
                try checkAppearance("plugin-library/\(tab)/scale=\(scale)", width: 392, scale: scale, compareAccessibility: false) {
                    let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: tab, repositories: repositories,
                                                                                updates: model.pluginUpdates, presets: { _, _ in presets }))
                    panel.heightAnchor.constraint(equalToConstant: 712).isActive = true
                    return panel
                }
            }
            let options = localized(tab == .library ? "Install Plugins and update settings" : "Repositories")
            try assertAccessibility(
                of: PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: tab, repositories: repositories,
                                                                    updates: model.pluginUpdates, presets: { _, _ in presets })),
                size: NSSize(width: 392, height: 712),
                expected: ["AXMenuButton title=\"\(options)\" help=\"\(options)\""]
            )
        }
    }

    /// Verifies that the panel's accessibility dump exposes the expected controls.
    private func assertAccessibility(of panel: NSView, size: NSSize, expected: [String],
                                     file: StaticString = #filePath, line: UInt = #line) throws {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
        let appearance = try XCTUnwrap(NSAppearance(named: .aqua))
        func window() -> NSWindow {
            let window = HostWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = appearance
            window.contentView = NSView()
            return window
        }
        let panelWindow = window()
        defer { panelWindow.close() }
        panelWindow.contentView?.addSubview(panel)
        panel.frame = NSRect(origin: .zero, size: size)
        panel.layoutSubtreeIfNeeded()
        let dump = accessibilityDump(of: panel)
        for description in expected {
            XCTAssertTrue(dump.contains(description), "No \(description) in \(dump)", file: file, line: line)
        }
    }

    private func boardEditor() throws -> HostConfigurationEditor {
        let file = URL(fileURLWithPath: #filePath)
        let pluginsCheckout = (0..<4).reduce(file) { path, _ in path.deletingLastPathComponent() }
            .appendingPathComponent("SpinnetPlugins/Plugins", isDirectory: true)
        let installed = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Spinnet Dev/Plugins", isDirectory: true)
        let fixtureIDs: Set<String> = [
            "com.spinnet.builtin.screenshot", "com.spinnet.clipboard-history", "com.spinnet.window-position",
            "com.spinnet.external.spotify", "com.spinnet.coffee", "com.spinnet.translator", "com.spinnet.homebrew",
            "com.spinnet.system-monitor", "com.spinnet.smart-jump"
        ]
        var packages: [String: PluginPackage] = [:]
        for directory in [pluginsCheckout, installed] {
            for url in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "spinnetplugin" {
                guard let package = try? PluginManifestLoader.load(packageAt: url),
                      fixtureIDs.contains(package.manifest.id.rawValue) else { continue }
                let id = package.manifest.id.rawValue
                if packages[id] == nil { packages[id] = package }
            }
        }
        guard fixtureIDs.isSubset(of: Set(packages.keys)) else { throw XCTSkip("The board's Plugins are not installed") }
        let registry = PluginRegistry()
        for id in fixtureIDs.sorted() { try registry.register(try XCTUnwrap(packages[id])) }
        let menu = try MenuConfiguration(slots: Array(repeating: .empty, count: 8))
        return HostConfigurationEditor(registry: registry, configuration: try HostConfiguration(actions: [], menu: menu))
    }

    private func updateManifest(version: String, id: String = "com.example.fixture") throws -> PluginManifest {
        try PluginManifest(id: PluginID(id), name: "Fixture", version: version,
                           commands: [CommandDeclaration(id: CommandID("fixture.open"), title: "Open", hostServiceID: "open.url")],
                           updateSource: PluginUpdateSource(github: "example/plugins"))
    }

    private func makeOffer(_ manifest: PluginManifest) -> PluginUpdateOffer {
        PluginUpdateOffer(tag: "v\(manifest.version)", manifest: manifest,
                          review: PluginInstallationReview(manifest: manifest, requestedAccess: [.writeClipboard]),
                          packageURL: URL(fileURLWithPath: "/tmp/fixture.spinnetplugin"))
    }

}

@MainActor
func fixturePanelInputs(editor: HostConfigurationEditor, tab: PluginLibraryPresentation.Tab, repositories: PluginRepositoryModel? = nil,
                        updates: PluginUpdatesModel? = nil, filters: [LibraryFilter] = [.all],
                        presets: @escaping (String, LibraryFilter) -> [MenuItemPreset] = { _, _ in [] },
                        install: @escaping () -> Void = {}, remove: @escaping (PluginID) -> Void = { _ in },
                        openDetails: @escaping (PluginID) -> Void = { _ in },
                        add: @escaping (PluginID) -> Void = { _ in }, preview: @escaping (PluginID?) -> Void = { _ in },
                        selectTab: @escaping (PluginLibraryPresentation.Tab) -> Void = { _ in }) -> PluginLibraryPanelView.Inputs {
    PluginLibraryPanelView.Inputs(editor: editor, app: nil, selectedMenuIndex: { 0 }, libraryPresetsForQuery: presets,
                                  libraryFilters: filters, onPresetPlacement: { _, _ in true }, onInstallPlugin: install,
                                  pluginSource: { _ in .unknown }, usedSlots: { _ in nil }, onPluginSettings: { _ in },
                                  hasPluginSettings: { $0.hasSettings }, onAllowPlugin: { _ in }, addedHosts: { _ in [] },
                                  requestedDetails: nil, requestedDetailsShown: {},
                                  recentUpdates: .init(icon: { _ in .neutral }, open: openDetails), onRemovePlugin: { _ in },
                                  refusedPluginsForQuery: { _ in [] }, onRemoveRefusedPlugin: { _ in }, onRemovePublishedPlugin: remove, onAddToMenu: add, onPreviewPlacement: preview,
                                  pluginUpdates: updates,
                                  repositories: repositories, tab: tab, selectTab: selectTab)
}

@MainActor
func fixtureRepositories() -> PluginRepositoryModel {
    let model = PluginRepositoryModel(defaults: UserDefaults(suiteName: UUID().uuidString)!,
                                      isInstalled: { $0.rawValue == "com.spinnet.smart-jump" },
                                      review: { _ in throw PluginUpdateError.offline }, install: { _ in })
    model.runListingInBackground = { $0() }
    model.deliver = { $0() }
    model.listReleases = { _, _ in
        PluginRepositoryListing(plugins: [
            PublishedPlugin(id: PluginID(rawValue: "com.spinnet.smart-jump"), releaseTitle: "Smart Jump", version: "1.3.0"),
            PublishedPlugin(id: PluginID(rawValue: "com.spinnet.dictionary"), releaseTitle: "Dictionary", version: "0.4.1"),
            PublishedPlugin(id: PluginID(rawValue: "com.spinnet.focus"), releaseTitle: "Focus", version: "1.0.0")
        ], isTruncated: false)
    }
    return model
}


/// Paints over the spinner only. The spinner stays in the accessibility
/// tree and the rest of the view is still compared by the shared twin.
private final class PluginLibrarySpinnerMask: PluginLibraryLayout {
    private let content: PluginLibraryLayout
    private let mask = NSView()
    private let maskFrame: NSRect
    private let tint: NSColor

    init(_ content: PluginLibraryLayout, frame: NSRect, tint: NSColor) {
        self.content = content
        maskFrame = frame
        self.tint = tint
        super.init()
        mask.wantsLayer = true
        mask.setAccessibilityElement(false)
        addSubview(content)
        addSubview(mask)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }
    override func measure(width: CGFloat) -> NSSize { content.measure(width: width) }

    override func placeContent() {
        content.frame = bounds
        mask.frame = maskFrame
    }

    override func updateLayerColors() { mask.layer?.backgroundColor = tint.cgColor }
}
