import AppKit
import SpinnetCore

final class MarketplaceListView: PluginLibraryLayout {
    private let scroll: PluginLibraryScrollView

    init(repositories: PluginRepositoryModel, search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
         sort: PluginLibraryPresentation.MarketplaceSort, scroll: PluginLibraryScrollView = PluginLibraryScrollView(),
         sortControl: NSView? = nil, selected: PluginID? = nil,
         icon: (PublishedPlugin) -> MenuItemIcon? = { _ in nil }, remove: ((PluginID) -> Void)? = nil,
         openDetails: @escaping (PublishedPlugin) -> Void) {
        self.scroll = scroll
        super.init()
        addSubview(scroll)
        update(repositories: repositories, search: search, filter: filter, sort: sort, sortControl: sortControl, selected: selected, icon: icon,
               remove: remove, openDetails: openDetails)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(repositories: PluginRepositoryModel, search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
                sort: PluginLibraryPresentation.MarketplaceSort, sortControl: NSView?, selected: PluginID?,
                icon: (PublishedPlugin) -> MenuItemIcon?, remove: ((PluginID) -> Void)?,
                openDetails: @escaping (PublishedPlugin) -> Void) {
        group(localized("Marketplace"))
        var contents: [NSView] = []
        switch repositories.listing {
        case .idle, .loading:
            let loading = PluginLibraryLine([HostLabel(localized("Loading Plugins…"), style: HostStyle.Settings.Font.body),
                                             PluginLibraryProgressIndicator()], spacing: HostStyle.Settings.glyphGap, flexible: 0)
            contents = [Self.notice(loading)]
        case .failed(let message):
            let reason = HostLabel(message, style: HostStyle.Settings.Font.body)
            let retry = PanelPillButton(title: localized("Retry"), prominent: false, action: repositories.refresh)
            // A notice's glyph sits 8 from its reason, as in a banner.
            let line = PluginLibraryLine([PluginLibraryGlyphView(.warning, size: 16, color: .systemOrange), reason, retry],
                                         spacing: HostStyle.Settings.Space.s2, flexible: 1)
            contents = [Self.notice(line)]
        case .loaded(let listing):
            let matching = Self.matchingPlugins(in: repositories, search: search)
            var plugins = matching.filter { Self.includes($0, filter: filter, in: repositories) }
            if sort == .newest {
                plugins = plugins.sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
            } else {
                plugins = plugins.sorted { $0.releaseTitle.localizedStandardCompare($1.releaseTitle) == .orderedAscending }
            }
            if plugins.isEmpty {
                let message = search.isEmpty && filter == .all ? localized("No published Plugins found in this repository.")
                    : localized("No matching Plugins.")
                let notice = Self.notice(HostLabel(message, style: HostStyle.Settings.Font.body))
                contents.append(PluginLibrarySectionView(title: localized("Published Plugins"), count: 0,
                                                         action: sortControl, content: notice))
            } else {
                let rows = plugins.map { plugin in
                    MarketplaceCardView(plugin: plugin, state: repositories.state(for: plugin), isBusy: repositories.isInstalling,
                                       icon: icon(plugin), selected: selected == plugin.id, openDetails: { openDetails(plugin) },
                                       remove: remove.map { remove in { remove(plugin.id) } }) { repositories.install(plugin) }
                }
                contents.append(PluginLibrarySectionView(title: localized("Published Plugins"), count: plugins.count,
                                                         action: sortControl, content: PluginLibraryCardGrid(rows)))
            }
            if listing.isTruncated {
                contents.append(Self.notice(HostLabel(localized("Showing the first 1,000 releases; more may exist."),
                                                      style: HostStyle.Settings.Font.body)))
            }
        }
        scroll.list.setViews(contents, spacing: HostStyle.Settings.Space.s2)
        needsLayout = true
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

    static func includes(_ plugin: PublishedPlugin, filter: PluginLibraryPresentation.MarketplaceFilter,
                         in repositories: PluginRepositoryModel) -> Bool {
        filter == .all || (repositories.state(for: plugin) == .installed) == (filter == .installed)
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
