import AppKit
import SpinnetCore

final class PluginLibraryPanelView: PluginLibraryLayout {
    struct Inputs {
        let editor: HostConfigurationEditor
        let app: AppBundleIdentifier?
        let selectedMenuIndex: Int
        let placementMessage: String?
        let libraryPresetsForQuery: (String, LibraryFilter) -> [MenuItemPreset]
        let libraryFilters: [LibraryFilter]
        let onPresetPlacement: (String, Int) -> Bool
        let onInstallPlugin: () -> Void
        let pluginSource: (PluginID) -> PluginInstallationSource
        let onPluginSettings: (PluginID) -> Void
        let onRemovePlugin: (MenuItemPreset) -> Void
        let refusedPluginsForQuery: (String) -> [RefusedPlugin]
        let onRemoveRefusedPlugin: (RefusedPlugin) -> Void
        let pluginUpdates: PluginUpdatesModel?
        let repositories: PluginRepositoryModel?
        let tab: PluginLibraryPresentation.Tab
        let selectTab: (PluginLibraryPresentation.Tab) -> Void
    }

    private var inputs: Inputs
    private(set) var tab: PluginLibraryPresentation.Tab
    private(set) var searchText = ""
    private var libraryFilter: LibraryFilter = .all
    private var libraryList: PluginLibraryPresentation.LibraryList = .installed
    private var marketplaceFilter: PluginLibraryPresentation.MarketplaceFilter = .all
    private var marketplaceSort: PluginLibraryPresentation.MarketplaceSort = .newest
    private let tabs: PluginLibraryTabsView
    let searchRow = PluginLibrarySearchRowView()
    private var filters: PluginLibraryFiltersView?
    private let discover: PluginLibraryDiscoverCardView
    private var listTabs: PluginLibraryListTabsView?
    private var marketplace: MarketplaceListView?
    private let libraryScroll = PluginLibraryScrollView()
    private let marketplaceScroll = PluginLibraryScrollView()
    private let placement = HostLabel.library("", size: 11.5, color: HostStyle.Chrome.secondary)
    private let libraryRefresh: LibraryRefreshToolButton?
    private let marketplaceRefresh: MarketplaceRefreshToolButton?
    private let sheetAnchor = NSViewController()
    private var addsRepository = false
    private lazy var addPresenter = HostSheetPresenter(onUserDismiss: { [weak self] in self?.closeAddRepository() },
                                                      onDidDismiss: { [weak self] in self?.setNeedsModelUpdate() })
    private lazy var reviewPresenter = HostSheetPresenter(onUserDismiss: { [weak self] in
        self?.inputs.repositories?.cancelReview()
    }, onDidDismiss: { [weak self] in self?.setNeedsModelUpdate() })
    private var didShowMarketplace = false

    init(inputs: Inputs) {
        self.inputs = inputs
        tab = inputs.tab
        libraryRefresh = inputs.pluginUpdates.map(LibraryRefreshToolButton.init)
        marketplaceRefresh = inputs.repositories.map(MarketplaceRefreshToolButton.init)
        // Closures are installed after initialization so the controls never own the panel.
        let selection = PluginLibraryTabSelection()
        tabs = PluginLibraryTabsView(tab: inputs.tab) { selection.onSelect?($0) }
        discover = PluginLibraryDiscoverCardView { selection.onSelect?(.marketplace) }
        super.init()
        selection.onSelect = { [weak self] in self?.select($0) }
        group(localized("Plugin Library"))
        let anchor = NSView()
        anchor.setAccessibilityElement(false)
        sheetAnchor.view = anchor
        addSubview(anchor)
        for view in [tabs, searchRow, discover, libraryScroll, placement] as [NSView] { addSubview(view) }
        placement.alignment = .center
        libraryScroll.list.insets = NSEdgeInsets(top: 10, left: 0, bottom: 8, right: 0)
        searchRow.onSearch = { [weak self] text in
            guard let self, searchText != text else { return }
            searchText = text
            setNeedsModelUpdate()
        }
        searchRow.options.menuItems = { [weak self] in self?.optionsItems() ?? [] }
        if let updates = inputs.pluginUpdates { observe(updates) }
        if let repositories = inputs.repositories { observe(repositories) }
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window, window !== newWindow {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didEndSheetNotification, object: window)
            addsRepository = false
            addPresenter.update(isPresented: false, over: sheetAnchor) { sheetAnchor }
            reviewPresenter.update(isPresented: false, over: sheetAnchor) { sheetAnchor }
        }
        if let newWindow, newWindow !== window {
            NotificationCenter.default.addObserver(self, selector: #selector(sheetDidEnd),
                                                   name: NSWindow.didEndSheetNotification, object: newWindow)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func sheetDidEnd() { setNeedsModelUpdate() }

    func update(_ inputs: Inputs) {
        self.inputs = inputs
        updateTab(inputs.tab)
        setNeedsModelUpdate()
    }

    private func select(_ tab: PluginLibraryPresentation.Tab) {
        guard tab != self.tab else { return }
        updateTab(tab)
        tabs.update(tab, animated: true)
        inputs.selectTab(tab)
        layoutSubtreeIfNeeded()
    }

    private func updateTab(_ tab: PluginLibraryPresentation.Tab) {
        guard tab != self.tab else { return }
        self.tab = tab
        searchText = ""
        searchRow.reset()
        libraryScroll.contentView.scroll(to: .zero)
        marketplaceScroll.contentView.scroll(to: .zero)
        didShowMarketplace = false
        setNeedsModelUpdate()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           event.charactersIgnoringModifiers == "k", searchRow.focus() { return true }
        return super.performKeyEquivalent(with: event)
    }

    private func optionsItems() -> [NSMenuItem] {
        switch tab {
        case .library:
            var items: [NSMenuItem] = [HostMenuItem(localized("Install or Update Plugin…"), action: inputs.onInstallPlugin)]
            if let updates = inputs.pluginUpdates {
                let automatic = HostMenuItem(localized("Update Plugins automatically")) { updates.checksAutomatically.toggle() }
                automatic.state = updates.checksAutomatically ? .on : .off
                items += [.separator(), automatic]
                items += PluginUpdateControlsView.menuItems(updates)
            }
            return items
        case .marketplace:
            let repositories = inputs.repositories.map {
                MarketplaceRepositoryItemsView.items(repositories: $0) { [weak self] in self?.openAddRepository() }
            } ?? []
            return repositories + [.separator(), HostMenuItem(localized("Install Plugin from File…"), action: inputs.onInstallPlugin)]
        }
    }

    private func openAddRepository() {
        addsRepository = true
        synchronizeSheets()
    }

    private func closeAddRepository() {
        addsRepository = false
        synchronizeSheets()
    }

    private func synchronizeSheets() {
        guard let repositories = inputs.repositories else { return }
        if !addsRepository || window?.attachedSheet == nil {
            addPresenter.update(isPresented: addsRepository, over: sheetAnchor) {
                AddRepositorySheetViewController(repositories: repositories, onClose: { [weak self] in self?.closeAddRepository() })
            }
        }
        let review = tab == .marketplace ? repositories.pendingReview : nil
        if let review {
            guard window?.attachedSheet == nil || reviewPresenter.isPresented else { return }
            reviewPresenter.update(isPresented: true, over: sheetAnchor) {
                MarketplaceInstallSheetViewController(installation: review, onCancel: { [weak self] in
                    repositories.cancelReview()
                    self?.synchronizeSheets()
                }, onInstall: { [weak self] in
                    repositories.confirmReview()
                    self?.synchronizeSheets()
                })
            }
        } else {
            reviewPresenter.update(isPresented: false, over: sheetAnchor) { self.sheetAnchor }
        }
    }

    override func applyModelState() {
        let library = tab == .library
        tabs.update(tab)
        searchRow.update(tab: tab)
        searchRow.setRefresh(library ? libraryRefresh : marketplaceRefresh)
        if let updates = inputs.pluginUpdates { libraryRefresh?.update(updates) }
        if let repositories = inputs.repositories { marketplaceRefresh?.update(repositories) }
        filters?.removeFromSuperview()
        let filters = makeFilters()
        self.filters = filters
        addSubview(filters, positioned: .below, relativeTo: discover)
        for view in [discover, libraryScroll, placement] { view.isHidden = !library }
        listTabs?.isHidden = !library
        if library {
            marketplace?.removeFromSuperview()
            marketplace = nil
            updateLibrary()
        } else if let repositories = inputs.repositories {
            if window != nil && !didShowMarketplace {
                didShowMarketplace = true
                if !repositories.isPresented { repositories.open() }
                else if repositories.listing == .idle { repositories.refresh() }
            }
            marketplace?.removeFromSuperview()
            let view = MarketplaceListView(repositories: repositories, search: searchText, filter: marketplaceFilter,
                                           sort: marketplaceSort, scroll: marketplaceScroll) { [weak self] in
                self?.marketplaceSort = $0
                self?.setNeedsModelUpdate()
            }
            marketplace = view
            addSubview(view)
        }
        synchronizeSheets()
        needsLayout = true
    }

    private func makeFilters() -> PluginLibraryFiltersView {
        if tab == .marketplace {
            let chips = PluginLibraryPresentation.MarketplaceFilter.allCases.map { filter in
                PluginLibraryFilterChipView(title: filter.title, icon: filter.icon, isSelected: filter == marketplaceFilter) { [weak self] in
                    self?.marketplaceFilter = filter
                    self?.setNeedsModelUpdate()
                }
            }
            return PluginLibraryFiltersView(label: localized("Filter Marketplace"), chips: chips)
        }
        let active = inputs.libraryFilters.contains(libraryFilter) ? libraryFilter : .all
        let more = Array(inputs.libraryFilters.dropFirst(5))
        let chips = inputs.libraryFilters.prefix(5).map { filter in
            PluginLibraryFilterChipView(title: filter.title, icon: PluginLibraryPresentation.icon(for: filter), isSelected: filter == active) { [weak self] in
                self?.libraryFilter = filter
                self?.setNeedsModelUpdate()
            }
        }
        var button: PluginLibraryButton?
        if !more.isEmpty {
            let selected = more.contains(active)
            let capsule = PluginLibraryCapsule([PluginLibraryGlyphView(.dotsThree, size: 15, color: selected ? .white : HostStyle.Chrome.body)],
                                               padding: 0, height: 28, width: 34)
            if selected { capsule.fill = { let c = HostStyle.accentGradient; return (c.top, c.bottom) } }
            let menu = PluginLibraryButton(title: localized("More Plugin Tags"), content: capsule)
            menu.menuItems = { [weak self] in
                more.map { filter in
                    HostMenuItem(filter.title) {
                        self?.libraryFilter = filter
                        self?.setNeedsModelUpdate()
                    }
                }
            }
            button = menu
        }
        return PluginLibraryFiltersView(label: localized("Filter Library by Plugin Tag"), chips: chips, more: button)
    }

    private func updateLibrary() {
        let filter = inputs.libraryFilters.contains(libraryFilter) ? libraryFilter : .all
        let presets = inputs.libraryPresetsForQuery(searchText, filter)
        let refused = inputs.refusedPluginsForQuery(searchText)
        listTabs?.removeFromSuperview()
        let tabs = PluginLibraryListTabsView(installed: presets.count, updates: inputs.pluginUpdates?.availableUpdateCount,
                                             selected: libraryList) { [weak self] in
            guard let self, libraryList != $0 else { return }
            libraryList = $0
            setNeedsModelUpdate()
            HostMotion.settle.animate { self.layoutSubtreeIfNeeded() }
        }
        listTabs = tabs
        addSubview(tabs, positioned: .below, relativeTo: libraryScroll)
        placement.text = inputs.placementMessage ?? localized("Drag a Plugin onto the Menu.")
        var rows: [NSView] = []
        switch libraryList {
        case .installed:
            if presets.isEmpty && refused.isEmpty {
                rows.append(PluginLibraryEmptyStateView(
                    title: searchText.isEmpty ? localized("No Plugins Installed") : localized("No Presets Found"),
                    detail: searchText.isEmpty ? localized("Browse the Marketplace or install a Plugin from a file.")
                        : localized("Try a different search.")))
            }
            rows += presets.map { makeRow($0, draggable: true) }
            if !refused.isEmpty {
                let label = HostLabel.panelSectionLabel(localized("Refused · \(refused.count)"), color: HostStyle.Chrome.refused)
                let inset = PluginLibraryStack()
                inset.insets = NSEdgeInsets(top: 6, left: 4, bottom: 0, right: 4)
                inset.setViews([label], spacing: 0)
                rows.append(inset)
                rows += refused.map { plugin in
                    RefusedPluginRowView(plugin: plugin, source: inputs.pluginSource(plugin.id).localizedTitle,
                                         updates: inputs.pluginUpdates) { [weak self] in
                        self?.inputs.onRemoveRefusedPlugin(plugin)
                    }
                }
            }
        case .updates:
            if let updates = inputs.pluginUpdates {
                let available = presets.filter { updates.status(for: $0.pluginID) == .available }
                rows.append(PluginUpdatesListView(updates: updates, presets: available) { makeRow($0, draggable: false) })
            }
        }
        libraryScroll.list.setViews(rows, spacing: 8)
    }

    private func makeRow(_ preset: MenuItemPreset, draggable: Bool) -> PluginLibraryRowView {
        let configuration = inputs.editor.configuration
        let slots = configuration.menu.slots(for: inputs.app)
        let occupied = slots.indices.contains(inputs.selectedMenuIndex) && slots[inputs.selectedMenuIndex].item != nil
        let numbers = slots.enumerated().compactMap { index, slot -> Int? in
            guard let item = slot.item,
                  configuration.actions.first(where: { $0.id == item.primaryActionID })?.pluginID == preset.pluginID else { return nil }
            return index + 1
        }
        let help: String
        if !preset.isAvailable { help = localized("This Preset is unavailable") }
        else if preset.readiness != .readyToUse { help = localized("This Preset requires setup before it can be added") }
        else if occupied { help = localized("Drag this Preset to an empty Slot to add it") }
        else { help = localized("Add to selected empty Slot or drag it to a Slot") }
        let place = numbers.isEmpty ? localized("Not in Menu") : localized("In Slot \(numbers.map(String.init).joined(separator: ", "))")
        return PluginLibraryRowView(preset: preset, version: inputs.editor.installedPlugins.manifest(preset.pluginID)?.version.description ?? "",
                                    place: place, source: inputs.pluginSource(preset.pluginID).localizedTitle, updates: inputs.pluginUpdates,
                                    help: help, canFillSelectedSlot: !occupied && preset.isAvailable, draggable: draggable,
                                    onFill: { [weak self] in
            guard let self, preset.isAvailable else { return }
            _ = inputs.onPresetPlacement(preset.id, inputs.selectedMenuIndex)
        }, onSettings: { [weak self] in
            self?.inputs.onPluginSettings(preset.pluginID)
        }, onRemove: { [weak self] in
            self?.inputs.onRemovePlugin(preset)
        })
    }

    override var intrinsicContentSize: NSSize { NSSize(width: PluginLibraryPresentation.width, height: NSView.noIntrinsicMetric) }

    override func placeContent() {
        let width = max(1, bounds.width - 32)
        place(tabs, x: 16, y: 16, width: width, height: 34)
        place(searchRow, x: 16, y: 62, width: width, height: 32)
        if let filters { place(filters, x: 16, y: 104, width: filters.measure(width: width).width, height: 28) }
        if tab == .marketplace, let marketplace {
            place(marketplace, x: 16, y: 132, width: width, height: max(0, bounds.height - 132))
        } else if let listTabs, tab == .library {
            let card = discover.measure(width: width)
            place(discover, x: 16, y: 146, width: width, height: card.height)
            let top = 146 + card.height + 14
            let tabsHeight = listTabs.measure(width: width).height
            place(listTabs, x: 16, y: top, width: width, height: tabsHeight)
            let footer = placement.librarySize(width: width - 16)
            let end = max(top + tabsHeight, bounds.height - footer.height - 20)
            place(libraryScroll, x: 16, y: top + tabsHeight, width: width, height: end - top - tabsHeight)
            libraryScroll.layoutList()
            place(placement, x: 16 + (width - footer.width) / 2, y: end + 6, width: footer.width, height: footer.height)
        }
    }
}

private final class PluginLibraryTabSelection {
    var onSelect: ((PluginLibraryPresentation.Tab) -> Void)?
}
