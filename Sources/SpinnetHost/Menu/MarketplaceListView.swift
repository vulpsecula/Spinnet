import AppKit
import SpinnetCore

final class MarketplaceListView: PluginLibraryLayout {
    private let scroll: PluginLibraryScrollView

    init(repositories: PluginRepositoryModel, search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
         sort: PluginLibraryPresentation.MarketplaceSort, scroll: PluginLibraryScrollView = PluginLibraryScrollView(),
         icon: (PublishedPlugin) -> MenuItemIcon? = { _ in nil }, openDetails: @escaping (PublishedPlugin) -> Void) {
        self.scroll = scroll
        super.init()
        addSubview(scroll)
        update(repositories: repositories, search: search, filter: filter, sort: sort, icon: icon, openDetails: openDetails)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    func update(repositories: PluginRepositoryModel, search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
                sort: PluginLibraryPresentation.MarketplaceSort, icon: (PublishedPlugin) -> MenuItemIcon?,
                openDetails: @escaping (PublishedPlugin) -> Void) {
        group(localized("Marketplace"))
        var contents: [NSView] = []
        switch repositories.listing {
        case .idle, .loading:
            let loading = PluginLibraryLine([HostLabel(localized("Loading Plugins…"), style: HostStyle.Settings.Font.body),
                                             PluginLibraryProgressIndicator()], spacing: HostStyle.Settings.Space.s2, flexible: 0)
            contents = [Self.notice(loading)]
        case .failed(let message):
            let reason = HostLabel(message, style: HostStyle.Settings.Font.bodySm)
            let retry = PanelPillButton(title: localized("Retry"), prominent: false, action: repositories.refresh)
            let line = PluginLibraryLine([PluginLibraryGlyphView(.warning, size: 14, color: .systemOrange), reason, retry],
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
                contents.append(Self.notice(HostLabel(message, style: HostStyle.Settings.Font.bodySm)))
            } else {
                let rows = plugins.map { plugin in
                    MarketplaceRowView(plugin: plugin, state: repositories.state(for: plugin), isBusy: repositories.isInstalling,
                                       icon: icon(plugin), openDetails: { openDetails(plugin) }) { repositories.install(plugin) }
                }
                contents.append(PluginLibrarySectionView(title: localized("All Plugins"), count: plugins.count,
                                                         content: SettingsGroupedRowsView(rows)))
            }
            if listing.isTruncated {
                contents.append(Self.notice(HostLabel(localized("Showing the first 1,000 releases; more may exist."),
                                                      style: HostStyle.Settings.Font.bodySm)))
            }
        }
        scroll.list.setViews(contents, spacing: HostStyle.Settings.Space.s2)
        needsLayout = true
    }

    private static func notice(_ view: NSView) -> SettingsGroupedRowsView {
        let line = PluginLibraryLine([view], spacing: 0, flexible: 0)
        let inset = HostStyle.Settings.Space.s3
        line.insets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        return SettingsGroupedRowsView([line])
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
