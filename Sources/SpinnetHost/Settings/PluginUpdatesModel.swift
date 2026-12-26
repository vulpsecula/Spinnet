import Combine
import Foundation
import SpinnetCore

/// Daily automatic Plugin Updates, manual checks, and applying available updates.
final class PluginUpdatesModel: ObservableObject {
    enum Status: Equatable {
        case notChecked
        case checking
        case upToDate
        case available
        case refused
        case failed
    }

    private struct Entry {
        /// The installed Plugin the check was made for.
        let installed: InstalledPlugin
        var status: Status
        var message: String?
        var offer: PluginUpdateOffer?
    }

    struct Confirmation: Equatable, Identifiable {
        struct Item: Equatable, Identifiable {
            let installed: InstalledPlugin
            let offer: PluginUpdateOffer
            var id: PluginID { offer.manifest.id }
            var installedVersion: String { installed.version }
            /// What the new version asks for that the user has not agreed to.
            var newAccess: [PluginCapability] { offer.review.requestedAccess }
        }

        let id = UUID()
        let items: [Item]
    }

    /// The updates the user asked for that ask for more access, kept until
    /// Settings presents them and the user answers.
    @Published private(set) var pendingConfirmation: Confirmation?

    struct Record: Codable, Equatable, Identifiable {
        private(set) var id = UUID()
        let pluginName: String
        let fromVersion: String?
        let toVersion: String?
        let date: Date
        let failure: String?
        /// Nil in a record kept by an earlier version.
        var pluginID: PluginID?
        /// Whether `toVersion` was installed although something failed: what
        /// it moved could not be saved. Nil in other records.
        var isInstalled: Bool?

        /// Whether there is still an update to install.
        var isUnfinished: Bool { failure != nil && isInstalled != true }

        /// Whether it is about this Plugin. A Plugin is its ID; its name
        /// decides only where a record has none.
        func isAbout(_ id: PluginID?, name: String) -> Bool {
            if let pluginID, let id { return pluginID == id }
            return pluginName == name
        }
    }

    private static let historyKey = "plugin-updates.history"
    private static let historyLimit = 20
    @Published private(set) var history: [Record]
    static let showsUpdateSummaryKey = "plugin-updates.show-summary"
    private static let unshownUpdatesKey = "plugin-updates.unshown-summary"
    /// Whether the Library says what was updated.
    @Published var showsUpdateSummary: Bool {
        didSet {
            guard showsUpdateSummary != oldValue else { return }
            defaults.set(showsUpdateSummary, forKey: Self.showsUpdateSummaryKey)
            if !showsUpdateSummary { updateSummaryShown() }
        }
    }
    /// Applied updates the user has neither read about nor dismissed, kept
    /// across launches.
    @Published private(set) var unshownUpdates: [Record]
    /// Applications recorded synchronously during a group of Plugin Updates.
    private var appliedInRun: [Record]?

    static let checksAutomaticallyKey = "plugin-updates.check-automatically"
    static let lastCheckKey = "plugin-updates.last-check"
    static let launchDelay = DailyCheckSchedule.launchDelay

    @Published private var entries: [PluginID: Entry] = [:]
    /// Whether a daily check runs and applies the updates it finds.
    @Published var checksAutomatically: Bool {
        didSet {
            guard checksAutomatically != oldValue else { return }
            defaults.set(checksAutomatically, forKey: Self.checksAutomaticallyKey)
            // Off, an automatic check under way stops asking; Check Now does not.
            if !checksAutomatically, let run = currentRun, run.automatic { run.cancellation.cancel() }
            schedule.reschedule()
        }
    }
    /// When every Plugin was last checked, automatically or on request, kept
    /// across launches.
    var lastCheck: Date? { schedule.lastCheck }
    @Published private(set) var isCheckingAll = false
    /// Why the last check of every Plugin did not complete for all of them.
    @Published private(set) var runFailure: String?

    /// Checks one Plugin's Update Source; it reaches the network.
    var checkPluginUpdate: ((PluginID) throws -> PluginUpdateCheck)?
    /// Checks several Plugins at once; it reaches the network and stops
    /// asking once the second argument answers true.
    var checkPluginUpdates: (([PluginID], @escaping () -> Bool) -> PluginUpdateRun)?
    /// Applies an accepted version on the main thread. The flag says that the
    /// user agreed to the access it lists. The Host records the result before
    /// this returns.
    var startUpdate: ((PluginUpdateOffer, Bool) -> Void)?
    /// Where a check runs and lands, and the clocks and timer of the daily
    /// check; see `DailyCheckSchedule`.
    var runInBackground: (DispatchQoS.QoSClass, @escaping () -> Void) -> Void {
        get { schedule.runInBackground } set { schedule.runInBackground = newValue }
    }
    var deliver: (@escaping () -> Void) -> Void {
        get { schedule.deliver } set { schedule.deliver = newValue }
    }
    var now: () -> Date { get { schedule.now } set { schedule.now = newValue } }
    var uptime: () -> TimeInterval { get { schedule.uptime } set { schedule.uptime = newValue } }
    var scheduleCheck: (TimeInterval, @escaping () -> Void) -> () -> Void {
        get { schedule.scheduleCheck } set { schedule.scheduleCheck = newValue }
    }

    private let installed: () -> [InstalledPlugin]
    private let defaults: UserDefaults
    private let schedule: DailyCheckSchedule
    /// The check of every Plugin under way, if any.
    private var currentRun: (automatic: Bool, cancellation: HostFetchedSections.Cancellation)?
    private var observations: [AnyCancellable] = []

    /// `installed` lists every installed Plugin, a Refused one too: it can be
    /// updated to a version this Host runs.
    init(installed: @escaping () -> [InstalledPlugin], defaults: UserDefaults) {
        self.installed = installed
        self.defaults = defaults
        schedule = DailyCheckSchedule(defaults: defaults, lastCheckKey: Self.lastCheckKey)
        checksAutomatically = defaults.object(forKey: Self.checksAutomaticallyKey) as? Bool ?? true
        let saved = defaults.data(forKey: Self.historyKey).flatMap { try? JSONDecoder().decode([Record].self, from: $0) }
        history = Array((saved ?? []).prefix(Self.historyLimit))
        let showsSummary = defaults.object(forKey: Self.showsUpdateSummaryKey) as? Bool ?? true
        showsUpdateSummary = showsSummary
        let unshown = defaults.data(forKey: Self.unshownUpdatesKey).flatMap { try? JSONDecoder().decode([Record].self, from: $0) }
        unshownUpdates = showsSummary ? Array((unshown ?? []).prefix(Self.historyLimit)) : []
        schedule.isEnabled = { [unowned self] in self.checksAutomatically }
        schedule.onDue = { [unowned self] in self.checkAll(automatic: true) }
        schedule.willChange = { [unowned self] in self.objectWillChange.send() }
    }

    /// Re-reads the installed Plugins whenever `changes` emits, such as after
    /// the Library installs, updates or removes one, so General's count and
    /// Check Now are current.
    func observeInstalledPlugins<P: Publisher>(_ changes: P) where P.Failure == Never {
        changes.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &observations)
    }

    /// When every Plugin was last checked, never later than now: a check
    /// recorded before the clock was set back is shown as just made.
    var shownLastCheck: Date? { schedule.shownLastCheck }

    private func installed(_ pluginID: PluginID) -> InstalledPlugin? {
        installed().first { $0.id == pluginID }
    }

    /// The installed Plugin a record is about, nil once it is removed.
    func plugin(for record: Record) -> InstalledPlugin? {
        installed().first { record.isAbout($0.id, name: $0.name) }
    }

    /// Whether `record` is a failure nothing has put right since: the newest
    /// record about a Plugin that is still installed.
    func needsRetry(_ record: Record) -> Bool {
        guard record.isUnfinished, let plugin = plugin(for: record), plugin.updateSource != nil else { return false }
        return history.first { self.plugin(for: $0)?.id == plugin.id }?.id == record.id
    }

    /// Whether the Library shows update controls for the Plugin.
    func offersUpdates(for pluginID: PluginID) -> Bool {
        installed(pluginID)?.updateSource != nil
    }

    /// A result about a version that is no longer installed, such as after the
    /// update was applied, no longer applies.
    private func entry(for pluginID: PluginID) -> Entry? {
        guard let entry = entries[pluginID], entry.installed == installed(pluginID) else { return nil }
        return entry
    }

    func status(for pluginID: PluginID) -> Status { entry(for: pluginID)?.status ?? .notChecked }
    func message(for pluginID: PluginID) -> String? { entry(for: pluginID)?.message }
    func availableVersion(for pluginID: PluginID) -> String? { entry(for: pluginID)?.offer?.manifest.version }

    private var availablePluginIDs: [PluginID] {
        installed().map(\.id).filter { status(for: $0) == .available }
    }

    var availableUpdates: [Confirmation.Item] {
        availablePluginIDs.compactMap(availableUpdate(for:))
    }

    /// How many installed Plugins have an update waiting to be applied.
    var availableUpdateCount: Int { availablePluginIDs.count }

    /// Whether any installed Plugin declares an Update Source.
    var canCheckAll: Bool { installed().contains { $0.updateSource != nil } }

    func checkForUpdate(_ pluginID: PluginID) {
        guard let installed = installed(pluginID), installed.updateSource != nil,
              status(for: pluginID) != .checking, let checkPluginUpdate else { return }
        entries[pluginID] = Entry(installed: installed, status: .checking)
        runInBackground(.userInitiated) { [weak self] in
            let result = Result { try checkPluginUpdate(pluginID) }
            self?.deliver {
                guard let self else { return }
                self.recordCheck(result, for: installed)
                self.entries[pluginID] = Self.entry(for: result, installed: installed)
            }
        }
    }

    private static func entry(for result: Result<PluginUpdateCheck, Error>, installed: InstalledPlugin) -> Entry {
        switch result {
        case .failure(let error):
            return Entry(installed: installed, status: .failed, message: localizedFailure(error))
        case .success(let check):
            // Refusals carry the version their tag names, highest first.
            let refused = check.refusals.map { localized("\($0.version) was refused: \($0.localizedReason)") }
            if let update = check.update {
                let message = HostLocalization.joiningSentences(
                    [localized("Version \(update.manifest.version) is available.")] + refused.prefix(1))
                return Entry(installed: installed, status: .available, message: message, offer: update)
            }
            if let refusal = check.refusals.first {
                return Entry(installed: installed, status: .refused,
                             message: localized("No acceptable update. \(refusal.version): \(refusal.localizedReason)"))
            }
            return Entry(installed: installed, status: .upToDate,
                         message: localized("\(check.installedVersion) is the latest version."))
        }
    }

    /// Applies a current offer. One that asks for more access is applied only
    /// once the user agreed to it; until then it stays available.
    private func apply(_ pluginID: PluginID, agreed: Bool) {
        guard let update = availableUpdate(for: pluginID), agreed || update.newAccess.isEmpty, let startUpdate else { return }
        entries[pluginID] = nil
        startUpdate(update.offer, agreed)
    }

    /// Updates one Plugin, asking first when the new version asks for more.
    func update(_ pluginID: PluginID) {
        update([pluginID])
    }

    /// Updates every Plugin that has an update waiting, in one go.
    func updateAll() {
        guard !isCheckingAll else { return }
        update(availablePluginIDs)
    }

    private func availableUpdate(for pluginID: PluginID) -> Confirmation.Item? {
        guard let entry = entry(for: pluginID), entry.status == .available, let offer = entry.offer else { return nil }
        return Confirmation.Item(installed: entry.installed, offer: offer)
    }

    /// Updates that ask for nothing new are applied at once.
    private func update(_ pluginIDs: [PluginID]) {
        let items = pluginIDs.compactMap(availableUpdate(for:))
        guard !items.isEmpty, pendingConfirmation?.items != items else { return }
        if items.allSatisfy(\.newAccess.isEmpty) {
            apply(items, agreed: false)
        } else {
            pendingConfirmation = Confirmation(items: items)
        }
    }

    private func apply(_ items: [Confirmation.Item], agreed: Bool) {
        guard appliedInRun == nil else { return }
        appliedInRun = []
        for item in items where availableUpdate(for: item.id) == item { apply(item.id, agreed: agreed) }
        finishApplicationBatch()
    }

    func declineConfirmation(_ id: Confirmation.ID) {
        guard pendingConfirmation?.id == id else { return }
        pendingConfirmation = nil
    }

    /// The user agreed to the access the updates ask for, and applies them.
    func confirmUpdate(_ id: Confirmation.ID) {
        guard let confirmation = pendingConfirmation, confirmation.id == id, appliedInRun == nil else { return }
        pendingConfirmation = nil
        apply(confirmation.items, agreed: true)
    }

    private func finishApplicationBatch() {
        let applied = appliedInRun ?? []
        appliedInRun = nil
        summarize(applied)
    }

    func recordApplication(of manifest: PluginManifest, replacing previous: InstalledPlugin?, _ outcome: PluginUpdateOutcome) {
        let failure: Error?, isInstalled: Bool?
        switch outcome {
        case .installed: (failure, isInstalled) = (nil, nil)
        case .installedWithoutSaving(let error): (failure, isInstalled) = (error, true)
        case .notInstalled(let error): (failure, isInstalled) = (error, nil)
        }
        let entry = Record(pluginName: manifest.name, fromVersion: previous?.version, toVersion: manifest.version,
                           date: now(), failure: failure.map(localizedFailure), pluginID: manifest.id, isInstalled: isInstalled)
        record(entry)
        if appliedInRun != nil {
            appliedInRun?.append(entry)
        } else {
            summarize([entry])
        }
    }

    private func summarize(_ applied: [Record]) {
        guard showsUpdateSummary, !applied.isEmpty else { return }
        unshownUpdates = Array((unshownUpdates + applied).suffix(Self.historyLimit))
        saveUnshownUpdates()
    }

    /// The user read `updateSummary` or dismissed it.
    func updateSummaryShown() {
        guard !unshownUpdates.isEmpty else { return }
        unshownUpdates = []
        saveUnshownUpdates()
    }

    private func saveUnshownUpdates() {
        if unshownUpdates.isEmpty {
            defaults.removeObject(forKey: Self.unshownUpdatesKey)
        } else if let data = try? JSONEncoder().encode(unshownUpdates) {
            defaults.set(data, forKey: Self.unshownUpdatesKey)
        }
    }

    /// What the Library says of the updates applied since the user last read
    /// about them.
    struct Summary: Equatable {
        let title: String
        let detail: String
        /// The one Plugin it is about.
        var pluginID: PluginID?
        var hasFailure = false
    }

    var updateSummary: Summary? {
        // A Plugin updated twice, or again after a failure, counts once.
        var latest: [Record] = []
        for record in unshownUpdates {
            latest.removeAll { $0.isAbout(record.pluginID, name: record.pluginName) }
            latest.append(record)
        }
        guard let first = latest.first else { return nil }
        let failed = latest.filter(\.isUnfinished), updated = latest.filter { !$0.isUnfinished }
        let list = { (records: [Record]) in records.map { "\($0.pluginName) \($0.toVersion ?? "")" }
            .formatted(.list(type: .and, width: .narrow).locale(HostLocalization.locale)) }
        guard latest.count > 1 else {
            let failure = first.isUnfinished ? first.failure : first.failure.map { localized("Spinnet could not save settings: \($0)") }
            return Summary(title: first.isUnfinished ? localized("\(first.pluginName) was not updated") : localized("\(first.pluginName) updated"),
                           detail: failure ?? first.fromVersion.map { localized("\($0) to \(first.toVersion ?? "")") } ?? first.toVersion ?? "",
                           pluginID: first.pluginID, hasFailure: first.failure != nil)
        }
        guard !failed.isEmpty else {
            let unsaved = updated.filter { $0.failure != nil }
            return Summary(title: localized("\(updated.count) Plugins updated"),
                           detail: unsaved.isEmpty ? list(updated) : localized("Spinnet could not save settings for \(list(unsaved))"),
                           hasFailure: !unsaved.isEmpty)
        }
        return Summary(title: failed.count == 1 ? localized("\(failed[0].pluginName) was not updated") : localized("\(failed.count) Plugins were not updated"),
                       detail: updated.isEmpty ? list(failed) : localized("Updated: \(list(updated))"), hasFailure: true)
    }

    private func recordCheck(_ result: Result<PluginUpdateCheck, Error>, for installed: InstalledPlugin) {
        switch result {
        case .failure(let error):
            record(Record(pluginName: installed.name, fromVersion: installed.version, toVersion: nil,
                          date: now(), failure: localizedFailure(error), pluginID: installed.id))
        case .success(let check):
            for refusal in check.refusals.reversed() {
                record(Record(pluginName: installed.name, fromVersion: installed.version, toVersion: refusal.version,
                              date: now(), failure: refusal.localizedReason, pluginID: installed.id))
            }
        }
    }

    private func record(_ entry: Record) {
        // A refusal or failed check repeats at every daily check; keep one.
        if entry.failure != nil, history.contains(where: {
            $0.isAbout(entry.pluginID, name: entry.pluginName) && $0.fromVersion == entry.fromVersion
                && $0.toVersion == entry.toVersion && $0.failure == entry.failure
        }) { return }
        history = [entry] + history.prefix(Self.historyLimit - 1)
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: Self.historyKey)
        }
    }

    // MARK: - Checking every Plugin

    /// General's Check Now and the Library's Check All for Updates find
    /// available updates for the user to apply.
    func checkNow() {
        checkAll(automatic: false)
    }

    /// Called once at launch. Asks for nothing until a check is due, and
    /// then not before `launchDelay` has passed since launch.
    func startAutomaticChecks() {
        schedule.start()
    }

    /// Checks every Plugin that declares an Update Source and is not being
    /// checked already. Whatever happens, the next automatic check is
    /// scheduled.
    private func checkAll(automatic: Bool) {
        defer { schedule.reschedule() }
        guard !isCheckingAll, !automatic || checksAutomatically else { return }
        let plugins = installed().filter { $0.updateSource != nil && status(for: $0.id) != .checking }
        // Recorded with nothing to check too: it still counts as the day's check.
        schedule.recordCheck()
        guard !plugins.isEmpty, let checkPluginUpdates else { return }
        let installed = Dictionary(plugins.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Each Plugin shows it is being checked, so its own Check for Update
        // cannot start a second check of it meanwhile.
        var previous: [PluginID: Entry] = [:]
        for plugin in plugins {
            previous[plugin.id] = entry(for: plugin.id)
            entries[plugin.id] = Entry(installed: plugin, status: .checking)
        }
        let cancellation = HostFetchedSections.Cancellation()
        currentRun = (automatic, cancellation)
        isCheckingAll = true
        runInBackground(automatic ? .utility : .userInitiated) { [weak self] in
            let run = checkPluginUpdates(plugins.map(\.id), { cancellation.isCancelled })
            self?.deliver { self?.finish(run, installed: installed, previous: previous,
                                        automatic: automatic, cancellation: cancellation) }
        }
    }

    private func finish(_ run: PluginUpdateRun, installed: [PluginID: InstalledPlugin], previous: [PluginID: Entry],
                        automatic: Bool, cancellation: HostFetchedSections.Cancellation) {
        if automatic { appliedInRun = [] }
        defer {
            currentRun = nil
            isCheckingAll = false
            if automatic { finishApplicationBatch() }
        }
        var failures: [(name: String, message: String)] = []
        var checked: Set<PluginID> = []
        for (pluginID, result) in run.results {
            guard let plugin = installed[pluginID] else { continue }
            checked.insert(pluginID)
            recordCheck(result, for: plugin)
            if case .failure(let error) = result {
                failures.append((plugin.name, localizedFailure(error)))
                // A failed run does not take away an update already found.
                if let entry = previous[pluginID], entry.status == .available {
                    entries[pluginID] = entry
                    continue
                }
            }
            entries[pluginID] = Self.entry(for: result, installed: plugin)
            if automatic, checksAutomatically, !cancellation.isCancelled, !run.cancelled { apply(pluginID, agreed: false) }
        }
        // A Plugin the run did not get to, because it was stopped, shows
        // what it showed before.
        for pluginID in installed.keys where !checked.contains(pluginID) {
            entries[pluginID] = previous[pluginID]
        }
        if run.cancelled && run.stoppedBy == nil && failures.isEmpty { return }
        if let stoppedBy = run.stoppedBy {
            runFailure = localizedFailure(stoppedBy)
        } else if failures.count == 1 {
            runFailure = localized("\(failures[0].name) could not be checked: \(failures[0].message)")
        } else if failures.count > 1 {
            runFailure = localized("\(failures.count) Plugins could not be checked. The Library shows why.")
        } else {
            runFailure = nil
        }
    }
}
