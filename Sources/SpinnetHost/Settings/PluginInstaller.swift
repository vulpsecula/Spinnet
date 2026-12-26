import AppKit
import Combine
import SpinnetCore
import SpinnetWindowing

/// Where a Plugin's package and what Spinnet keeps for it are changed for
/// good. `InstalledPluginFiles` is the Host's.
protocol PluginInstallerStore {
    func review(_ package: URL) throws -> PluginInstallationReview
    func install(_ pending: PendingPluginInstallation) throws -> PluginManifest
    /// `agreed` says that the user agreed to what the offer's review lists.
    func apply(_ update: PluginUpdateOffer, agreed: Bool) throws -> PluginManifest
    /// Both return how to take that back.
    func remove(_ pluginID: PluginID, keepingData: Bool) throws -> HostUndoSteps?
    func clearData(of pluginID: PluginID) throws -> HostUndoSteps?
    func agree(to manifest: PluginManifest) throws
    func source(of pluginID: PluginID) -> PluginInstallationSource
    func retainedData() throws -> [RetainedPluginData]
}

/// What became of an update the user asked for.
enum PluginUpdateOutcome {
    case installed
    /// The new version runs, but what it moved in the Menu and the Plugin's
    /// settings was not saved.
    case installedWithoutSaving(Error)
    case notInstalled(Error)
}

extension PluginInstallationStore {
    /// Installs a package the user agreed to, or one that asks for nothing
    /// they had not agreed to before.
    @discardableResult
    func install(_ pending: PendingPluginInstallation) throws -> PluginManifest {
        try install(from: pending.source, source: pending.installationSource,
                    agreedTo: pending.isAgreed ? pending.review : nil)
    }
}

struct InstalledPluginFiles: PluginInstallerStore {
    let store: PluginInstallationStore
    let updater: PluginUpdater

    func review(_ package: URL) throws -> PluginInstallationReview { try store.review(package) }

    func install(_ pending: PendingPluginInstallation) throws -> PluginManifest { try store.install(pending) }

    func apply(_ update: PluginUpdateOffer, agreed: Bool) throws -> PluginManifest { try updater.apply(update, agreed: agreed) }

    func remove(_ pluginID: PluginID, keepingData: Bool) throws -> HostUndoSteps? {
        defer { updater.discardOffers(for: pluginID) }
        return steps(try store.uninstallKeepingUndo(pluginID, keepingData: keepingData))
    }

    func clearData(of pluginID: PluginID) throws -> HostUndoSteps? { steps(try store.clearPluginDataKeepingUndo(pluginID)) }

    func agree(to manifest: PluginManifest) throws { try store.agree(to: manifest) }

    func source(of pluginID: PluginID) -> PluginInstallationSource { store.installationSource(for: pluginID) }

    func retainedData() throws -> [RetainedPluginData] { try store.retainedPluginData() }

    private func steps(_ undo: PluginUndo) -> HostUndoSteps {
        HostUndoSteps(undo: { try store.undo(undo) }, discard: { store.discard(undo) })
    }
}

/// The one way the Host installs, updates and removes a Plugin, clears its
/// data and records what the user agreed to. It asks first where the user has
/// something to answer, says what happened, and brings everything that shows
/// Plugins up to date after each change, a failed one and an undone one too.
final class PluginInstaller: ObservableObject {
    /// A package that waits for the user to agree to what it asks for.
    @Published private(set) var pendingInstallation: PendingPluginInstallation?
    /// A removal that waits for the user to say whether the data goes too.
    @Published private(set) var pendingRemoval: PendingPluginRemoval?
    /// Why a package was not installed, shown as an alert.
    @Published var installationResult: PluginInstallationResult?
    /// Goes up after each change to the installed Plugins or what they keep.
    @Published private(set) var revision = 0

    /// Nothing can be installed or removed without one.
    var store: PluginInstallerStore?
    /// Where an update's Migrations find the settings its earlier version left.
    var pluginSettings: PluginSettingsStore?
    /// What Spinnet keeps for a Plugin besides its package and access.
    var keptData: (PluginID) -> PluginKeptData = { _ in PluginKeptData() }
    /// The new version, the one it replaces and what became of the update.
    var onUpdate: ((PluginManifest, InstalledPlugin?, PluginUpdateOutcome) -> Void)?
    /// What the Menu and running Actions may do has changed.
    var onChange: (() -> Void)?

    /// Asks the user for a package, nil when they chose none.
    var askForPackage: () -> URL? = {
        let panel = HostDialogs.makeOpenPanel()
        panel.title = localized("Install Plugin from File")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private let menuEditor: MenuEditorModel
    private var undo: HostUndoPresenter? { menuEditor.undo }
    private var installed: InstalledPlugins { menuEditor.editor.installedPlugins }

    init(menuEditor: MenuEditorModel) { self.menuEditor = menuEditor }

    /// A Refused Plugin is not: installing replaces it and keeps its data and Slots.
    func isInstalled(_ pluginID: PluginID) -> Bool { installed.manifest(pluginID) != nil }
    func source(of pluginID: PluginID) -> PluginInstallationSource { store?.source(of: pluginID) ?? .unknown }

    private func requireStore() throws -> PluginInstallerStore {
        guard let store else { throw CocoaError(.featureUnsupported) }
        return store
    }

    private func pluginsDidChange() {
        menuEditor.refreshMenuSlots()
        revision += 1
        onChange?()
    }

    private func undoing(_ steps: HostUndoSteps) -> HostUndoSteps {
        HostUndoSteps(undo: { [weak self] in
            defer { self?.pluginsDidChange() }
            try steps.undo()
        }, discard: steps.discard)
    }

    // MARK: Install

    func choosePackage() {
        if let url = askForPackage() { installPackage(at: url) }
    }

    /// Installs a package from a file, asking first when it wants new access
    /// or misses a prerequisite.
    func installPackage(at url: URL) {
        guard let store else { return }
        do {
            try install(PendingPluginInstallation(source: url, review: try store.review(url)))
        } catch {
            // A readable declaration identifies a local update even when the
            // package fails the Host's install checks.
            let manifestURL = url.appendingPathComponent("manifest.json")
            if let data = try? Data(contentsOf: manifestURL), let candidate = try? PluginManifestLoader.decode(data),
               installed.isInstalled(candidate.id) {
                let previous = installed.installed(candidate.id)
                if previous?.version != candidate.version, let onUpdate {
                    // The update summary reports it.
                    onUpdate(candidate, previous, .notInstalled(error))
                    return
                }
            }
            reportFailure(error)
        }
    }

    func confirmPendingInstallation() {
        guard let pending = pendingInstallation else { return }
        pendingInstallation = nil
        do {
            try install(pending.agreed())
        } catch {
            reportFailure(error)
        }
    }

    func cancelPendingInstallation() { pendingInstallation = nil }

    private func reportFailure(_ error: Error, title: String = localized("Plugin Not Installed")) {
        installationResult = PluginInstallationResult(title: title, message: error.localizedDescription)
    }

    private func install(_ pending: PendingPluginInstallation) throws {
        let candidate = pending.review.manifest
        let previous = installed.installed(candidate.id)
        if installed.isInstalled(candidate.id), previous?.version != candidate.version {
            if !pending.isAgreed, !pending.review.requestedAccess.isEmpty {
                var pending = pending
                pending.installed = previous
                pendingInstallation = pending
                return
            }
            update(candidate, replacing: previous) { try $0.install(pending) }
            return
        }
        if !pending.isAgreed, pending.review.needsConfirmation {
            pendingInstallation = pending
            return
        }
        try finishInstall(pending, announcing: true)
    }

    /// Installs a downloaded package whose review the user answered, or that
    /// asked for nothing, unless it changed since. Nothing is placed into Slots.
    func installDownloaded(_ pending: PendingPluginInstallation) throws {
        guard try review(pending.source).matchesAccessReview(pending.review) else { throw Self.packageChanged }
        try finishInstall(pending, announcing: false)
    }

    /// What installing the package would ask of the user.
    func review(_ package: URL) throws -> PluginInstallationReview { try requireStore().review(package) }

    static let packageChanged = PluginUpdateError.changedSinceCheck(HostText("The downloaded package changed.")) // Not localized: HostText is localized by localizedFailure

    /// A Plugin that finds data kept from before always says so.
    private func finishInstall(_ pending: PendingPluginInstallation, announcing: Bool) throws {
        let store = try requireStore()
        let id = pending.review.manifest.id
        let wasInstalled = installed.isInstalled(id)
        let returned = wasInstalled ? nil : keptData(id).returned
        // A removal is final once its Plugin may be back.
        undo?.end()
        let manifest = try store.install(pending)
        if let error = migrate(for: manifest) { reportFailure(error, title: localized("Spinnet could not save settings")) }
        pluginsDidChange()
        if announcing || returned != nil {
            undo?.tell(wasInstalled ? localized("\(manifest.name) installed again") : localized("\(manifest.name) installed"),
                       detail: returned)
        }
    }

    // MARK: Update

    /// Applies an offer through the updater's validation and install path.
    /// `agreed` says that the user agreed to what its review lists.
    func installUpdate(_ update: PluginUpdateOffer, agreed: Bool = false) {
        self.update(update.manifest, replacing: installed.installed(update.manifest.id)) { try $0.apply(update, agreed: agreed) }
    }

    private func update(_ candidate: PluginManifest, replacing previous: InstalledPlugin?,
                        install: (PluginInstallerStore) throws -> PluginManifest) {
        guard let store else { return }
        do {
            let manifest = try install(store)
            let failure = migrate(for: manifest)
            pluginsDidChange()
            onUpdate?(manifest, previous, failure.map(PluginUpdateOutcome.installedWithoutSaving) ?? .installed)
        } catch {
            onUpdate?(candidate, previous, .notInstalled(error))
        }
    }

    /// An update's Migrations move the data its earlier version left, as they
    /// would at the next launch. The Plugin is installed either way.
    private func migrate(for manifest: PluginManifest) -> Error? {
        do {
            let menuChanged = try menuEditor.migrateActions {
                try StoredDataMigration.applyMigrations(declaredBy: manifest, to: $0, pluginSettings: pluginSettings)
            }
            if menuChanged { try menuEditor.persistConfiguration?(menuEditor.editor.configuration) }
            return nil
        } catch {
            return error
        }
    }

    // MARK: Remove

    /// A Plugin that keeps nothing goes at once. Only one that does asks
    /// whether its data goes too. A Refused Plugin is removed as any is.
    func requestRemoval(of pluginID: PluginID) {
        guard let name = installed.manifest(pluginID)?.name
            ?? installed.refusedPlugins.first(where: { $0.id == pluginID })?.libraryName else { return }
        let plugin = PendingPluginRemoval(pluginID: pluginID, name: name, kept: keptData(pluginID))
        if plugin.kept.isEmpty { remove(plugin, keepingData: false) } else { pendingRemoval = plugin }
    }

    func cancelRemoval() { pendingRemoval = nil }

    func confirmRemoval(keepingData: Bool) {
        guard let plugin = pendingRemoval else { return }
        pendingRemoval = nil
        remove(plugin, keepingData: keepingData)
    }

    /// Names the Slots whose Menu Items use the Plugin, in the default Menu
    /// and in App Overrides, since those stay and stop working.
    var removalConsequence: String? {
        guard let plugin = pendingRemoval, let usage = menuEditor.slotUsage(of: plugin.pluginID) else { return nil }
        return usage.count == 1 ? localized("\(usage.slots) becomes unavailable") : localized("\(usage.slots) become unavailable")
    }

    private func remove(_ plugin: PendingPluginRemoval, keepingData: Bool) {
        guard let store else { return }
        // Removing can unregister the Plugin before a later cleanup fails.
        // The Slots show that state while the retained data stays retryable.
        defer { pluginsDidChange() }
        do {
            let steps = try store.remove(plugin.pluginID, keepingData: keepingData)
            let detail = menuEditor.slotUsage(of: plugin.pluginID).map {
                $0.count == 1 ? localized("\($0.slots) is unavailable") : localized("\($0.slots) are unavailable")
            }
            let title = localized("\(plugin.name) removed")
            if let steps { undo?.offer(title, detail: detail, undoing(steps)) } else { undo?.tell(title, detail: detail) }
        } catch {
            undo?.tell(localized("\(plugin.name) was not removed"), detail: localizedFailure(error))
        }
    }

    // MARK: Data and access

    /// Clears what is kept for a Plugin and returns how to take that back.
    func clearData(of pluginID: PluginID) throws -> HostUndoSteps? {
        guard let store else { return nil }
        defer { pluginsDidChange() }
        return try store.clearData(of: pluginID).map(undoing)
    }

    /// Data kept for Plugins that are not installed. Read off the main thread.
    func retainedData() throws -> [RetainedPluginData] { try store?.retainedData() ?? [] }

    /// The user agreed to everything the installed Plugin declares.
    func agree(to manifest: PluginManifest) throws {
        guard let store else { return }
        try store.agree(to: manifest)
        pluginsDidChange()
    }
}
