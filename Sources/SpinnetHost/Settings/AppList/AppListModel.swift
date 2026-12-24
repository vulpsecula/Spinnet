import AppKit
import SpinnetCore

/// What one App list offers and what choosing in it does. The three places
/// that choose an App differ only in this.
struct AppListContent {
    enum Mark { case none, chosen, locked }

    struct Item {
        var app: ListedApp
        /// Shown instead of the App's own icon, such as Spinnet's for the
        /// default Menu.
        var icon: NSImage?
        /// Quiet text at the row's end, such as "3 Slots".
        var detail: String?
        var mark = Mark.none
    }

    struct Section {
        var title: String?
        var items: [Item]
    }

    /// A destructive action about what the list edits, under Choose in Finder.
    struct Removal {
        let title: String
        let perform: () -> Void
    }

    /// Sections above Running and Applications, which leave out what these
    /// already list.
    var leading: [Section] = []
    /// The Apps to tick in the sections the catalog fills.
    var isChosen: (ListedApp) -> Bool = { _ in false }
    /// Whether an identifier alone will do, for an App not on this Mac.
    var acceptsBundleIdentifiers = true
    var removal: Removal?
}

/// The App list's rows for a search and which one Return chooses. Rows are
/// addressed by position: the last is Choose in Finder.
final class AppListModel {
    struct Row: Equatable {
        enum Kind: Equatable {
            case header(String)
            case app(ListedApp)
        }

        let kind: Kind
        var detail: String?
        var mark = AppListContent.Mark.none
        var icon: NSImage?

        var app: ListedApp? {
            guard case .app(let app) = kind else { return nil }
            return app
        }
    }

    enum Highlight: Equatable {
        case row(Int)
        case finder
        case removal
    }

    private let catalog: AppCatalog
    private let read: () -> AppListContent
    private(set) var content: AppListContent
    private(set) var rows: [Row] = []
    private(set) var highlight: Highlight = .finder
    private(set) var query = ""

    /// `content` is read again after each change, so ticks follow the model.
    init(catalog: AppCatalog = .shared, content: @escaping () -> AppListContent) {
        self.catalog = catalog
        read = content
        self.content = content()
        rebuild()
        highlightChosenOrFirst()
    }

    func refreshCatalog(completion: @escaping () -> Void) {
        catalog.refresh { [weak self] in
            self?.reload()
            completion()
        }
    }

    /// Reads the content again and keeps the highlighted App.
    func reload() {
        let app = highlightedApp
        content = read()
        rebuild()
        if let app, let index = rows.firstIndex(where: { $0.app == app }) { highlight = .row(index) }
        else if case .row = highlight { highlightFirst() }
        else if highlight == .removal, content.removal == nil { highlight = .finder }
    }

    func search(_ text: String) {
        guard text != query else { return }
        query = text
        rebuild()
        if trimmedQuery.isEmpty { highlightChosenOrFirst() } else { highlightFirst() }
    }

    func remember(_ app: ListedApp) { catalog.remember(app) }

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var highlightedApp: ListedApp? {
        guard case .row(let index) = highlight, rows.indices.contains(index) else { return nil }
        return rows[index].app
    }

    func highlight(_ target: Highlight) {
        if case .row(let index) = target, !rows.indices.contains(index) || rows[index].app == nil { return }
        highlight = target
    }

    /// Up and Down go through the Apps, then Choose in Finder and the
    /// removal, and stop at either end.
    func moveHighlight(by step: Int) {
        var stops = rows.indices.filter { rows[$0].app != nil }.map(Highlight.row) + [.finder]
        if content.removal != nil { stops.append(.removal) }
        let current = stops.firstIndex(of: highlight) ?? 0
        highlight = stops[min(max(0, current + step), stops.count - 1)]
    }

    private func highlightFirst() {
        highlight = rows.firstIndex { $0.app != nil }.map(Highlight.row) ?? .finder
    }

    private func highlightChosenOrFirst() {
        if let chosen = rows.firstIndex(where: { $0.app != nil && $0.mark == .chosen }) { highlight = .row(chosen) }
        else { highlightFirst() }
    }

    // MARK: Rows

    private func rebuild() {
        let sections = allSections
        let query = trimmedQuery
        guard !query.isEmpty else {
            rows = sections.flatMap { section in
                section.items.isEmpty ? [] : (section.title.map { [Row(kind: .header($0))] } ?? []) + section.items.map(Self.row)
            }
            return
        }
        let ranked = sections.flatMap(\.items).enumerated().compactMap { index, item in
            Self.rank(of: item.app, for: query).map { (rank: $0, index: index, item: item) }
        }
        let matches = ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map { Self.row($0.item) }
        if !matches.isEmpty {
            rows = [Row(kind: .header(localized("Best match")))] + matches
        } else if content.acceptsBundleIdentifiers, query.contains("."), !query.hasPrefix("."), !query.hasSuffix("."),
                  AppBundleIdentifier(validating: query) != nil {
            let app = ListedApp(bundleID: query)
            rows = [Row(kind: .header(app.url == nil ? localized("Not on this Mac") : localized("Best match"))),
                    Row(kind: .app(app), mark: content.isChosen(app) ? .chosen : .none)]
        } else {
            rows = []
        }
    }

    private static func row(_ item: AppListContent.Item) -> Row {
        Row(kind: .app(item.app), detail: item.detail, mark: item.mark, icon: item.icon)
    }

    private var allSections: [AppListContent.Section] {
        var listed = Set(content.leading.flatMap { $0.items.map(\.app) })
        func section(_ title: String, _ apps: [ListedApp]) -> AppListContent.Section {
            AppListContent.Section(title: title, items: apps.filter { listed.insert($0).inserted }.map {
                AppListContent.Item(app: $0, mark: content.isChosen($0) ? .chosen : .none)
            })
        }
        return content.leading + [section(localized("Chosen in Finder"), catalog.chosenInFinder),
                                  section(localized("Running"), catalog.running),
                                  section(localized("Applications"), catalog.installed)]
    }

    /// How well an App answers the search, 0 the best; nil when it does not.
    /// An App shown by its translated name also answers to its own.
    static func rank(of app: ListedApp, for query: String) -> Int? {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        func rank(_ name: String) -> Int? {
            if name.compare(query, options: options) == .orderedSame { return 0 }
            if name.range(of: query, options: options.union(.anchored)) != nil { return 1 }
            if name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .contains(where: { $0.range(of: query, options: options.union(.anchored)) != nil }) { return 2 }
            return name.range(of: query, options: options) == nil ? nil : 3
        }
        let names = [app.name] + (app.url.map { [$0.deletingPathExtension().lastPathComponent] } ?? [])
        if let best = names.compactMap(rank).min() { return best }
        return app.bundleID?.range(of: query, options: options) == nil ? nil : 4
    }
}
