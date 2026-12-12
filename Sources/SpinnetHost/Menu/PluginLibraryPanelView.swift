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
    private var showsUpdates = false
    private var marketplaceFilter: PluginLibraryPresentation.MarketplaceFilter = .all
    private var marketplaceSort: PluginLibraryPresentation.MarketplaceSort = .newest
    private let tabs: CapsuleSegmentedControl
    private let tabGroup = PluginLibraryLayout()
    private let sectionSpacing: CGFloat = 14
    let searchRow = PluginLibrarySearchRowView()
    private var filters: PluginLibraryFiltersView?
    private let discover: SettingsTextLinkButton
    private var detail: MarketplaceDetailsView?
    private var detailPlugin: PublishedPlugin?
    private var detailSource: PluginUpdateSource?
    private var showsDetails = false
    private lazy var navigation = MarketplaceNavigationView(back: { [weak self] in self?.showMarketplaceList() },
                                                            forward: { [weak self] in self?.showMarketplaceDetails() })
    private var marketplace: MarketplaceListView?
    private let libraryScroll = PluginLibraryScrollView()
    private let placement = HostLabel.library("", size: 11.5, color: HostStyle.Chrome.secondary)
    private let libraryRefresh: LibraryRefreshToolButton?
    private let marketplaceRefresh: MarketplaceRefreshToolButton?
    private var repositoryPicker: PluginLibraryButton?
    private var repositoryPickerSource: PluginUpdateSource?
    private lazy var sortPicker = SettingsCapsulePopUpButton(label: localized("Sort by: Newest"),
                                                             titles: [localized("Newest"), localized("Name")],
                                                             selectedIndex: 0) { [weak self] index in
        self?.marketplaceSort = index == 0 ? .newest : .name
        self?.setNeedsModelUpdate()
    }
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
        tabs = CapsuleSegmentedControl(titles: [localized("Library"), localized("Marketplace")],
                                       selectedIndex: inputs.tab == .library ? 0 : 1,
                                       icons: [.books, .storefront]) { selection.onSelect?($0 == 0 ? .library : .marketplace) }
        discover = SettingsTextLinkButton(title: localized("Discover More Plugins")) { selection.onSelect?(.marketplace) }
        super.init()
        selection.onSelect = { [weak self] in self?.select($0) }
        group(localized("Plugin Library"))
        let anchor = NSView()
        anchor.setAccessibilityElement(false)
        sheetAnchor.view = anchor
        addSubview(anchor)
        tabGroup.group(localized("Library or Marketplace"))
        tabs.autoresizingMask = [.width, .height]
        tabGroup.addSubview(tabs)
        for view in [tabGroup, searchRow, libraryScroll, placement, navigation] as [NSView] { addSubview(view) }
        discover.setAccessibilityLabel(localized("Discover More Plugins in the Marketplace"))
        placement.alignment = .center
        libraryScroll.list.insets.bottom = HostStyle.Settings.Space.s2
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
        inputs.selectTab(tab)
        layoutSubtreeIfNeeded()
    }

    private func updateTab(_ tab: PluginLibraryPresentation.Tab) {
        guard tab != self.tab else { return }
        self.tab = tab
        searchText = ""
        searchRow.reset()
        libraryScroll.contentView.scroll(to: .zero)
        marketplace?.removeFromSuperview()
        marketplace = nil
        detail?.removeFromSuperview()
        detail = nil
        showsDetails = false
        detailPlugin = nil
        detailSource = nil
        didShowMarketplace = false
        setNeedsModelUpdate()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           event.charactersIgnoringModifiers == "k", !showsDetails, searchRow.focus() { return true }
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
        tabs.selectedIndex = library ? 0 : 1
        searchRow.update(tab: tab)
        searchRow.setRefresh(library ? libraryRefresh : marketplaceRefresh)
        if let updates = inputs.pluginUpdates { libraryRefresh?.update(updates) }
        if let repositories = inputs.repositories { marketplaceRefresh?.update(repositories) }
        if library {
            searchRow.setMarketplaceControls(repository: nil, sort: nil)
            updateLibrary()
        } else if let repositories = inputs.repositories {
            updateMarketplace(repositories)
        }
        filters?.removeFromSuperview()
        let filters = makeFilters()
        self.filters = filters
        addSubview(filters)
        searchRow.isHidden = showsDetails
        filters.isHidden = showsDetails
        libraryScroll.isHidden = !library
        placement.isHidden = !library || inputs.placementMessage == nil
        navigation.isHidden = library || detailPlugin == nil
        navigation.update(showingDetails: showsDetails, canGoForward: !showsDetails && detailPlugin != nil)
        synchronizeSheets()
        needsLayout = true
    }

    private func updateMarketplace(_ repositories: PluginRepositoryModel) {
        if window != nil && !didShowMarketplace {
            didShowMarketplace = true
            if !repositories.isPresented { repositories.open() }
            else if repositories.listing == .idle { repositories.refresh() }
        }
        let source = repositories.selectedSource
        if detailSource != source {
            showsDetails = false
            detailPlugin = nil
        } else if let selected = detailPlugin, case .loaded(let listing) = repositories.listing {
            detailPlugin = listing.plugins.first { $0.id == selected.id }
            if detailPlugin == nil { showsDetails = false }
        }
        detail?.removeFromSuperview()
        detail = nil
        marketplace?.isHidden = showsDetails
        if showsDetails, let plugin = detailPlugin {
            let view = MarketplaceDetailsView(plugin: plugin, repository: source, state: repositories.state(for: plugin),
                                              isBusy: repositories.isInstalling, icon: installedIcon(plugin)) {
                repositories.install(plugin)
            }
            detail = view
            addSubview(view)
            return
        }
        if repositoryPickerSource != source || repositoryPicker == nil {
            let label = HostLabel(source.github, style: HostStyle.Settings.Font.body)
            label.lineLimit = 1
            let picker = PluginLibraryButton(title: localized("Repository: \(source.github)"),
                                              content: makeRepositoryCapsule(label))
            picker.menuItems = { [weak self] in
                MarketplaceRepositoryItemsView.items(repositories: repositories) { self?.openAddRepository() }
            }
            repositoryPicker = picker
            repositoryPickerSource = source
        }
        repositoryPicker?.isEnabled = !repositories.isInstalling
        sortPicker.selectedIndex = marketplaceSort == .newest ? 0 : 1
        sortPicker.setAccessibilityLabel(marketplaceSort == .newest ? localized("Sort by: Newest") : localized("Sort by: Name"))
        searchRow.setMarketplaceControls(repository: repositoryPicker, sort: sortPicker)

        let select: (PublishedPlugin) -> Void = { [weak self] in
            guard let self else { return }
            detailPlugin = $0
            detailSource = source
            showMarketplaceDetails()
        }
        if let marketplace {
            marketplace.update(repositories: repositories, search: searchText, filter: marketplaceFilter,
                               sort: marketplaceSort, icon: installedIcon, openDetails: select)
        } else {
            let view = MarketplaceListView(repositories: repositories, search: searchText, filter: marketplaceFilter,
                                           sort: marketplaceSort, icon: installedIcon, openDetails: select)
            marketplace = view
            addSubview(view)
        }
    }

    private func makeRepositoryCapsule(_ title: HostLabel) -> PluginLibraryLayout {
        let icon = PluginLibraryGlyphView(.githubLogo, size: 14, color: HostStyle.Chrome.secondary)
        let caret = PluginLibraryGlyphView(.caretUpDown, size: 12, color: HostStyle.Chrome.secondary)
        let capsule = PluginLibraryCapsule([icon, title, caret], spacing: HostStyle.Settings.Space.s2,
                                           padding: HostStyle.Settings.Space.s3, height: HostStyle.Settings.Control.sm,
                                           width: HostStyle.Settings.sideColumnWidth - 2 * (HostStyle.Settings.Control.sm + HostStyle.Settings.Space.s2))
        // Give the name the available width and keep the caret at the trailing edge.
        capsule.parts.fillsChild = 1
        capsule.stretchesContent = true
        return capsule
    }

    private func installedIcon(_ plugin: PublishedPlugin) -> MenuItemIcon? {
        let installed = inputs.editor.installedPlugins
        guard let manifest = installed.manifest(plugin.id) else { return nil }
        return MenuItemIcon(declaration: manifest.icon, packageRoot: installed.packageRoot(plugin.id))
    }

    private func showMarketplaceList() {
        showsDetails = false
        applyModelState()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(navigation.forward)
    }

    private func showMarketplaceDetails() {
        guard detailPlugin != nil else { return }
        showsDetails = true
        applyModelState()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(navigation.back)
    }

    private func makeFilters() -> PluginLibraryFiltersView {
        if tab == .marketplace {
            let matching = inputs.repositories.map { MarketplaceListView.matchingPlugins(in: $0, search: searchText) } ?? []
            let chips = PluginLibraryPresentation.MarketplaceFilter.allCases.map { filter in
                let count = inputs.repositories.map { repositories in
                    matching.filter { MarketplaceListView.includes($0, filter: filter, in: repositories) }.count
                } ?? 0
                return PluginLibraryFilterChipView(title: filter.title, count: count, isSelected: filter == marketplaceFilter) { [weak self] in
                    self?.marketplaceFilter = filter
                    self?.setNeedsModelUpdate()
                }
            }
            return PluginLibraryFiltersView(label: localized("Filter Marketplace"), chips: chips)
        }
        let active = inputs.libraryFilters.contains(libraryFilter) ? libraryFilter : .all
        let tags = inputs.libraryFilters.filter { $0 != .all }
        let more = Array(tags.dropFirst(2))
        let chips = ([LibraryFilter.all] + tags.prefix(2)).map { filter in
            PluginLibraryFilterChipView(title: filter.title, isSelected: !showsUpdates && filter == active) { [weak self] in
                self?.selectLibraryFilter(filter)
            }
        }
        let updates = PluginLibraryFilterChipView(title: localized("Updates"), count: inputs.pluginUpdates?.availableUpdateCount ?? 0,
                                                  isSelected: showsUpdates) { [weak self] in
            self?.showsUpdates = true
            self?.setNeedsModelUpdate()
        }
        var button: PluginLibraryButton?
        if !more.isEmpty {
            let selected = !showsUpdates && more.contains(active)
            let side = HostStyle.Settings.Control.sm
            let capsule = PluginLibraryCapsule([PluginLibraryGlyphView(.dotsThree, size: 14,
                                                                        color: selected ? .controlAccentColor : HostStyle.Chrome.label)],
                                               padding: 0, height: side, width: side)
            capsule.fill = { (selected ? NSColor.controlAccentColor.withAlphaComponent(0.12) : HostStyle.Settings.fill, nil) }
            capsule.border = { .clear }
            let menu = PluginLibraryButton(title: localized("More Plugin Tags"), content: capsule)
            menu.selected = selected
            menu.menuItems = { [weak self] in
                more.map { filter in
                    let item = HostMenuItem(filter.title) { self?.selectLibraryFilter(filter) }
                    item.state = selected && filter == active ? .on : .off
                    return item
                }
            }
            button = menu
        }
        return PluginLibraryFiltersView(label: localized("Filter Library by Plugin Tag"),
                                        chips: [chips[0], updates] + chips.dropFirst(), more: button)
    }

    private func selectLibraryFilter(_ filter: LibraryFilter) {
        showsUpdates = false
        libraryFilter = filter
        setNeedsModelUpdate()
    }

    private func updateLibrary() {
        let filter = !showsUpdates && inputs.libraryFilters.contains(libraryFilter) ? libraryFilter : .all
        let presets = inputs.libraryPresetsForQuery(searchText, filter)
        placement.text = inputs.placementMessage ?? ""
        let slots = inputs.editor.configuration.menu.slots(for: inputs.app)
        let actions = Dictionary(inputs.editor.configuration.actions.map { ($0.id, $0.pluginID) }, uniquingKeysWith: { first, _ in first })
        var locations: [PluginID: [Int]] = [:]
        for (index, slot) in slots.enumerated() {
            if let action = slot.item?.primaryActionID, let plugin = actions[action] {
                locations[plugin, default: []].append(index + 1)
            }
        }
        func card(_ preset: MenuItemPreset, draggable: Bool) -> PluginLibraryRowView {
            makeRow(preset, slotNumbers: locations[preset.pluginID] ?? [], slotCount: slots.count, draggable: draggable)
        }
        var views: [NSView] = []
        if showsUpdates, let updates = inputs.pluginUpdates {
            let available = presets.filter { updates.status(for: $0.pluginID) == .available }
            views.append(PluginUpdatesListView(updates: updates, presets: available) { card($0, draggable: false) })
        } else if showsUpdates {
            views.append(PluginLibraryEmptyStateView(title: localized("All Plugins are up to date"), detail: ""))
        } else {
            let refused = inputs.refusedPluginsForQuery(searchText)
            if presets.isEmpty && refused.isEmpty {
                let isEmpty = searchText.isEmpty && filter == .all
                let actions: [NSView] = isEmpty ? [
                    PanelPillButton(title: localized("Install Plugin from File…"), prominent: false, action: inputs.onInstallPlugin),
                    PanelPillButton(title: localized("Browse Marketplace"), prominent: true) { [weak self] in self?.select(.marketplace) }
                ] : []
                views.append(PluginLibraryEmptyStateView(
                    title: isEmpty ? localized("No Plugins Installed") : localized("No Presets Found"),
                    detail: isEmpty ? localized("Browse the Marketplace or install a Plugin from a file.")
                        : localized("Try a different search."), actions: actions))
            }
            let onMenu = presets.filter { locations[$0.pluginID] != nil }.sorted {
                (locations[$0.pluginID]?.first ?? 0) < (locations[$1.pluginID]?.first ?? 0)
            }
            let offMenu = presets.filter { locations[$0.pluginID] == nil }
            for (title, members) in [(localized("On the Menu"), onMenu), (localized("Not on the Menu"), offMenu)] where !members.isEmpty {
                views.append(PluginLibrarySectionView(title: title, count: members.count,
                                                      content: PluginLibraryCardGrid(members.map { card($0, draggable: true) })))
            }
            if !refused.isEmpty {
                let stack = PluginLibraryStack()
                stack.alignment = .fill
                stack.setViews(refused.map { plugin in
                    RefusedPluginRowView(plugin: plugin, source: inputs.pluginSource(plugin.id).localizedTitle,
                                         updates: inputs.pluginUpdates) { [weak self] in
                        self?.inputs.onRemoveRefusedPlugin(plugin)
                    }
                }, spacing: HostStyle.Settings.Space.s2)
                views.append(PluginLibrarySectionView(title: localized("Refused"), count: refused.count,
                                                      color: HostStyle.Chrome.refused, content: stack))
            }
        }
        let footer = PluginLibraryStack()
        footer.insets.left = HostStyle.Settings.Space.s1
        footer.setViews([discover], spacing: 0)
        var items = views.map { PluginLibraryStack.Item($0, after: sectionSpacing) }
        if let last = items.popLast() { items.append(.init(last.view, after: HostStyle.Settings.Space.s4)) }
        items.append(.init(footer))
        libraryScroll.list.items = items
    }

    private func makeRow(_ preset: MenuItemPreset, slotNumbers: [Int], slotCount: Int, draggable: Bool) -> PluginLibraryRowView {
        let slots = inputs.editor.configuration.menu.slots(for: inputs.app)
        let occupied = slots.indices.contains(inputs.selectedMenuIndex) && slots[inputs.selectedMenuIndex].item != nil
        let help: String
        if !preset.isAvailable { help = localized("This Preset is unavailable") }
        else if preset.readiness != .readyToUse { help = localized("This Preset requires setup before it can be added") }
        else if occupied { help = localized("Drag this Preset to an empty Slot to add it") }
        else { help = localized("Add to selected empty Slot or drag it to a Slot") }
        let location: String
        switch slotNumbers.count {
        case 0: location = localized("Not on the Menu")
        case 1: location = localized("Slot \(slotNumbers[0])")
        default: location = localized("Slots \(slotNumbers.map(String.init).joined(separator: ", "))")
        }
        return PluginLibraryRowView(preset: preset, version: inputs.editor.installedPlugins.manifest(preset.pluginID)?.version.description ?? "",
                                    place: location, slots: slotNumbers, slotCount: slotCount,
                                    source: inputs.pluginSource(preset.pluginID).localizedTitle, updates: inputs.pluginUpdates,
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

    override func placeContent() {
        let width = bounds.width
        let height = HostStyle.Settings.Control.sm
        let gap = HostStyle.Settings.Space.s3
        let headerEnd = height + gap
        place(tabGroup, x: 0, y: 0, width: width, height: height)
        tabs.frame = tabGroup.bounds
        if showsDetails, let detail {
            place(navigation, x: 0, y: headerEnd, width: width, height: height)
            let top = headerEnd + height + HostStyle.Settings.Space.s4
            place(detail, x: 0, y: top, width: width, height: bounds.height - top)
            return
        }

        let searchHeight = searchRow.measure(width: width).height
        place(searchRow, x: 0, y: headerEnd, width: width, height: searchHeight)
        let chipTop = headerEnd + searchHeight + gap
        let chipHeight = filters?.measure(width: width).height ?? 0
        if let filters { place(filters, x: 0, y: chipTop, width: width, height: chipHeight) }
        let top = chipTop + chipHeight + sectionSpacing
        if tab == .marketplace, let marketplace {
            let end = bounds.height - (navigation.isHidden ? 0 : height + gap)
            place(marketplace, x: 0, y: top, width: width, height: end - top)
            place(navigation, x: 0, y: end + gap, width: width, height: height)
        } else {
            let footer = placement.isHidden ? 0 : placement.librarySize(width: width).height
            let end = bounds.height - (placement.isHidden ? 0 : footer + gap)
            place(libraryScroll, x: 0, y: top, width: width, height: end - top)
            libraryScroll.layoutList()
            place(placement, x: 0, y: end + gap, width: width, height: footer)
        }
    }
}

private final class PluginLibraryTabSelection {
    var onSelect: ((PluginLibraryPresentation.Tab) -> Void)?
}
