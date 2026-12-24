import Combine
import Foundation
import SpinnetCore

enum ClipboardRetention: String, CaseIterable, Equatable {
    case oneDay = "1 day"
    case oneWeek = "1 week"
    case oneMonth = "1 month"

    var days: Int {
        switch self {
        case .oneDay: return 1
        case .oneWeek: return 7
        case .oneMonth: return 30
        }
    }

    init(days: Int) { self = Self.allCases.first { $0.days == days } ?? .oneDay }
}

/// Drives Privacy's Clipboard History settings: the collection switch, how
/// long entries are kept, and the Apps nothing is collected from.
///
/// Every edit is submitted to the Clipboard History Store and only becomes
/// final when the Store reports what it actually committed. Until then
/// `isSaving` is true and the published values are the user's request, not
/// durable state. A later request supersedes an earlier one, so a stale
/// completion is discarded rather than overwriting newer input.
///
/// `onWillChange` runs before a submission and may throw to veto it; the Host
/// uses it to reset the collector's pasteboard baseline so a change of settings
/// cannot retroactively capture what was on the pasteboard beforehand.
final class ClipboardHistorySettingsModel: ObservableObject {
    @Published var collectionEnabled: Bool {
        didSet { submitCurrentSettings() }
    }
    @Published var retention: ClipboardRetention {
        didSet { submitCurrentSettings() }
    }

    @Published var error: String?
    /// Set while collection waits for the user's answer, the first time they
    /// turn it on.
    @Published private(set) var asksBeforeCollecting = false
    /// How many entries are kept, read when the page shows and after each change.
    @Published private(set) var entryCount = 0
    /// Offers Undo once history has been cleared.
    var undo: HostUndoPresenter?
    /// Set to a fresh value to move keyboard focus to Never collect from.
    @Published var exclusionsFocus: UUID?
    @Published private(set) var isSaving = false
    @Published private(set) var excludedApplications: [String]

    var onWillChange: (() throws -> Void)?
    var onChange: (() -> Void)?

    private enum Keys {
        static let collectionEnabled = "privacy.clipboard-collection-enabled"
        static let collectionAsked = "privacy.clipboard-collection-asked"
        static let retention = "privacy.clipboard-retention"
    }

    private let store: ClipboardHistoryStore?
    private let defaults: UserDefaults
    /// Suppresses resubmission while applying what the Store just reported.
    private var applyingCommittedSettings = false
    private var controlID = 0

    init(store: ClipboardHistoryStore?, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        excludedApplications = store?.excludedApplications ?? ClipboardHistoryStore.defaultExcludedApplications
        collectionEnabled = store.map(\.settings).map { $0.enabled && !$0.paused } ?? defaults.bool(forKey: Keys.collectionEnabled)
        if let store {
            retention = ClipboardRetention(days: store.settings.retentionDays)
            entryCount = store.copyCount
            // Whoever collects already, or did, has decided before.
            if store.settings.enabled || entryCount > 0 { defaults.set(true, forKey: Keys.collectionAsked) }
        } else {
            retention = defaults.string(forKey: Keys.retention).flatMap(ClipboardRetention.init)
                ?? ClipboardRetention(days: ClipboardHistoryBudgets.defaultRetentionDays)
        }
    }

    // MARK: Collection

    /// The switch. The first time it is turned on, one question comes first.
    func setCollecting(_ collects: Bool) {
        if collects, !collectionEnabled, !defaults.bool(forKey: Keys.collectionAsked) { asksBeforeCollecting = true }
        else if collects != collectionEnabled { collectionEnabled = collects }
    }

    func cancelCollecting() { asksBeforeCollecting = false }

    func confirmCollecting() {
        guard asksBeforeCollecting else { return }
        asksBeforeCollecting = false
        defaults.set(true, forKey: Keys.collectionAsked)
        collectionEnabled = true
    }

    func refreshEntryCount() {
        let count = store?.copyCount ?? 0
        if count != entryCount { entryCount = count }
    }

    // MARK: Exclusions

    func addExcludedApplication(bundleID: String) {
        setExcludedApplications(excludedApplications + [bundleID.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    func removeExcludedApplication(bundleID: String) {
        setExcludedApplications(excludedApplications.filter { $0 != bundleID })
    }

    // MARK: Whole-store operations

    /// Clears at once and offers Undo. The entries are set aside until then.
    func clear(completion: ((String?) -> Void)? = nil) {
        // The Store sets one clearing aside at a time.
        undo?.end()
        let count = store?.copyCount ?? 0
        submit(.clear) { [weak self] error in
            completion?(error)
            guard error == nil, count > 0, let self else { return }
            self.undo?.offer(count == 1 ? localized("Cleared 1 entry") : localized("Cleared \(count) entries"),
                             HostUndoSteps(undo: { [weak self] in self?.finishClearing(.restoreCleared) },
                                           discard: { [weak self] in self?.finishClearing(.discardCleared) }))
        }
    }

    /// Neither changes what is collected, so the collector is left alone.
    private func finishClearing(_ control: ClipboardHistoryControl) {
        store?.submitControl(control) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.refreshEntryCount()
                self?.onChange?()
            }
        }
    }

    func delete(copyIDs: Set<UUID>, completion: ((String?) -> Void)? = nil) {
        submit(.delete(copyIDs: copyIDs), completion: completion)
    }

    /// Saves edited text over a copy, or as a new copy in front of it.
    func saveText(_ text: String, editing copyID: UUID, asNew: Bool, completion: ((String?) -> Void)? = nil) {
        submit(asNew ? .addText(text, editedFrom: copyID) : .replaceText(copyID: copyID, text: text), completion: completion)
    }

    // MARK: Internals

    private func setExcludedApplications(_ bundleIDs: [String]) {
        excludedApplications = Array(Set(ClipboardHistoryStore.defaultExcludedApplications + bundleIDs)).sorted()
        submit(.excludeApplications(bundleIDs))
    }

    private func submitCurrentSettings() {
        guard !applyingCommittedSettings else { return }
        submit(.configure(enabled: collectionEnabled, paused: false, retentionDays: retention.days))
    }

    private func saveDefaults() {
        defaults.set(collectionEnabled, forKey: Keys.collectionEnabled)
        defaults.set(retention.rawValue, forKey: Keys.retention)
    }

    private func submit(_ control: ClipboardHistoryControl, completion: ((String?) -> Void)? = nil) {
        do { try onWillChange?() }
        catch {
            self.error = error.localizedDescription
            completion?(self.error)
            return
        }
        controlID += 1
        let requestID = controlID
        error = nil

        guard let store else {
            saveDefaults()
            onChange?()
            completion?(nil)
            return
        }

        isSaving = true
        store.submitControl(control) { [weak self] settings, error in
            DispatchQueue.main.async { [weak self] in
                defer { completion?(error?.localizedDescription) }
                guard let self, requestID == self.controlID else { return }
                self.applyingCommittedSettings = true
                self.collectionEnabled = settings.enabled && !settings.paused
                self.retention = ClipboardRetention(days: settings.retentionDays)
                self.excludedApplications = settings.excludedApplications
                self.applyingCommittedSettings = false
                self.isSaving = false
                self.error = error?.localizedDescription
                self.saveDefaults()
                self.refreshEntryCount()
                self.onChange?()
            }
        }
    }
}
