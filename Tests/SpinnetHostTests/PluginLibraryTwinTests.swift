import AppKit
@testable import SpinnetCore
import SwiftUI
import XCTest
@testable import SpinnetHost

@MainActor
final class PluginLibraryTwinTests: XCTestCase {
    func testTabsAndSearch() throws {
        let editor = try makeEditor()
        for tab: MenuEditorView.Tab in [.library, .marketplace] {
            let original = fixtureOriginal(editor: editor, tab: tab)
            try twin("library-tabs/\(tab)", width: 420) {
                PluginLibraryTabsView(tab: tab, select: { _ in })
            } swiftUI: { original.tabs }
            for query in ["", "Clipboard"] {
                let reference = fixtureOriginal(editor: editor, tab: tab, search: query)
                // SwiftUI's borderless options Menu drops its label and help
                // from the dump; the port exposes them, checked below.
                try twin("library-search/\(tab)/\(query.isEmpty ? "empty" : "filled")", width: 420,
                         compareAccessibility: false) {
                    let search = PluginLibrarySearchRowView()
                    search.update(tab: tab)
                    search.field.stringValue = query
                    search.options.menuItems = { [] }
                    return search
                } swiftUI: { reference.searchRow }
            }
            let search = PluginLibrarySearchRowView()
            search.update(tab: tab)
            search.options.menuItems = { [] }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 60), styleMask: [.borderless],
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
        try twin("library-tool-button") {
            PluginLibraryToolButton(icon: .trash, label: label, size: 30, action: {})
        } swiftUI: {
            CircleToolButton(icon: .trash, label: label, size: 30, action: {})
        }
        try twin("library-icon-button") {
            PluginLibraryIconButton(icon: .trash, label: label, action: {})
        } swiftUI: {
            PanelIconButton(icon: .trash, label: label, action: {})
        }
    }

    func testFilterSetsAndListTabs() throws {
        let editor = try makeEditor()
        let filters: [LibraryFilter] = [.all, .tag(.text), .tag(.apps), .tag(.files)]
        for tab: MenuEditorView.Tab in [.library, .marketplace] {
            let original = fixtureOriginal(editor: editor, tab: tab, filters: filters)
            let library = tab == .library
            let cases = library ? filters.map { ($0.title, MenuEditorView.icon(for: $0)) }
                : MenuEditorView.MarketplaceFilter.allCases.map { ($0.title, $0.icon) }
            let label = library ? localized("Filter Library by Plugin Tag") : localized("Filter Marketplace")
            try twin("filter-set/\(tab)", width: 420) {
                PluginLibraryFiltersView(label: label, chips: cases.enumerated().map { index, item in
                    PluginLibraryFilterChipView(title: item.0, icon: item.1, isSelected: index == 0, action: {})
                })
            } swiftUI: { original.chips }
        }
        for selected: MenuEditorView.LibraryList in [.installed, .updates] {
            let original = fixtureOriginal(editor: editor, list: selected)
            for count in [0, 1] {
                try twin("library-list-tabs/\(selected)/\(count)", width: 420) {
                    PluginLibraryListTabsView(installed: 9, updates: count, selected: selected, select: { _ in })
                } swiftUI: {
                    HStack(spacing: 22) {
                        original.listTab(.installed, title: localized("Installed (9)"), dot: false)
                        original.listTab(.updates, title: localized("Updates (\(count))"), dot: count > 0)
                        Spacer(minLength: 0)
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(SwiftUIHostStyle.Chrome.line(0.10)).frame(height: 0.5)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(localized("Installed or Updates"))
                }
            }
        }
    }

    func testFilterChipsAndDiscoverCard() throws {
        for scale: CGFloat in [1, 1.5] {
            for selected in [false, true] {
                let title = localized("Not Installed")
                try twin("library-chip/\(selected)/scale=\(scale)", scale: scale) {
                    PluginLibraryFilterChipView(title: title, icon: .downloadSimple, isSelected: selected, action: {})
                } swiftUI: {
                    FilterChip(title: title, icon: .downloadSimple, isSelected: selected, action: {})
                }
            }
            try twin("library-discover/scale=\(scale)", width: 420, scale: scale) {
                PluginLibraryDiscoverCardView(browse: {})
            } swiftUI: { DiscoverCard(browse: {}) }
        }
    }

    func testLibraryRowsAndEmptyStates() throws {
        let editor = try makeEditor()
        for reason: ActionUnavailableReason? in [nil, .externalAppMissing("Spotify")] {
            let preset = MenuItemPreset(pluginID: PluginID("com.example.spotify"), name: "Spotify",
                                        commands: [], declaration: .init(), unavailableReason: reason)
            let help = localized("Add to selected empty Slot or drag it to a Slot")
            try twin("library-row/\(preset.isAvailable)", width: 420) {
                PluginLibraryRowView(preset: preset, version: "1.3.0", place: "In Slot 1, 7", source: "Local file",
                                     updates: nil, help: help, canFillSelectedSlot: preset.isAvailable,
                                     onFill: {}, onSettings: {}, onRemove: {})
            } swiftUI: {
                PluginLibraryRow(preset: preset, version: "1.3.0", place: "In Slot 1, 7", source: "Local file",
                                 updates: nil, help: help, canFillSelectedSlot: preset.isAvailable, onFill: {}, onSettings: {}, onRemove: {})
            }
        }
        let refused = RefusedPlugin(id: PluginID("com.example.refused"), manifest: nil, reason: "This Plugin needs a newer Spinnet.")
        try twin("library-row/refused", width: 420) {
            RefusedPluginRowView(plugin: refused, source: PluginInstallationSource.unknown.localizedTitle, updates: nil, remove: {})
        } swiftUI: {
            fixtureOriginal(editor: editor).refusedPluginRow(refused)
        }
        for (title, detail) in [("No Plugins Installed", "Browse the Marketplace or install a Plugin from a file."),
                                ("No Presets Found", "Try a different search.")] {
            try twin("library-empty/\(title)", width: 420) {
                PluginLibraryEmptyStateView(title: title, detail: detail)
            } swiftUI: {
                fixtureOriginal(editor: editor).emptyState(title: title, detail: detail)
            }
        }
    }

    func testMarketplaceRows() throws {
        let plugin = PublishedPlugin(id: PluginID("com.spinnet.dictionary"), releaseTitle: "Dictionary", version: "0.4.1")
        for state: PluginRepositoryModel.InstallState in [.available, .installed, .awaitingReview, .failed("Could not connect.")] {
            try twin("marketplace-row/\(state)", width: 420) {
                MarketplaceRowView(plugin: plugin, state: state, isBusy: false, install: {})
            } swiftUI: { MarketplaceRow(plugin: plugin, state: state, isBusy: false, install: {}) }
        }
        let spinner = NSRect(x: 394, y: 20, width: 16, height: 16)
        let glass = HostStyle.Chrome.glass(1)
        try twin("marketplace-row/downloading", width: 420) {
            PluginLibrarySpinnerMask(MarketplaceRowView(plugin: plugin, state: .downloading, isBusy: true, install: {}),
                                     frame: spinner, tint: glass)
        } swiftUI: {
            MarketplaceRow(plugin: plugin, state: .downloading, isBusy: true, install: {})
                .maskLibrarySpinner(spinner, tint: glass)
        }
    }

    func testMarketplaceFiltersAndSort() throws {
        let repositories = fixtureRepositories()
        repositories.open()
        for filter in MenuEditorView.MarketplaceFilter.allCases {
            for sort: MenuEditorView.MarketplaceSort in [.newest, .name] {
                try twin("marketplace/\(filter)/\(sort)", width: 420) {
                    let view = MarketplaceListView(repositories: repositories, search: "", filter: filter, sort: sort, onSort: { _ in })
                    view.heightAnchor.constraint(equalToConstant: 360).isActive = true
                    return view
                } swiftUI: {
                    MarketplaceList(repositories: repositories, search: "", filter: filter, sort: .constant(sort)).frame(height: 360)
                }
            }
        }
    }

    func testUpdateControlsListAndBanner() throws {
        let installed = try updateManifest(version: "1.0.0")
        let next = try updateManifest(version: "2.0.0")
        let updates = PluginUpdatesModel(manifests: { [installed] }, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        updates.runInBackground = { _, work in work() }
        updates.deliver = { $0() }
        let checkDate = Date().addingTimeInterval(-2 * 24 * 60 * 60)
        updates.now = { checkDate }
        let offer = makeOffer(next)
        let preset = MenuItemPreset(pluginID: installed.id, name: installed.name, commands: [], declaration: .init())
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
                try twin("plugin-update-controls/checking") {
                    let controls = PluginUpdateControlsView(updates: updates, pluginID: installed.id, pluginName: installed.name)
                    return PluginLibrarySpinnerMask(controls, frame: spinner, tint: background)
                } swiftUI: {
                    PluginUpdateControls(updates: updates, pluginID: installed.id, pluginName: installed.name)
                        .maskLibrarySpinner(spinner, tint: background)
                }
            } else {
                try twin("plugin-update-controls/\(status)") {
                    PluginUpdateControlsView(updates: updates, pluginID: installed.id, pluginName: installed.name)
                } swiftUI: {
                    PluginUpdateControls(updates: updates, pluginID: installed.id, pluginName: installed.name)
                }
            }
            let presets = status == .available ? [preset] : []
            try twin("plugin-updates-list/\(status)", width: 420) {
                PluginUpdatesListView(updates: updates, presets: presets) { HostLabel.library($0.name) }
            } swiftUI: { UpdatesList(updates: updates, presets: presets, rows: { Text($0.name).hostFont(size: 13) }) }
            if status == .checking {
                let spinner = NSRect(x: 27, y: 12, width: 16, height: 16)
                let backdrop = HostStyle.dynamic(light: 0xE5EAF4, dark: 0x292B30)
                let tint = backdrop.blended(withFraction: 0.08, of: .controlAccentColor) ?? backdrop
                try twin("plugin-updates-banner/checking", width: 420) {
                    PluginLibrarySpinnerMask(PluginUpdatesBannerView(updates: updates), frame: spinner, tint: tint)
                } swiftUI: {
                    PluginUpdatesBanner(updates: updates).maskLibrarySpinner(spinner, tint: tint)
                }
            } else {
                try twin("plugin-updates-banner/\(status)", width: 420) {
                    PluginUpdatesBannerView(updates: updates)
                } swiftUI: { PluginUpdatesBanner(updates: updates) }
            }
        }
    }

    func testSheets() throws {
        let repositories = fixtureRepositories()
        for value in ["", "example/plugins"] {
            try twin("add-repository/\(value.isEmpty ? "empty" : "filled")", width: 440) {
                let sheet = AddRepositorySheetViewController(repositories: repositories, onClose: {})
                sheet.repositoryField.stringValue = value
                return sheet.view
            } swiftUI: { AddRepositorySheet(repositories: repositories, input: value) }
        }

        let installed = try updateManifest(version: "1.0.0")
        let next = try updateManifest(version: "2.0.0")
        let item = PluginUpdatesModel.Confirmation.Item(installed: installed, offer: makeOffer(next))
        let installedOther = try updateManifest(version: "1.0.0", id: "com.example.other")
        let nextOther = try updateManifest(version: "2.0.0", id: "com.example.other")
        let other = PluginUpdatesModel.Confirmation.Item(installed: installedOther, offer: makeOffer(nextOther))
        let confirmation = PluginUpdatesModel.Confirmation(items: [item, other])
        try twin("review-plugin-updates", width: 600) {
            PluginUpdateReviewSheetViewController(confirmation: confirmation, onDecline: {}, onUpdate: {}).view
        } swiftUI: {
            PluginUpdateReviewSheet(confirmation: confirmation, onDecline: {}, onUpdate: {})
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
        for tab: MenuEditorView.Tab in [.library, .marketplace] {
            let presets = model.menuEditor.libraryPresets(matching: "", filter: .all)
            for scale: CGFloat in [1, 1.5] {
                // SwiftUI's borderless options Menu drops its label and help
                // from the dump; the port exposes them, checked below.
                try twin("plugin-library/\(tab)/scale=\(scale)", width: 452, scale: scale, compareAccessibility: false) {
                    let panel = PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: tab, repositories: repositories,
                                                                                updates: model.pluginUpdates, presets: { _, _ in presets }))
                    panel.heightAnchor.constraint(equalToConstant: 712).isActive = true
                    return panel
                } swiftUI: {
                    MenuEditorView(editor: editor, selectedMenuIndex: .constant(0), placementMessage: nil,
                                   libraryPresetsForQuery: { _, _ in presets }, onPresetPlacement: { _, _ in false },
                                   pluginUpdates: model.pluginUpdates, repositories: repositories, tab: .constant(tab))
                        .frame(height: 712)
                }
            }
            let options = localized(tab == .library ? "Install Plugins and update settings" : "Repositories")
            try assertAccessibility(
                of: PluginLibraryPanelView(inputs: fixturePanelInputs(editor: editor, tab: tab, repositories: repositories,
                                                                    updates: model.pluginUpdates, presets: { _, _ in presets })),
                matches: MenuEditorView(editor: editor, selectedMenuIndex: .constant(0), placementMessage: nil,
                                        libraryPresetsForQuery: { _, _ in presets }, onPresetPlacement: { _, _ in false },
                                        pluginUpdates: model.pluginUpdates, repositories: repositories, tab: .constant(tab)),
                size: NSSize(width: 452, height: 712),
                extras: ["AXPopUpButton name=\"\(options)\" help=\"\(options)\""]
            )
        }
    }

    /// Compares the panel's accessibility with the SwiftUI editor's, allowing
    /// only `extras`: elements the port exposes that SwiftUI's dump drops.
    private func assertAccessibility(of panel: NSView, matches original: some View, size: NSSize, extras: [String],
                                     file: StaticString = #filePath, line: UInt = #line) throws {
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        for name in ["AXManualAccessibility", "AXEnhancedUserInterface"] where NSApp.responds(to: setter) {
            _ = NSApp.perform(setter, with: NSNumber(value: true), with: name as NSString)
        }
        let appearance = try XCTUnwrap(NSAppearance(named: .aqua))
        func window() -> NSWindow {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 2000, height: 1500), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = appearance
            window.contentView = NSView()
            return window
        }
        let originalWindow = window()
        defer { originalWindow.close() }
        let swiftView = NSHostingView(rootView: original.frame(width: size.width, height: size.height))
        originalWindow.contentView?.addSubview(swiftView)
        swiftView.frame = NSRect(origin: .zero, size: size)
        swiftView.layoutSubtreeIfNeeded()
        let panelWindow = window()
        defer { panelWindow.close() }
        panelWindow.contentView?.addSubview(panel)
        panel.frame = NSRect(origin: .zero, size: size)
        panel.layoutSubtreeIfNeeded()
        let differences = BoardAccessibilityDifference.compare(accessibilityDump(of: swiftView), accessibilityDump(of: panel))
        let isExtra = { (difference: String, extra: String) in difference.hasPrefix("Extra \(extra)") }
        XCTAssertEqual(differences.filter { difference in !extras.contains { isExtra(difference, $0) } }, [],
                       file: file, line: line)
        for extra in extras {
            XCTAssertTrue(differences.contains { isExtra($0, extra) }, "No \(extra) in \(differences)", file: file, line: line)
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

    private func fixtureOriginal(editor: HostConfigurationEditor, tab: MenuEditorView.Tab = .library,
                                 repositories: PluginRepositoryModel? = nil, presets: [MenuItemPreset] = [], search: String = "",
                                 filters: [LibraryFilter] = [.all], list: MenuEditorView.LibraryList = .installed) -> MenuEditorView {
        MenuEditorView(editor: editor, selectedMenuIndex: .constant(0), placementMessage: nil,
                       libraryPresetsForQuery: { _, _ in presets }, libraryFilters: filters, onPresetPlacement: { _, _ in false },
                       repositories: repositories, tab: .constant(tab), searchText: search, libraryList: list)
    }
}

@MainActor
func fixturePanelInputs(editor: HostConfigurationEditor, tab: MenuEditorView.Tab, repositories: PluginRepositoryModel? = nil,
                        updates: PluginUpdatesModel? = nil, presets: @escaping (String, LibraryFilter) -> [MenuItemPreset] = { _, _ in [] },
                        install: @escaping () -> Void = {}, selectTab: @escaping (MenuEditorView.Tab) -> Void = { _ in }) -> PluginLibraryPanelView.Inputs {
    PluginLibraryPanelView.Inputs(editor: editor, app: nil, selectedMenuIndex: 0, placementMessage: nil, libraryPresetsForQuery: presets,
                                  libraryFilters: [.all], onPresetPlacement: { _, _ in true }, onInstallPlugin: install,
                                  pluginSource: { _ in .unknown }, onPluginSettings: { _ in }, onRemovePlugin: { _ in },
                                  refusedPluginsForQuery: { _ in [] }, onRemoveRefusedPlugin: { _ in }, pluginUpdates: updates,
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

private extension View {
    func maskLibrarySpinner(_ frame: NSRect, tint: NSColor) -> some View {
        overlay(alignment: .topLeading) {
            Rectangle().fill(Color(nsColor: tint))
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }
}
