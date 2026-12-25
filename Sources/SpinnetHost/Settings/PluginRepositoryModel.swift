import Combine
import Foundation
import SpinnetCore

/// The Library's remote repository browser. It lists releases on request and
/// installs only a package the user chose, through the Library's review.
final class PluginRepositoryModel: ObservableObject {
    enum Listing: Equatable {
        case idle
        case loading
        case loaded(PluginRepositoryListing)
        case failed(String)
    }

    enum InstallState: Equatable {
        case available
        /// Chosen while another Plugin installs; its turn comes by itself.
        case waiting
        case downloading
        case awaitingReview
        case installed
        case failed(String)
    }

    static let repositoriesKey = "plugin-repositories.github"
    static let official = try! PluginUpdateSource(github: OfficialPlugin.repository)

    @Published private(set) var isPresented = false
    @Published private(set) var repositories: [PluginUpdateSource]
    @Published private(set) var selectedSource: PluginUpdateSource
    /// What is shown. Refreshing keeps a list that is there.
    @Published private(set) var listing: Listing = .idle
    @Published private(set) var isRefreshing = false
    /// Why the list shown could not be brought up to date.
    @Published private(set) var refreshFailure: String?
    @Published private(set) var repositoryError: String?
    @Published private(set) var pendingReview: PendingPluginInstallation?
    @Published private var activePlugin: PluginID?
    @Published private var waiting: [PublishedPlugin] = []
    /// Installed since the Marketplace was opened: they keep their place in
    /// its list until the user leaves it.
    @Published private(set) var installedThisVisit: Set<PluginID> = []
    @Published private var failures: [PluginID: String] = [:]
    /// What a listed Plugin that is not installed contains.
    enum Contents: Equatable {
        case reading
        case read(PluginPackage)
        /// Its package is too large to fetch for this, or is not the release's.
        case unavailable
        case failed

        static func == (left: Contents, right: Contents) -> Bool {
            switch (left, right) {
            case (.reading, .reading), (.unavailable, .unavailable), (.failed, .failed): true
            case (.read(let left), .read(let right)): left.manifest == right.manifest && left.rootURL == right.rootURL
            default: false
            }
        }
    }

    /// By release asset, so a package belongs to one version in one repository.
    @Published private var packages: [URL: Contents] = [:]

    var listReleases: ((PluginUpdateSource, HostFetchedSections.Cancellation) throws -> PluginRepositoryListing)?
    var lookUpRelease: ((PublishedPlugin, PluginUpdateSource, HostFetchedSections.Cancellation) throws -> PluginReleaseLookup)?
    /// Reads the release's package, downloading it at first.
    var readPackage: ((PublishedPlugin, PluginUpdateSource, HostFetchedSections.Cancellation) throws -> PluginPackage?)?

    private let queue = DispatchQueue(label: "Spinnet.PluginRepository") // Not localized: a dispatch queue label
    lazy var runInBackground: (@escaping () -> Void) -> Void = { [queue] in queue.async(execute: $0) }
    var runListingInBackground: (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInitiated).async(execute: $0) }
    private let packageQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        return queue
    }()
    lazy var runPackageInBackground: (@escaping () -> Void) -> Void = { [packageQueue] in packageQueue.addOperation($0) }
    var deliver: (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }

    private let defaults: UserDefaults
    private let isInstalled: (PluginID) -> Bool
    private let review: (URL) throws -> PluginInstallationReview
    private let install: (PendingPluginInstallation) throws -> Void
    private var listingGeneration = 0
    private var lookupGeneration = 0
    private var listingCancellation: HostFetchedSections.Cancellation?
    private var lookupCancellation: HostFetchedSections.Cancellation?
    private var packageCancellation = HostFetchedSections.Cancellation()
    private var observations: [AnyCancellable] = []

    init(defaults: UserDefaults, isInstalled: @escaping (PluginID) -> Bool,
         review: @escaping (URL) throws -> PluginInstallationReview,
         install: @escaping (PendingPluginInstallation) throws -> Void) {
        self.defaults = defaults
        self.isInstalled = isInstalled
        self.review = review
        self.install = install
        var sources = [Self.official]
        for name in defaults.stringArray(forKey: Self.repositoriesKey) ?? [] {
            guard let source = try? PluginUpdateSource(github: name),
                  !sources.contains(where: { $0.isSame(as: source) }) else { continue }
            sources.append(source)
        }
        repositories = sources
        selectedSource = Self.official
    }

    func observeInstalledPlugins<P: Publisher>(_ changes: P) where P.Failure == Never {
        changes.sink { [weak self] _ in
            self?.objectWillChange.send()
            // A removed Plugin's icon went with its package.
            self?.readListedPackages()
        }.store(in: &observations)
    }

    var isInstalling: Bool { activePlugin != nil }

    func open() {
        isPresented = true
        refresh()
    }

    /// Cancel work and ignore any result that arrived as the browser closed.
    func close() {
        listingGeneration += 1
        lookupGeneration += 1
        listingCancellation?.cancel()
        listingCancellation = nil
        lookupCancellation?.cancel()
        lookupCancellation = nil
        cancelPackages()
        pendingReview = nil
        activePlugin = nil
        waiting = []
        isRefreshing = false
        refreshFailure = nil
        isPresented = false
        endVisit()
    }

    /// The user left the Marketplace's list.
    func endVisit() {
        if !installedThisVisit.isEmpty { installedThisVisit = [] }
    }

    func select(_ source: PluginUpdateSource) {
        guard !isInstalling, let existing = repositories.first(where: { $0.isSame(as: source) }) else { return }
        guard !selectedSource.isSame(as: existing) else { return }
        selectedSource = existing
        failures = [:]
        listing = .idle
        refresh()
    }

    /// Accepts an owner/name or a normal HTTPS GitHub repository URL; requests
    /// are constructed from the validated source, never from the entered URL.
    func addRepository(_ input: String) -> Bool {
        guard !isInstalling else { return false }
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let repository: String
        if value.contains("://") {
            guard let url = URLComponents(string: value), url.scheme?.lowercased() == "https",
                  url.host?.lowercased() == "github.com", url.user == nil, url.password == nil,
                  url.port == nil, url.query == nil, url.fragment == nil else {
                repositoryError = localized("Enter owner/name or a github.com URL.")
                return false
            }
            repository = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        } else {
            repository = value
        }
        guard let source = try? PluginUpdateSource(github: repository) else {
            repositoryError = localized("Enter owner/name or a github.com URL.")
            return false
        }
        repositoryError = nil
        if let existing = repositories.first(where: { $0.isSame(as: source) }) {
            select(existing)
            return true
        }
        repositories.append(source)
        saveRepositories()
        select(source)
        return true
    }

    var canRemoveSelected: Bool { !selectedSource.isSame(as: Self.official) && !isInstalling }

    func removeSelected() {
        guard canRemoveSelected else { return }
        repositories.removeAll { $0.isSame(as: selectedSource) }
        saveRepositories()
        select(Self.official)
    }

    private func saveRepositories() {
        defaults.set(repositories.filter { !$0.isSame(as: Self.official) }.map(\.github), forKey: Self.repositoriesKey)
    }

    func refresh() {
        guard isPresented, !isInstalling, let listReleases else { return }
        listingGeneration += 1
        let request = listingGeneration, source = selectedSource
        listingCancellation?.cancel()
        let cancellation = HostFetchedSections.Cancellation()
        listingCancellation = cancellation
        cancelPackages()
        refreshFailure = nil
        isRefreshing = true
        if case .loaded = listing {} else { listing = .loading }
        runListingInBackground { [weak self] in
            let result = Result { try listReleases(source, cancellation) }
            self?.deliver {
                guard let self, self.isPresented, self.listingGeneration == request else { return }
                self.listingCancellation = nil
                self.isRefreshing = false
                switch result {
                case .success(let listing):
                    self.listing = .loaded(listing)
                    self.readListedPackages()
                case .failure(let error):
                    guard case .loaded = self.listing else { return self.listing = .failed(localizedFailure(error)) }
                    self.refreshFailure = localizedFailure(error)
                    self.readListedPackages()
                }
            }
        }
    }

    /// The Plugin Icon the listed release declares, once it has been read.
    func icon(for plugin: PublishedPlugin) -> MenuItemIcon? {
        guard case .read(let package) = contents(of: plugin) else { return nil }
        return MenuItemIcon(manifest: package.manifest, packageRoot: package.rootURL)
    }

    /// What the listed release contains. Nil until it is asked for.
    func contents(of plugin: PublishedPlugin) -> Contents? {
        guard let package = plugin.packageURL else { return .unavailable }
        return packages[package]
    }

    /// Reads what `plugin` contains unless it is read or being read. The
    /// details ask for a Plugin the listing did not reach, or again after a
    /// failure.
    func readContents(of plugin: PublishedPlugin) {
        guard isPresented, let readPackage, let package = plugin.packageURL else { return }
        switch packages[package] {
        case .reading?, .read?, .unavailable?: return
        case .failed?, nil: packages[package] = .reading
        }
        let source = selectedSource, cancellation = packageCancellation
        runPackageInBackground { [weak self] in
            guard !cancellation.isCancelled else { return }
            let result = Result { try readPackage(plugin, source, cancellation) }
            self?.deliver {
                guard let self, !cancellation.isCancelled else { return }
                self.packages[package] = switch result {
                case .success(let contents?): .read(contents)
                case .success(nil): .unavailable
                case .failure: .failed
                }
            }
        }
    }

    /// Reads the listed Plugins that are not installed. One that cannot be
    /// read leaves the card its initials.
    private func readListedPackages() {
        guard isPresented, case .loaded(let listing) = listing else { return }
        for plugin in listing.plugins.filter({ !isInstalled($0.id) }).prefix(PluginUpdateBudgets.maximumListedPackages)
        where contents(of: plugin) == nil { readContents(of: plugin) }
    }

    /// What was being read is asked for again by the next listing.
    private func cancelPackages() {
        packageCancellation.cancel()
        packageCancellation = HostFetchedSections.Cancellation()
        packages = packages.filter { if case .read = $0.value { true } else { false } }
    }

    func state(for plugin: PublishedPlugin) -> InstallState {
        if activePlugin == plugin.id {
            return pendingReview == nil ? .downloading : .awaitingReview
        }
        if isInstalled(plugin.id) { return .installed }
        if waiting.contains(where: { $0.id == plugin.id }) { return .waiting }
        if let failure = failures[plugin.id] { return .failed(failure) }
        return .available
    }

    /// Installs it, or puts it in line behind the one being installed.
    func install(_ plugin: PublishedPlugin) {
        guard isPresented, !isInstalled(plugin.id), activePlugin != plugin.id,
              case .loaded(let result) = listing, result.plugins.contains(plugin) else { return }
        if isInstalling {
            if !waiting.contains(where: { $0.id == plugin.id }) { waiting.append(plugin) }
        } else {
            startInstalling(plugin)
        }
    }

    /// The install under way ended, whichever way: the next in line starts.
    private func finishInstalling() {
        activePlugin = nil
        while !waiting.isEmpty {
            let next = waiting.removeFirst()
            if !isInstalled(next.id) { return startInstalling(next) }
        }
    }

    private func startInstalling(_ plugin: PublishedPlugin) {
        guard let lookUpRelease else { return }
        lookupGeneration += 1
        let request = lookupGeneration, source = selectedSource
        let cancellation = HostFetchedSections.Cancellation()
        lookupCancellation = cancellation
        activePlugin = plugin.id
        failures[plugin.id] = nil
        runInBackground { [weak self] in
            guard !cancellation.isCancelled else { return }
            let result = Result { try lookUpRelease(plugin, source, cancellation) }
            self?.deliver { self?.finishLookup(plugin, source: source, result: result, request: request) }
        }
    }

    private func finishLookup(_ plugin: PublishedPlugin, source: PluginUpdateSource,
                              result: Result<PluginReleaseLookup, Error>, request: Int) {
        guard isPresented, lookupGeneration == request, activePlugin == plugin.id else { return }
        lookupCancellation = nil
        do {
            guard !isInstalled(plugin.id) else { return finishInstalling() }
            let lookup = try result.get()
            guard let offer = lookup.offer else {
                let reason = lookup.refusals.first.map { localized("\($0.version) was refused: \($0.localizedReason)") }
                failures[plugin.id] = HostLocalization.joiningSentences(
                    [localized("No compatible release of \(plugin.releaseTitle) could be installed.")] + [reason].compactMap { $0 })
                return finishInstalling()
            }
            let checked = try review(offer.packageURL)
            guard checked.manifest == offer.manifest, checked.manifest.id == plugin.id,
                  checked.manifest.updateSource.map(source.isSame) == true else {
                throw PluginUpdateError.changedSinceCheck(HostText("The downloaded package changed.")) // Not localized: HostText is localized by localizedFailure
            }
            let pending = PendingPluginInstallation(source: offer.packageURL, review: checked,
                                                    installationSource: .github(source))
            if !checked.needsConfirmation {
                try finishInstall(pending)
            } else {
                pendingReview = pending
            }
        } catch {
            if case .rateLimited(let reset) = error as? PluginUpdateError {
                failures[plugin.id] = localizedFailure(PluginRepositoryError.rateLimited(resetsAt: reset))
            } else {
                failures[plugin.id] = localizedFailure(error)
            }
            finishInstalling()
        }
    }

    private func finishInstall(_ pending: PendingPluginInstallation) throws {
        let id = pending.review.manifest.id
        guard !isInstalled(id), try review(pending.source).matchesAccessReview(pending.review) else {
            throw PluginUpdateError.changedSinceCheck(HostText("The downloaded package changed.")) // Not localized: HostText is localized by localizedFailure
        }
        try install(pending)
        failures[id] = nil
        installedThisVisit.insert(id)
        finishInstalling()
    }

    /// The user agreed to what the review lists.
    func confirmReview() {
        guard let pending = pendingReview?.agreed() else { return }
        pendingReview = nil
        do {
            try finishInstall(pending)
        } catch {
            failures[pending.review.manifest.id] = localizedFailure(error)
            finishInstalling()
        }
    }

    /// Cancel is the user's choice, not a failure: the Plugin can be installed again.
    func cancelReview() {
        guard pendingReview != nil else { return }
        pendingReview = nil
        finishInstalling()
    }
}
