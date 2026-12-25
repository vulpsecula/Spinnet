import AppKit
import SpinnetCore

final class MarketplaceListView: PluginLibraryLayout {
    /// What a row shows of a Plugin besides what the listing says.
    struct Description {
        var icon: MenuItemIcon?
        var explanation: String?
        var canAdd = false
    }

    struct Actions {
        var row = MarketplaceRowView.Actions()
        /// Leaves for the Library with the same search.
        var showInLibrary: () -> Void = {}
        /// Shows what the filter hides.
        var showAll: () -> Void = {}
    }

    private let scroll: PluginLibraryScrollView
    /// Rows stay while the list changes, so the pointer stays on its row.
    private(set) var rows: [PluginID: MarketplaceRowView] = [:]

    init(repositories: PluginRepositoryModel, search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
         sort: PluginLibraryPresentation.MarketplaceSort, scroll: PluginLibraryScrollView = PluginLibraryScrollView(),
         sortControl: NSView? = nil, selected: PluginID? = nil,
         describe: (PublishedPlugin) -> Description = { _ in .init() }, actions: Actions = .init()) {
        self.scroll = scroll
        super.init()
        addSubview(scroll)
        update(repositories: repositories, search: search, filter: filter, sort: sort, sortControl: sortControl, selected: selected,
               describe: describe, actions: actions)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(repositories: PluginRepositoryModel, search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
                sort: PluginLibraryPresentation.MarketplaceSort, sortControl: NSView?, selected: PluginID?,
                describe: (PublishedPlugin) -> Description, actions: Actions) {
        group(localized("Marketplace"))
        var contents: [NSView] = []
        var shown: [PluginID: MarketplaceRowView] = [:]
        switch repositories.listing {
        case .idle, .loading:
            let loading = PluginLibraryLine([HostLabel(localized("Loading Plugins…"), style: HostStyle.Settings.Font.body),
                                             PluginLibraryProgressIndicator()], spacing: HostStyle.Settings.glyphGap, flexible: 0)
            contents = [Self.notice(loading)]
        case .failed(let message):
            contents = [Self.failure(message, retry: repositories.refresh)]
        case .loaded(let listing):
            // The list stays when it cannot be brought up to date.
            if let failure = repositories.refreshFailure { contents.append(Self.failure(failure, retry: repositories.refresh)) }
            let matching = Self.matchingPlugins(in: repositories, search: search)
            var plugins = matching.filter { Self.includes($0, filter: filter, in: repositories) }
            if sort == .newest {
                plugins = plugins.sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
            } else {
                plugins = plugins.sorted { $0.releaseTitle.localizedStandardCompare($1.releaseTitle) == .orderedAscending }
            }
            if plugins.isEmpty {
                contents.append(Self.nothing(matching: matching, search: search, filter: filter, actions: actions))
            } else {
                let list = PluginLibraryStack()
                list.alignment = .fill
                list.setViews(plugins.map { plugin in
                    let description = describe(plugin), state = repositories.state(for: plugin)
                    let content = MarketplaceRowView.Content(
                        plugin: plugin, state: state, icon: description.icon, explanation: description.explanation,
                        canAdd: state == .installed && description.canAdd,
                        isNew: repositories.installedThisVisit.contains(plugin.id), selected: selected == plugin.id)
                    let row = rows[plugin.id] ?? MarketplaceRowView(content, actions: actions.row)
                    row.update(content, actions: actions.row)
                    shown[plugin.id] = row
                    return row
                }, spacing: HostStyle.Settings.marketplaceRowGap)
                contents.append(PluginLibrarySectionView(title: localized("Published Plugins"), count: plugins.count,
                                                         action: sortControl, content: list))
            }
            if listing.isTruncated {
                contents.append(Self.notice(HostLabel(localized("Showing the first 1,000 releases; more may exist."),
                                                      style: HostStyle.Settings.Font.body)))
            }
        }
        rows = shown
        scroll.list.setViews(contents, spacing: HostStyle.Settings.Space.s2)
        needsLayout = true
    }

    /// Says where the Plugin searched for is when only the filter hides it.
    private static func nothing(matching: [PublishedPlugin], search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
                                actions: Actions) -> NSView {
        guard let first = matching.first else {
            return PluginLibraryEmptyStateView(line: search.isEmpty ? localized("No published Plugins found in this repository.")
                : localized("No published Plugin matches “\(search)”."))
        }
        if filter == .installed {
            let line = search.isEmpty ? localized("None of the published Plugins is installed.")
                : matching.count == 1 ? localized("\(first.releaseTitle) is not installed.")
                : localized("\(matching.count) matching Plugins are not installed.")
            return PluginLibraryEmptyStateView(line: line, action: MarketplaceInstallControl.button(localized("Show All Plugins"), action: actions.showAll))
        }
        let line = search.isEmpty ? localized("All published Plugins are installed.")
            : matching.count == 1 ? localized("\(first.releaseTitle) is installed.")
            : localized("\(matching.count) matching Plugins are installed.")
        return PluginLibraryEmptyStateView(line: line, action: MarketplaceInstallControl.button(localized("Show in Library"), action: actions.showInLibrary))
    }

    private static func failure(_ message: String, retry: @escaping () -> Void) -> NSView {
        let reason = HostLabel(message, style: HostStyle.Settings.Font.body)
        let button = MarketplaceInstallControl.button(localized("Retry"), action: retry)
        // A notice's glyph sits 8 from its reason, as in a banner.
        return notice(PluginLibraryLine([PluginLibraryGlyphView(.warningCircleFill, size: 16, color: HostStyle.Status.needsAttention), reason, button],
                                        spacing: HostStyle.Settings.Space.s2, flexible: 1))
    }

    private static func notice(_ view: NSView) -> SettingsGroupedRowsView {
        let row = (view as? PluginLibraryLine) ?? PluginLibraryLine([view], spacing: 0, flexible: 0)
        let x = HostStyle.Settings.Space.s4
        let y = HostStyle.Settings.Space.s2
        row.insets = NSEdgeInsets(top: y, left: x, bottom: y, right: x)
        row.minimumHeight = HostStyle.Settings.Control.lg
        return SettingsGroupedRowsView([row])
    }

    static func matchingPlugins(in repositories: PluginRepositoryModel, search: String) -> [PublishedPlugin] {
        guard case .loaded(let listing) = repositories.listing else { return [] }
        return listing.plugins.filter {
            search.isEmpty || $0.releaseTitle.localizedCaseInsensitiveContains(search)
                || $0.id.rawValue.localizedCaseInsensitiveContains(search)
        }
    }

    /// One installed a moment ago keeps its place under Not Installed, where
    /// it is added to the Menu.
    static func includes(_ plugin: PublishedPlugin, filter: PluginLibraryPresentation.MarketplaceFilter,
                         in repositories: PluginRepositoryModel) -> Bool {
        let installed = repositories.state(for: plugin) == .installed
        switch filter {
        case .all: return true
        case .installed: return installed
        case .notInstalled: return !installed || repositories.installedThisVisit.contains(plugin.id)
        }
    }

    override func measure(width: CGFloat) -> NSSize {
        let width = width.isFinite ? width : HostStyle.Settings.sideColumnWidth
        return NSSize(width: width, height: scroll.list.measure(width: width).height)
    }

    override func placeContent() {
        scroll.frame = bounds
        scroll.layoutList()
    }
}
