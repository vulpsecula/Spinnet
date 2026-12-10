import AppKit
import SpinnetCore

final class MarketplaceListView: PluginLibraryLayout {
    private let scroll: PluginLibraryScrollView
    private let header: PluginLibraryLine
    private let rule = PluginLibraryRule()
    private let footnote: HostLabel
    private let repositories: PluginRepositoryModel

    init(repositories: PluginRepositoryModel, search: String, filter: PluginLibraryPresentation.MarketplaceFilter,
         sort: PluginLibraryPresentation.MarketplaceSort, scroll: PluginLibraryScrollView = PluginLibraryScrollView(),
         onSort: @escaping (PluginLibraryPresentation.MarketplaceSort) -> Void) {
        self.repositories = repositories
        self.scroll = scroll
        let plugins = Self.plugins(in: repositories, search: search, filter: filter, sort: sort)
        let heading = PluginLibraryListTabContent(title: localized("All Plugins (\(plugins.count))"), active: true, dot: false, roundsUnderline: false)
        let sortTitle = sort == .newest ? localized("Sort by: Newest") : localized("Sort by: Name")
        let sortCapsule = PluginLibraryCapsule([
            HostLabel.library(sortTitle, size: 12, weight: .medium, color: HostStyle.Chrome.body),
            PluginLibraryGlyphView(.caretDown, size: 10, color: HostStyle.Chrome.body)
        ], padding: 11, height: 26)
        sortCapsule.roundsScaledContentDown = true
        let picker = PluginLibraryButton(title: sortTitle, content: sortCapsule)
        picker.menuItems = {
            [(localized("Newest"), PluginLibraryPresentation.MarketplaceSort.newest), (localized("Name"), .name)].map { title, value in
                let item = HostMenuItem(title) { onSort(value) }
                item.state = sort == value ? .on : .off
                return item
            }
        }

        let sortSlot = PluginLibraryStack()
        sortSlot.items = [.init(picker, after: 6)]
        header = PluginLibraryLine([heading, NSView(), sortSlot], spacing: 8, flexible: 1)
        footnote = .library(localized("From \(repositories.selectedSource.github)"), size: 11.5,
                             color: HostStyle.Chrome.secondary, lines: 1)
        footnote.alignment = .center
        super.init()
        for view in [header, rule, scroll, footnote] as [NSView] { addSubview(view) }
        scroll.list.insets = NSEdgeInsets(top: 10, left: 0, bottom: 8, right: 0)
        var contents: [NSView] = []
        switch repositories.listing {
        case .idle, .loading:
            let loading = PluginLibraryLine([PluginLibraryProgressIndicator(),
                HostLabel.library(localized("Loading Plugins…"), size: 12.5, color: HostStyle.Chrome.secondary)], spacing: 8)
            contents.append(Self.empty(loading, inset: 24))
        case .failed(let message):
            let reason = HostLabel.library(message, size: 12, color: .systemOrange)
            reason.alignment = .center
            let retry = PanelPillButton(title: localized("Retry"), prominent: false, action: repositories.refresh)
            contents.append(Self.empty(reason, retry, inset: 20))
        case .loaded(let listing):
            if listing.isTruncated {
                contents.append(HostLabel.library(localized("Showing the first 1,000 releases; more may exist."), size: 11.5, color: .systemOrange))
            }
            if plugins.isEmpty {
                let message = search.isEmpty && filter == .all ? localized("No published Plugins found in this repository.")
                    : localized("No matching Plugins.")
                contents.append(Self.empty(HostLabel.library(message, size: 12.5, color: HostStyle.Chrome.secondary), inset: 24))
            }
            contents += plugins.map { plugin in
                MarketplaceRowView(plugin: plugin, state: repositories.state(for: plugin), isBusy: repositories.isInstalling) {
                    repositories.install(plugin)
                }
            }
        }
        scroll.list.setViews(contents, spacing: 8)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    private static func empty(_ views: NSView..., inset: CGFloat) -> PluginLibraryStack {
        let stack = PluginLibraryStack()
        stack.alignment = .center
        stack.insets = NSEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
        stack.setViews(views, spacing: 8)
        return stack
    }

    private static func plugins(in repositories: PluginRepositoryModel, search: String,
                                filter: PluginLibraryPresentation.MarketplaceFilter, sort: PluginLibraryPresentation.MarketplaceSort) -> [PublishedPlugin] {
        guard case .loaded(let listing) = repositories.listing else { return [] }
        var plugins = listing.plugins.filter {
            search.isEmpty || $0.releaseTitle.localizedCaseInsensitiveContains(search)
                || $0.id.rawValue.localizedCaseInsensitiveContains(search)
        }
        switch filter {
        case .all: break
        case .installed: plugins = plugins.filter { repositories.state(for: $0) == .installed }
        case .notInstalled: plugins = plugins.filter { repositories.state(for: $0) != .installed }
        }
        if sort == .name { plugins.sort { $0.releaseTitle.localizedStandardCompare($1.releaseTitle) == .orderedAscending } }
        return plugins
    }

    override func measure(width: CGFloat) -> NSSize {
        let width = width.isFinite ? width : 420
        return NSSize(width: width, height: 16 + header.measure(width: width).height
                      + scroll.list.measure(width: width).height + footerHeight(width: width))
    }

    private func footerHeight(width: CGFloat) -> CGFloat { footnote.librarySize(width: width - 16).height + 20 }

    override func placeContent() {
        let width = bounds.width
        let headerHeight = header.measure(width: width).height
        place(header, x: 0, y: 16, width: width, height: headerHeight)
        let top = 16 + headerHeight
        rule.frame = NSRect(x: 0, y: top - 0.5, width: width, height: 0.5)
        let end = max(top, bounds.height - footerHeight(width: width))
        place(scroll, x: 0, y: top, width: width, height: end - top)
        scroll.layoutList()
        let size = footnote.librarySize(width: width - 16)
        place(footnote, x: 8, y: end + 6, width: width - 16, height: size.height)
    }
}
