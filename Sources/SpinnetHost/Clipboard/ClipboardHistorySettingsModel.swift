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

/// An edit is only the user's request until the Store reports what it
/// committed; `isSaving` is true meanwhile, and the completion of a superseded
/// request is discarded. `onWillChange` runs before a submission and may throw
/// to veto it: the Host resets the collector's pasteboard baseline there, so a
/// change of settings cannot capture what was copied before it.
final class ClipboardHistorySettingsModel: ObservableObject {
    @Published var collectionEnabled: Bool {
        didSet { submitCurrentSettings() }
    }
    @Published var retention: ClipboardRetention {
        didSet { submitCurrentSettings() }
    }

    @Published var error: String?
    @Published private(set) var asksBeforeCollecting = false
    /// How many entries the question before clearing names, while it is asked.
    @Published private(set) var clearingCount: Int?
    @Published private(set) var entryCount = 0
    var undo: HostUndoPresenter?
    @Published var exclusionsFocus: UUID?
    @Published private(set) var isSaving = false
    @Published private(set) var excludedApplications: [String]

    var onWillChange: (() throws -> Void)?
    var onChange: (() -> Void)?

    enum Keys {
        static let collectionEnabled = "privacy.clipboard-collection-enabled"
        static let collectionAsked = "privacy.clipboard-collection-asked"
        static let retention = "privacy.clipboard-retention"
    }

    private let store: ClipboardHistoryStore?
    private let defaults: UserDefaults
    private var applyingCommittedSettings = false
    private var controlID = 0
    private var clearedOffer: HostUndoPresenter.Offer?

    init(store: ClipboardHistoryStore?, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        excludedApplications = store?.excludedApplications ?? ClipboardHistoryStore.defaultExcludedApplications
        collectionEnabled = store.map(\.settings).map { $0.enabled && !$0.paused } ?? defaults.bool(forKey: Keys.collectionEnabled)
        if let store {
            retention = ClipboardRetention(days: store.settings.retentionDays)
            entryCount = store.copyCount
            if store.settings.enabled || entryCount > 0 { defaults.set(true, forKey: Keys.collectionAsked) }
        } else {
            retention = defaults.string(forKey: Keys.retention).flatMap(ClipboardRetention.init)
                ?? ClipboardRetention(days: ClipboardHistoryBudgets.defaultRetentionDays)
        }
    }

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

    func addExcludedApplication(bundleID: String) {
        setExcludedApplications(excludedApplications + [bundleID.trimmingCharacters(in: .whitespacesAndNewlines)])
    }

    func removeExcludedApplication(bundleID: String) {
        setExcludedApplications(excludedApplications.filter { $0 != bundleID })
    }

    func askBeforeClearing() {
        guard clearingCount == nil else { return }
        refreshEntryCount()
        if entryCount > 0 { clearingCount = entryCount }
    }

    func cancelClearing() { clearingCount = nil }

    func confirmClearing() {
        guard clearingCount != nil else { return }
        clearingCount = nil
        clear()
    }

    func clear(completion: ((String?) -> Void)? = nil) {
        undo?.end()
        submit(.clear) { [weak self] error in
            completion?(error)
            guard error == nil, let self, let count = self.store?.clearedCopyCount, count > 0 else { return }
            self.offerUndo(count == 1 ? localized("Cleared 1 entry") : localized("Cleared \(count) entries"))
        }
    }

    private func offerUndo(_ title: String) {
        clearedOffer = undo?.offer(title, HostUndoSteps(
            undo: { [weak self] in self?.finishClearing(.restoreCleared) },
            discard: { [weak self] in self?.finishClearing(.discardCleared) }))
    }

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

    func setPinned(_ pinned: Bool, copyIDs: Set<UUID>, completion: @escaping (String?) -> Void) {
        // A pin must not reset the collector's baseline or discard a concurrent copy.
        guard let store else { completion(localized("Clipboard History is unavailable.")); return }
        if !pinned { undo?.end(clearedOffer) }
        store.submitControl(.setPinned(pinned, copyIDs: copyIDs, allowUndo: undo != nil)) { [weak self] _, error in
            let expired = pinned ? 0 : store.clearedCopyCount
            DispatchQueue.main.async {
                self?.refreshEntryCount()
                completion(error == nil ? nil : localized("Couldn’t update pinned items. Try again."))
                if error == nil, expired > 0 {
                    self?.offerUndo(expired == 1 ? localized("1 item expired after unpinning")
                                                 : localized("\(expired) items expired after unpinning"))
                }
            }
        }
    }

    func saveText(_ text: String, editing copyID: UUID, asNew: Bool, completion: ((String?) -> Void)? = nil) {
        submit(asNew ? .addText(text, editedFrom: copyID) : .replaceText(copyID: copyID, text: text), completion: completion)
    }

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
