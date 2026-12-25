import AppKit
import SpinnetCore

final class PluginLibraryPanelView: PluginLibraryLayout {
    struct Inputs {
        let editor: HostConfigurationEditor
        let app: AppBundleIdentifier?
        /// Read when needed: a hover moves the selection without new inputs.
        let selectedMenuIndex: () -> Int
        let libraryPresetsForQuery: (String, LibraryFilter) -> [MenuItemPreset]
        let libraryFilters: [LibraryFilter]
        let onPresetPlacement: (String, Int) -> Bool
        let onInstallPlugin: () -> Void
        let pluginSource: (PluginID) -> PluginInstallationSource
        /// "Slots 3 and 6", or nil when no Slot uses the Plugin.
        let usedSlots: (PluginID) -> String?
        let onPluginSettings: (PluginID) -> Void
        /// Whether Plugin Settings have anything to show for the Plugin.
        let hasPluginSettings: (PluginManifest) -> Bool
        /// Lists what an installed Plugin still waits for, with Allow.
        let onAllowPlugin: (PluginID) -> Void
        /// The hosts the user added to the ones the Plugin declares.
        let addedHosts: (PluginManifest) -> [String]
        /// A Plugin whose details were asked for elsewhere, until they show.
        let requestedDetails: PluginID?
        let requestedDetailsShown: () -> Void
        let recentUpdates: RecentPluginUpdates.Actions
        let onRemovePlugin: (MenuItemPreset) -> Void
        let refusedPluginsForQuery: (String) -> [RefusedPlugin]
        let onRemoveRefusedPlugin: (RefusedPlugin) -> Void
        let onRemovePublishedPlugin: (PluginID) -> Void
        /// Adds an installed Plugin to the edited Menu, wherever it goes next.
        let onAddToMenu: (PluginID) -> Void
        /// Shows where that is on the stage; nil ends it.
        let onPreviewPlacement: (PluginID?) -> Void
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
    private var marketplaceFilter: PluginLibraryPresentation.MarketplaceFilter = .notInstalled
    private var marketplaceSort: PluginLibraryPresentation.MarketplaceSort = .newest
    private let tabs: [PluginLibraryPaneTitleButton]
    private let tabGroup: PluginLibraryLine
    let searchRow = PluginLibrarySearchRowView()
    private var updatesBlock: PluginUpdatesBlockView?
    private(set) var updateSummary: PluginUpdateSummaryView?
    private var shownSummary: PluginUpdatesModel.Summary?
    private lazy var tagPicker = SettingsColumnPopUpButton(label: localized("Filter Library by Plugin Tag"),
                                                          width: HostStyle.Settings.sideColumnWidth - HostStyle.Settings.librarySearchWidth
                                                              - 2 * HostStyle.Settings.Control.sm - 3 * HostStyle.Settings.Space.s2)
    private lazy var marketplacePicker = SettingsColumnPopUpButton(label: localized("Filter Marketplace"),
                                                                  width: HostStyle.Settings.sideColumnWidth - HostStyle.Settings.marketplaceSearchWidth
                                                                      - HostStyle.Settings.Space.s2)
    private let discover: SettingsTextLinkButton
    /// The Plugin whose details were opened last in this tab.
    private enum DetailsSubject: Equatable {
        case installed(PluginID)
        case published(PublishedPlugin, in: PluginUpdateSource)
    }
    private var subject: DetailsSubject?
    private var showsDetails = false
    private var details: PluginDetailsView?
    /// What the control in the details last offered.
    private var shownControl: DetailsControl?
    private lazy var navigation = PluginDetailsNavigationView(back: { [weak self] in self?.showList() },
                                                              forward: { [weak self] in self?.showDetails() })
    private var marketplace: MarketplaceListView?
    private let libraryScroll = PluginLibraryScrollView()
    private let libraryRefresh: LibraryRefreshToolButton?
    private let marketplaceRefresh: MarketplaceRefreshToolButton?
    private lazy var repositoryPicker = SettingsColumnPopUpButton(label: "", width: HostStyle.Settings.sideColumnWidth
                                                                  - 2 * (HostStyle.Settings.Control.sm + HostStyle.Settings.Space.s2),
                                                                  icon: .githubLogo)
    private lazy var sortPicker = SettingsColumnPopUpButton(label: localized("Sort by: Newest"),
                                                            width: HostStyle.Settings.marketplaceSortWidth)
    private let sheetAnchor = NSViewController()
    private var addsRepository = false
    private lazy var addPresenter = HostSheetPresenter(onUserDismiss: { [weak self] in self?.closeAddRepository() },
                                                      onDidDismiss: { [weak self] in self?.setNeedsModelUpdate() })
    private lazy var reviewPresenter = HostSheetPresenter(onUserDismiss: { [weak self] in
        self?.inputs.repositories?.cancelReview()
    }, onDidDismiss: { [weak self] in self?.setNeedsModelUpdate() })
    private var didShowMarketplace = false
    /// What the Library column last showed, and each card it built: a model
    /// update that changes nothing shown (a hover over the Menu) rebuilds
    /// nothing, and an update rebuilds only the cards it changes.
    private var shownLibrary: LibraryContent?
    private var cardViews: [String: (content: LibraryCardContent, view: PluginLibraryRowView)] = [:]
    private var shownUpdates: [PluginUpdatesModel.Confirmation.Item]?

    init(inputs: Inputs) {
        self.inputs = inputs
        tab = inputs.tab
        libraryRefresh = inputs.pluginUpdates.map(LibraryRefreshToolButton.init)
        marketplaceRefresh = inputs.repositories.map(MarketplaceRefreshToolButton.init)
        // Closures are installed after initialization so the controls never own the panel.
        let selection = PluginLibraryTabSelection()
        tabs = [
            PluginLibraryPaneTitleButton(title: localized("Library")) { selection.onSelect?(.library) },
            PluginLibraryPaneTitleButton(title: localized("Marketplace")) { selection.onSelect?(.marketplace) }
        ]
        tabGroup = PluginLibraryLine(tabs, spacing: HostStyle.Settings.paneTitleGap)
        discover = SettingsTextLinkButton(title: localized("Discover More Plugins")) { selection.onSelect?(.marketplace) }
        super.init()
        selection.onSelect = { [weak self] in self?.select($0) }
        group(localized("Plugin Library"))
        let anchor = NSView()
        anchor.setAccessibilityElement(false)
        sheetAnchor.view = anchor
        addSubview(anchor)
        tabGroup.group(localized("Library or Marketplace"))
        for view in [tabGroup, searchRow, libraryScroll, navigation] as [NSView] { addSubview(view) }
        discover.setAccessibilityLabel(localized("Discover More Plugins in the Marketplace"))
        libraryScroll.list.insets.bottom = HostStyle.Settings.Space.s2
        searchRow.onSearch = { [weak self] text in
            guard let self, searchText != text else { return }
            searchText = text
            setNeedsModelUpdate()
        }
        searchRow.options.menuItems = { [weak self] in self?.optionsItems() ?? [] }
        tagPicker.minimumMenuWidth = HostStyle.Settings.popUpMenuMinimumWidth
        tagPicker.menuItems = { [weak self] in self?.tagMenuItems() ?? [] }
        marketplacePicker.menuItems = { [weak self] in self?.marketplaceFilterItems() ?? [] }
        repositoryPicker.menuItems = { [weak self] in
            guard let self, let repositories = inputs.repositories else { return [] }
            return MarketplaceRepositoryItemsView.items(repositories: repositories) { [weak self] in self?.openAddRepository() }
        }
        sortPicker.menuItems = { [weak self] in self?.marketplaceSortItems() ?? [] }
        if let updates = inputs.pluginUpdates { observe(updates) }
        if let repositories = inputs.repositories { observe(repositories) }
        applyModelState()
        openRequestedDetails()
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
        openRequestedDetails()
        setNeedsModelUpdate()
    }

    private func openRequestedDetails() {
        guard let id = inputs.requestedDetails else { return }
        inputs.requestedDetailsShown()
        if tab == .library, preset(id) != nil { open(.installed(id)) }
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
        // What was searched for stays: a Plugin missing in one is often in
        // the other.
        inputs.onPreviewPlacement(nil)
        inputs.repositories?.endVisit()
        libraryScroll.contentView.scroll(to: .zero)
        marketplace?.removeFromSuperview()
        marketplace = nil
        subject = nil
        showsDetails = false
        updateDetails()
        didShowMarketplace = false
        setNeedsModelUpdate()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           let key = event.charactersIgnoringModifiers {
            if key == "k", !showsDetails, searchRow.focus() { return true }
            if key == "[", showsDetails { showList(); return true }
            if key == "]", !showsDetails, subject != nil { showDetails(); return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    private func optionsItems() -> [NSMenuItem] {
        let install = HostMenuItem(localized("Install Plugin from File"), icon: .filePlus, action: inputs.onInstallPlugin)
        switch tab {
        case .library:
            guard let updates = inputs.pluginUpdates else { return [install] }
            let automatic = HostMenuItem(localized("Update Plugins Automatically")) { updates.checksAutomatically.toggle() }
            automatic.state = updates.checksAutomatically ? .on : .off
            let summary = HostMenuItem(localized("Show Summary After Updates")) { updates.showsUpdateSummary.toggle() }
            summary.state = updates.showsUpdateSummary ? .on : .off
            let recent = RecentPluginUpdates.item(updates, besides: [install, automatic, summary].map(\.title),
                                                  actions: inputs.recentUpdates)
            return [install, .separator(), automatic, summary, .separator(), recent]
        case .marketplace:
            // The repositories have a pop-up of their own beside it.
            return [install]
        }
    }

    /// One Plugin's release notes, or the list of what was updated.
    private func showUpdates(_ summary: PluginUpdatesModel.Summary, from button: NSView) {
        guard let updates = inputs.pluginUpdates else { return }
        if let id = summary.pluginID, !summary.hasFailure, preset(id) != nil {
            // The notes come with the Marketplace's list of releases.
            if let repositories = inputs.repositories, repositories.listing == .idle { repositories.open() }
            inputs.recentUpdates.open(id)
        } else {
            button.popUpMenuBelow(RecentPluginUpdates.menu(updates, actions: inputs.recentUpdates))
        }
        updates.updateSummaryShown()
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
                PluginReviewSheetViewController(installations: [review], onCancel: { [weak self] in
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
        tabs[0].update(selected: library)
        tabs[1].update(selected: !library)
        searchRow.update(tab: tab)
        searchRow.setRefresh(library ? libraryRefresh : marketplaceRefresh)
        if let updates = inputs.pluginUpdates { libraryRefresh?.update(updates) }
        if let repositories = inputs.repositories { marketplaceRefresh?.update(repositories) }
        let available = library ? inputs.pluginUpdates?.availableUpdates ?? [] : []
        if available != shownUpdates ?? [] || (updatesBlock == nil) != available.isEmpty {
            updatesBlock?.removeFromSuperview()
            updatesBlock = nil
            if let updates = inputs.pluginUpdates, !available.isEmpty {
                let block = PluginUpdatesBlockView(updates: updates, available: available)
                updatesBlock = block
                addSubview(block)
            }
            shownUpdates = available
        }
        let summary = inputs.pluginUpdates?.updateSummary
        if summary != shownSummary {
            updateSummary?.removeFromSuperview()
            updateSummary = summary.map { summary in
                PluginUpdateSummaryView(summary, show: { [weak self] in self?.showUpdates(summary, from: $0) },
                                        dismiss: { [weak self] in self?.inputs.pluginUpdates?.updateSummaryShown() })
            }
            if let updateSummary { addSubview(updateSummary) }
            shownSummary = summary
        }
        if library {
            // A Plugin that was removed leaves its details.
            if case .installed(let id)? = subject, preset(id) == nil {
                subject = nil
                showsDetails = false
            }
            if !inputs.libraryFilters.contains(libraryFilter) { libraryFilter = .all }
            tagPicker.value = showsUpdates ? localized("Updates") : tagTitle(libraryFilter)
            searchRow.setControls(repository: nil, filter: tagPicker)
            updateLibrary()
        } else if let repositories = inputs.repositories {
            updateMarketplace(repositories)
        } else {
            searchRow.setControls(repository: nil, filter: marketplacePicker)
        }
        updateDetails()
        searchRow.isHidden = showsDetails
        updatesBlock?.isHidden = showsDetails
        updateSummary?.isHidden = showsDetails
        libraryScroll.isHidden = !library || showsDetails
        marketplace?.isHidden = showsDetails
        navigation.isHidden = subject == nil
        navigation.update(list: library ? localized("All Plugins") : localized("Published Plugins"),
                          showingDetails: showsDetails, canGoForward: !showsDetails && subject != nil)
        synchronizeSheets()
        needsLayout = true
    }

    /// The selected Slot changed and nothing else.
    func followSelection() { updateCardHelp() }

    private func updateCardHelp() {
        for shown in cardViews.values {
            let help = cardHelp(shown.content.preset)
            shown.view.update(help: help.text, canFillSelectedSlot: help.canFill)
        }
    }

    private func updateMarketplace(_ repositories: PluginRepositoryModel) {
        if window != nil && !didShowMarketplace {
            didShowMarketplace = true
            if !repositories.isPresented { repositories.open() }
            else if repositories.listing == .idle { repositories.refresh() }
        }
        let source = repositories.selectedSource
        var opened: PublishedPlugin?
        if case .published(let plugin, in: source)? = subject {
            if case .loaded(let listing) = repositories.listing { opened = listing.plugins.first { $0.id == plugin.id } }
            else { opened = plugin }
        }
        subject = opened.map { .published($0, in: source) }
        if subject == nil { showsDetails = false }
        if showsDetails { return }
        repositoryPicker.title = localized("Repository: \(source.github)")
        repositoryPicker.value = source.github
        repositoryPicker.isEnabled = !repositories.isInstalling
        let presets = Dictionary(inputs.libraryPresetsForQuery("", .all).map { ($0.pluginID, $0) }, uniquingKeysWith: { first, _ in first })
        marketplacePicker.value = marketplaceFilter.title
        sortPicker.value = marketplaceSort == .newest ? localized("Newest") : localized("Name")
        sortPicker.title = marketplaceSort == .newest ? localized("Sort by: Newest") : localized("Sort by: Name")
        searchRow.setControls(repository: repositoryPicker, filter: marketplacePicker)

        let actions = MarketplaceListView.Actions(row: .init(
            openDetails: { [weak self] in self?.open(.published($0, in: source)) }, install: repositories.install,
            add: { [weak self] in self?.inputs.onAddToMenu($0) },
            remove: { [weak self] in self?.inputs.onRemovePublishedPlugin($0) },
            preview: { [weak self] in self?.inputs.onPreviewPlacement($0) }
        ), showInLibrary: { [weak self] in self?.showSearchInLibrary() }, showAll: { [weak self] in
            self?.marketplaceFilter = .all
            self?.setNeedsModelUpdate()
        })
        let describe: (PublishedPlugin) -> MarketplaceListView.Description = { [self] plugin in
            var manifest = inputs.editor.installedPlugins.manifest(plugin.id)
            let canAdd = manifest != nil && self.canAdd(presets[plugin.id])
            if manifest == nil, case .read(let package)? = repositories.contents(of: plugin) { manifest = package.manifest }
            return .init(icon: marketplaceIcon(plugin), explanation: PluginDetails.explanation(of: plugin.id, manifest: manifest), canAdd: canAdd)
        }
        if let marketplace {
            marketplace.update(repositories: repositories, search: searchText, filter: marketplaceFilter,
                               sort: marketplaceSort, sortControl: sortPicker, selected: opened?.id, describe: describe, actions: actions)
        } else {
            let view = MarketplaceListView(repositories: repositories, search: searchText, filter: marketplaceFilter,
                                           sort: marketplaceSort, sortControl: sortPicker, selected: opened?.id,
                                           describe: describe, actions: actions)
            marketplace = view
            addSubview(view)
        }
    }

    /// The edited Menu has no Menu Item of the installed Plugin, and could.
    private func canAdd(_ preset: MenuItemPreset?) -> Bool {
        guard let preset, preset.isAvailable else { return false }
        let configuration = inputs.editor.configuration
        let used = Set(configuration.menu.slots(for: inputs.app).compactMap { $0.item?.primaryActionID })
        return !configuration.actions.contains { $0.pluginID == preset.pluginID && used.contains($0.id) }
    }

    private func showSearchInLibrary() {
        libraryFilter = .all
        showsUpdates = false
        select(.library)
    }

    private func searchInMarketplace() {
        if marketplaceFilter == .installed { marketplaceFilter = .notInstalled }
        select(.marketplace)
    }

    /// The installed Plugin's icon, else the one its release publishes.
    private func marketplaceIcon(_ plugin: PublishedPlugin) -> MenuItemIcon? {
        let installed = inputs.editor.installedPlugins
        guard let manifest = installed.manifest(plugin.id) else { return inputs.repositories?.icon(for: plugin) }
        return MenuItemIcon(manifest: manifest, packageRoot: installed.packageRoot(plugin.id))
    }

    // MARK: Plugin details

    private func open(_ subject: DetailsSubject) {
        if self.subject != subject {
            details?.removeFromSuperview()
            details = nil
        }
        self.subject = subject
        showDetails()
    }

    private func showList() {
        showsDetails = false
        applyModelState()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(navigation.forward)
    }

    private func showDetails() {
        guard let subject else { return }
        inputs.onPreviewPlacement(nil)
        showsDetails = true
        if case .published(let plugin, _) = subject, inputs.editor.installedPlugins.manifest(plugin.id) == nil {
            inputs.repositories?.readContents(of: plugin)
        }
        applyModelState()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(navigation.back)
    }

    /// What the control in the header depends on, besides what is shown.
    private enum DetailsControl: Equatable {
        case installed(PluginUpdatesModel.Status?, awaitsAgreement: Bool)
        case published(PluginRepositoryModel.InstallState, canAdd: Bool, awaitsAgreement: Bool)
    }

    private func updateDetails() {
        guard showsDetails, let subject, let (content, control) = detailsContent(subject) else {
            details?.removeFromSuperview()
            details = nil
            return
        }
        let view = details ?? PluginDetailsView(readAgain: { [weak self] in
            if case .published(let plugin, _)? = self?.subject { self?.inputs.repositories?.readContents(of: plugin) }
        })
        if details == nil {
            details = view
            addSubview(view)
        } else if view.details == content, shownControl == control { return }
        shownControl = control
        view.show(content, control: detailsControl(subject))
    }

    private func detailsContent(_ subject: DetailsSubject) -> (PluginDetails, DetailsControl)? {
        let installed = inputs.editor.installedPlugins
        switch subject {
        case .installed(let id):
            guard let preset = preset(id), let manifest = installed.manifest(id) else { return nil }
            let updates = inputs.pluginUpdates, status = updates?.status(for: id)
            let source = inputs.pluginSource(id)
            // The listing tells more about a release than its package does.
            var release: PublishedPlugin?
            if case .github(let repository) = source, let repositories = inputs.repositories,
               repositories.selectedSource.isSame(as: repository), case .loaded(let listing) = repositories.listing {
                release = listing.plugins.first { $0.id == id && $0.version == manifest.version }
            }
            let version = updates?.availableVersion(for: id).flatMap { status == .available ? $0 : nil }
            return (PluginDetails(
                name: preset.name, subtitle: version.map { localized("\(manifest.version) to \($0)") } ?? usage(of: id, version: manifest.version),
                explanation: PluginDetails.explanation(of: id, manifest: manifest),
                icon: MenuItemIcon(preset: preset),
                problem: status == .failed || status == .refused ? updates?.message(for: id) : preset.localizedUnavailableReason,
                contents: .known(manifest, packageRoot: installed.packageRoot(id)), addedHosts: inputs.addedHosts(manifest),
                releaseNotes: release?.releaseNotes, releaseURL: release?.releaseURL,
                facts: facts(id, release: release, source: source.localizedTitle)),
                    .installed(status, awaitsAgreement: preset.unavailableReason == .capabilityDenied))
        case .published(let plugin, let repository):
            guard let repositories = inputs.repositories else { return nil }
            let state = repositories.state(for: plugin), manifest = installed.manifest(plugin.id)
            let preset = manifest.flatMap { self.preset($0.id) }
            var problem = preset?.localizedUnavailableReason
            if case .failed(let message) = state { problem = message }
            let contents: PluginDetails.Contents
            if let manifest { contents = .known(manifest, packageRoot: installed.packageRoot(plugin.id)) }
            else {
                contents = switch repositories.contents(of: plugin) {
                case .read(let package)?: .known(package.manifest, packageRoot: package.rootURL)
                case .reading?: .reading
                case .failed?: .failed
                case .unavailable?, nil: .unavailable
                }
            }
            return (PluginDetails(
                name: plugin.releaseTitle,
                subtitle: manifest.map { usage(of: plugin.id, version: $0.version) } ?? plugin.version,
                explanation: PluginDetails.explanation(of: plugin.id, manifest: contents.manifest),
                icon: marketplaceIcon(plugin), problem: problem, contents: contents, addedHosts: manifest.map(inputs.addedHosts) ?? [],
                releaseNotes: plugin.releaseNotes, releaseURL: plugin.releaseURL,
                facts: facts(plugin.id, release: plugin, source: repository.github,
                             newest: manifest.map { $0.version != plugin.version } == true ? plugin.version : nil)),
                    .published(state, canAdd: state == .installed && canAdd(preset),
                               awaitsAgreement: preset?.unavailableReason == .capabilityDenied))
        }
    }

    private func detailsControl(_ subject: DetailsSubject) -> NSView {
        switch subject {
        case .published(let plugin, _):
            guard let repositories = inputs.repositories else { return NSView() }
            let install = MarketplaceInstallControl.make(plugin: plugin, state: repositories.state(for: plugin), prominent: true,
                                                         remove: { [weak self] in self?.inputs.onRemovePublishedPlugin(plugin.id) }) {
                repositories.install(plugin)
            }
            guard let preset = preset(plugin.id) else { return install }
            guard canAdd(preset) else { return withAllowButton(for: preset, install) }
            let add = MarketplaceInstallControl.button(localized("Add to Menu"), label: localized("Add \(plugin.releaseTitle) to the Menu"),
                                                       prominent: true) { [weak self] in self?.inputs.onAddToMenu(plugin.id) }
            return PluginLibraryLine([add, install], spacing: HostStyle.Settings.Space.s2)
        case .installed(let id):
            guard let preset = preset(id) else { return NSView() }
            let more = PluginLibraryToolButton(icon: .dotsThree, label: localized("More Actions for \(preset.name)"),
                                               size: HostStyle.Settings.Control.sm)
            more.menuItems = { [weak self] in
                guard let self else { return [] }
                return PluginLibraryRowView.menuItems(preset, updates: inputs.pluginUpdates,
                                                      onFill: cardHelp(preset).canFill ? { [weak self] in self?.fillSelectedSlot(with: preset) } : nil,
                                                      onDetails: nil, onSettings: settingsAction(id),
                                                      onRemove: { [weak self] in self?.inputs.onRemovePlugin(preset) })
            }
            guard let updates = inputs.pluginUpdates, updates.status(for: id) == .available else { return withAllowButton(for: preset, more) }
            return PluginLibraryLine([PluginLibraryRowView.updateButton(preset, updates: updates), more],
                                     spacing: HostStyle.Settings.Space.s2)
        }
    }

    /// A Plugin that waits for the user's agreement offers it first.
    private func withAllowButton(for preset: MenuItemPreset, _ control: NSView) -> NSView {
        guard preset.unavailableReason == .capabilityDenied else { return control }
        let allow = PluginLibraryRowView.allowButton(preset) { [weak self] in self?.inputs.onAllowPlugin(preset.pluginID) }
        return PluginLibraryLine([allow, control], spacing: HostStyle.Settings.Space.s2)
    }

    private func settingsAction(_ id: PluginID) -> (() -> Void)? {
        guard inputs.editor.installedPlugins.manifest(id).map(inputs.hasPluginSettings) == true else { return nil }
        return { [weak self] in self?.inputs.onPluginSettings(id) }
    }

    private func preset(_ id: PluginID) -> MenuItemPreset? {
        inputs.libraryPresetsForQuery("", .all).first { $0.pluginID == id }
    }

    /// "2.2.0, used in Slot 3".
    private func usage(of id: PluginID, version: String) -> String {
        inputs.usedSlots(id).map { localized("\(version), used in \($0)") } ?? version
    }

    private func facts(_ id: PluginID, release: PublishedPlugin?, source: String, newest: String? = nil) -> [PluginDetails.Fact] {
        let released = release?.publishedAt?.formatted(.dateTime.day().month(.wide).year().locale(HostLocalization.locale))
        return [(localized("Newest Version"), newest), (localized("Released"), released),
                (localized("Size"), release?.packageBytes.map(PluginKeptData.size)),
                (localized("Source"), source), (localized("Identifier"), id.rawValue)]
            .compactMap { title, value in value.map { .init(title: title, value: $0) } }
    }

    private func fillSelectedSlot(with preset: MenuItemPreset) {
        guard preset.isAvailable else { return }
        _ = inputs.onPresetPlacement(preset.id, inputs.selectedMenuIndex())
    }

    private func tagTitle(_ filter: LibraryFilter) -> String {
        filter == .all ? localized("All Plugins") : filter.title
    }

    private func tagMenuItems() -> [NSMenuItem] {
        let filters = inputs.libraryFilters.filter { $0 != .all }
        func item(_ filter: LibraryFilter) -> NSMenuItem {
            let entry = HostMenuItem(tagTitle(filter)) { [weak self] in self?.selectLibraryFilter(filter) }
            entry.state = !showsUpdates && filter == libraryFilter ? .on : .off
            Self.addCount(inputs.libraryPresetsForQuery(searchText, filter).count, to: entry)
            return entry
        }
        let updates = HostMenuItem(localized("Updates")) { [weak self] in
            self?.showsUpdates = true
            self?.setNeedsModelUpdate()
        }
        updates.state = showsUpdates ? .on : .off
        Self.addCount(inputs.pluginUpdates?.availableUpdateCount ?? 0, to: updates)
        return [item(.all), updates] + (filters.isEmpty ? [] : [.separator()] + filters.map(item))
    }

    private static func addCount(_ count: Int, to item: NSMenuItem) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: HostStyle.Settings.popUpMenuMinimumWidth - 42)]
        let title = NSMutableAttributedString(string: item.title, attributes: [.paragraphStyle: paragraph])
        title.append(NSAttributedString(string: "\t\(count)", attributes: [.foregroundColor: HostStyle.Chrome.secondary,
                                                                             .paragraphStyle: paragraph]))
        item.attributedTitle = title
    }

    private func selectLibraryFilter(_ filter: LibraryFilter) {
        showsUpdates = false
        libraryFilter = filter
        setNeedsModelUpdate()
        layoutSubtreeIfNeeded()
    }

    private func marketplaceFilterItems() -> [NSMenuItem] {
        PluginLibraryPresentation.MarketplaceFilter.allCases.map { filter in
            let item = HostMenuItem(filter.title) { [weak self] in
                self?.marketplaceFilter = filter
                self?.setNeedsModelUpdate()
            }
            item.state = filter == marketplaceFilter ? .on : .off
            return item
        }
    }

    private func marketplaceSortItems() -> [NSMenuItem] {
        [(PluginLibraryPresentation.MarketplaceSort.newest, localized("Newest")), (.name, localized("Name"))].map { sort, title in
            let item = HostMenuItem(title) { [weak self] in
                self?.marketplaceSort = sort
                self?.setNeedsModelUpdate()
            }
            item.state = sort == marketplaceSort ? .on : .off
            return item
        }
    }

    private func updateLibrary() {
        let filter = showsUpdates ? .all : libraryFilter
        let matching = inputs.libraryPresetsForQuery(searchText, filter)
        let presets = showsUpdates ? matching.filter { inputs.pluginUpdates?.status(for: $0.pluginID) == .available } : matching
        let slots = inputs.editor.configuration.menu.slots(for: inputs.app)
        let actions = Dictionary(inputs.editor.configuration.actions.map { ($0.id, $0.pluginID) }, uniquingKeysWith: { first, _ in first })
        var locations: [PluginID: [Int]] = [:]
        for (index, slot) in slots.enumerated() {
            if let action = slot.item?.primaryActionID, let plugin = actions[action] {
                locations[plugin, default: []].append(index + 1)
            }
        }
        let refused = inputs.refusedPluginsForQuery(searchText).filter {
            !showsUpdates || inputs.pluginUpdates?.status(for: $0.id) == .available
        }
        let cardContents = presets.map { cardContent($0, slotNumbers: locations[$0.pluginID] ?? [], slotCount: slots.count) }
        let content = LibraryContent(searchText: searchText, filter: filter, showsUpdates: showsUpdates, cards: cardContents,
                                     refused: refused.map { RefusedContent(plugin: $0, source: inputs.pluginSource($0.id).localizedTitle,
                                                                           status: inputs.pluginUpdates?.status(for: $0.id),
                                                                           message: inputs.pluginUpdates?.message(for: $0.id)) })
        guard content != shownLibrary else {
            // Only the selected Slot may have changed: the cards stay.
            updateCardHelp()
            return
        }
        shownLibrary = content
        var reused: [String: (content: LibraryCardContent, view: PluginLibraryRowView)] = [:]
        let contentByID = Dictionary(cardContents.map { ($0.preset.id, $0) }, uniquingKeysWith: { first, _ in first })
        func card(_ preset: MenuItemPreset, draggable: Bool) -> PluginLibraryRowView {
            let content = contentByID[preset.id]
                ?? cardContent(preset, slotNumbers: locations[preset.pluginID] ?? [], slotCount: slots.count)
            if let shown = cardViews[preset.id], shown.content == content {
                reused[preset.id] = shown
                let help = cardHelp(preset)
                shown.view.update(help: help.text, canFillSelectedSlot: help.canFill)
                return shown.view
            }
            let view = makeRow(preset, slotNumbers: content.slots, slotCount: slots.count, draggable: draggable)
            reused[preset.id] = (content, view)
            return view
        }
        defer { cardViews = reused }
        var views: [NSView] = []
        if presets.isEmpty && refused.isEmpty { views.append(emptyLibrary(filter: filter)) }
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
        let footer = PluginLibraryStack()
        footer.insets.left = HostStyle.Settings.Space.s1
        // An empty Library has its own button to the Marketplace.
        footer.setViews(presets.isEmpty && refused.isEmpty && !showsUpdates ? [] : [discover], spacing: 0)
        var items = views.map { PluginLibraryStack.Item($0, after: HostStyle.Settings.columnSectionGap) }
        if let last = items.popLast() { items.append(.init(last.view, after: HostStyle.Settings.Space.s4)) }
        items.append(.init(footer))
        libraryScroll.list.items = items
    }

    /// Says what is missing and leads to where it is.
    private func emptyLibrary(filter: LibraryFilter) -> NSView {
        if searchText.isEmpty, showsUpdates {
            return PluginLibraryEmptyStateView(title: localized("All Plugins are up to date"), detail: "")
        }
        if searchText.isEmpty, filter == .all {
            return PluginLibraryEmptyStateView(
                title: localized("No Plugins Installed"), detail: localized("Browse the Marketplace or install a Plugin from a file."),
                actions: [
                    PanelPillButton(title: localized("Install Plugin from File"), prominent: false, action: inputs.onInstallPlugin),
                    PanelPillButton(title: localized("Browse Marketplace"), prominent: true) { [weak self] in self?.select(.marketplace) }
                ])
        }
        let hidden = (showsUpdates || filter != .all)
            && !(inputs.libraryPresetsForQuery(searchText, .all).isEmpty && inputs.refusedPluginsForQuery(searchText).isEmpty)
        if hidden {
            return PluginLibraryEmptyStateView(
                line: localized("Matches for “\(searchText)” are not under \(showsUpdates ? localized("Updates") : tagTitle(filter))."),
                action: MarketplaceInstallControl.button(localized("Show All Plugins")) { [weak self] in self?.selectLibraryFilter(.all) })
        }
        return PluginLibraryEmptyStateView(
            line: localized("No installed Plugin matches “\(searchText)”."),
            action: inputs.repositories.map { _ in
                MarketplaceInstallControl.button(localized("Search Marketplace"), prominent: true) { [weak self] in self?.searchInMarketplace() }
            })
    }

    /// Everything a card shows; equal contents draw the same card.
    private func cardContent(_ preset: MenuItemPreset, slotNumbers: [Int], slotCount: Int) -> LibraryCardContent {
        let updates = inputs.pluginUpdates
        return LibraryCardContent(preset: preset, version: inputs.editor.installedPlugins.manifest(preset.pluginID)?.version.description ?? "",
                                  slots: slotNumbers, slotCount: slotCount,
                                  source: inputs.pluginSource(preset.pluginID).localizedTitle,
                                  status: updates?.status(for: preset.pluginID), message: updates?.message(for: preset.pluginID),
                                  availableVersion: updates?.availableVersion(for: preset.pluginID))
    }

    /// A card's help and Add, which follow the selected Slot.
    private func cardHelp(_ preset: MenuItemPreset) -> (text: String, canFill: Bool) {
        let slots = inputs.editor.configuration.menu.slots(for: inputs.app)
        let selected = inputs.selectedMenuIndex()
        let occupied = slots.indices.contains(selected) && slots[selected].item != nil
        let text: String
        if !preset.isAvailable { text = localized("This Preset is unavailable") }
        else if preset.readiness != .readyToUse { text = localized("This Preset requires setup before it can be added") }
        else if occupied { text = localized("Drag this Preset to an empty Slot to add it") }
        else { text = localized("Add to selected empty Slot or drag it to a Slot") }
        return (text, !occupied && preset.isAvailable)
    }

    private func makeRow(_ preset: MenuItemPreset, slotNumbers: [Int], slotCount: Int, draggable: Bool) -> PluginLibraryRowView {
        let help = cardHelp(preset)
        let location: String
        switch slotNumbers.count {
        case 0: location = localized("Not on the Menu")
        case 1: location = localized("Slot \(slotNumbers[0])")
        default: location = localized("Slots \(slotNumbers.map(String.init).joined(separator: ", "))")
        }
        return PluginLibraryRowView(preset: preset, version: inputs.editor.installedPlugins.manifest(preset.pluginID)?.version.description ?? "",
                                    place: location, slots: slotNumbers, slotCount: slotCount,
                                    source: inputs.pluginSource(preset.pluginID).localizedTitle, updates: inputs.pluginUpdates,
                                    help: help.text, canFillSelectedSlot: help.canFill, draggable: draggable,
                                    onFill: { [weak self] in
            self?.fillSelectedSlot(with: preset)
        }, onAllow: { [weak self] in
            self?.inputs.onAllowPlugin(preset.pluginID)
        }, onDetails: { [weak self] in
            self?.open(.installed(preset.pluginID))
        }, onSettings: settingsAction(preset.pluginID), onRemove: { [weak self] in
            self?.inputs.onRemovePlugin(preset)
        })
    }

    override func placeContent() {
        let width = bounds.width
        let height = HostStyle.Settings.Control.sm
        let gap = HostStyle.Settings.Space.s3
        let headerEnd = HostStyle.Settings.stageColumnContentTop - HostStyle.Settings.stageColumnTitleTop
        let tabSize = tabGroup.librarySize()
        place(tabGroup, x: HostStyle.Settings.Space.s1, y: 0, width: tabSize.width,
              height: max(HostStyle.Settings.paneTitleHeight, tabSize.height))
        let bottom = bounds.height
        if showsDetails, let details {
            place(navigation, x: 0, y: headerEnd, width: width, height: height)
            let top = headerEnd + height + HostStyle.Settings.Space.s4
            place(details, x: 0, y: top, width: width, height: bottom - top)
            return
        }

        var searchTop = headerEnd
        for block in [updateSummary, updatesBlock] as [PluginLibraryLayout?] {
            guard let block else { continue }
            let blockHeight = block.measure(width: width).height
            place(block, x: 0, y: searchTop, width: width, height: blockHeight)
            searchTop += blockHeight + gap
        }
        let searchHeight = searchRow.measure(width: width).height
        place(searchRow, x: 0, y: searchTop, width: width, height: searchHeight)
        let top = searchTop + searchHeight + HostStyle.Settings.columnSectionGap
        let end = bottom - (navigation.isHidden ? 0 : height + gap)
        place(navigation, x: 0, y: end + gap, width: width, height: height)
        if tab == .marketplace, let marketplace {
            place(marketplace, x: 0, y: top, width: width, height: end - top)
        } else {
            place(libraryScroll, x: 0, y: top, width: width, height: end - top)
            libraryScroll.layoutList()
        }
    }
}

private final class PluginLibraryPaneTitleButton: PluginLibraryButton {
    private let label: HostLabel

    init(title: String, action: @escaping () -> Void) {
        label = HostLabel(title, style: HostStyle.Settings.Font.pageTitle)
        label.tracking = HostStyle.Settings.pageTitleTracking
        label.accessibilityKind = .hidden
        super.init(title: title, content: label, action: action)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(selected: Bool) {
        self.selected = selected
        label.textColor = selected ? HostStyle.Chrome.label : HostStyle.Chrome.secondary
    }

    override func accessibilityTitle() -> String? { title }
}

private final class PluginLibraryTabSelection {
    var onSelect: ((PluginLibraryPresentation.Tab) -> Void)?
}

/// What one Library card shows.
private struct LibraryCardContent: Equatable {
    let preset: MenuItemPreset
    let version: String
    let slots: [Int]
    let slotCount: Int
    let source: String
    let status: PluginUpdatesModel.Status?
    let message: String?
    let availableVersion: String?
}

private struct RefusedContent: Equatable {
    let plugin: RefusedPlugin
    let source: String
    let status: PluginUpdatesModel.Status?
    let message: String?
}

/// What the Library column shows.
private struct LibraryContent: Equatable {
    let searchText: String
    let filter: LibraryFilter
    let showsUpdates: Bool
    let cards: [LibraryCardContent]
    let refused: [RefusedContent]
}
