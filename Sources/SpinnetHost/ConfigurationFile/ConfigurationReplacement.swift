import Foundation
import SpinnetCore

/// Puts a staged configuration in place of the present one. A running Host
/// only schedules it: the next launch swaps the files before anything reads
/// them, so nothing the old process still saves can end up in the new data.
/// Whatever stops a swap or the launch after it, the next launch puts the
/// earlier configuration back.
struct ConfigurationReplacement {
    enum LaunchOutcome: Equatable {
        case nothing
        case imported
        case undone
        case putBack
    }

    private enum Phase: String, Codable {
        case scheduled
        case swapping
        /// Swapped; the launch that uses it has not finished yet.
        case launching
        case done
        case undoing
        case putBack
    }

    private struct State: Codable {
        var phase: Phase
        var importedAt: Date?
        /// Of `SavedDataFiles.replaced`, what there was before the swap.
        var present: [String] = []
        var preferences: Data?
        var clipboard: ClipboardHistorySettings?
    }

    let dataDirectory: URL
    let defaults: UserDefaults
    var now: () -> Date = Date.init
    /// Called after every step that changes something on disk.
    var didStep: () -> Void = {}

    private let files = FileManager.default

    init(dataDirectory: URL, defaults: UserDefaults) {
        self.dataDirectory = dataDirectory
        self.defaults = defaults
    }

    static func folder(in dataDirectory: URL) -> URL {
        dataDirectory.appendingPathComponent("Configuration Import", isDirectory: true) // Not localized: a folder name
    }

    static func incoming(in dataDirectory: URL) -> URL {
        folder(in: dataDirectory).appendingPathComponent("Incoming", isDirectory: true) // Not localized: a folder name
    }

    private var folder: URL { Self.folder(in: dataDirectory) }
    private var stateFile: URL { folder.appendingPathComponent("state.json") } // Not localized: a file name
    /// The state, renamed once the files and preferences are back.
    private var restoredFile: URL { folder.appendingPathComponent("restored.json") } // Not localized: a file name
    private var discarded: URL {
        dataDirectory.appendingPathComponent("Discarded Configuration Import", isDirectory: true) // Not localized: a folder name
    }
    private var data: SavedDataFiles { SavedDataFiles(directory: dataDirectory) }
    private var incoming: SavedDataFiles { SavedDataFiles(directory: Self.incoming(in: dataDirectory)) }
    private var previous: SavedDataFiles {
        SavedDataFiles(directory: folder.appendingPathComponent("Previous", isDirectory: true)) // Not localized: a folder name
    }
    private var partialClipboardHistory: URL { previous.url("ClipboardHistory.partial") } // Not localized: a folder name
    private var preferences: SavedPreferences { SavedPreferences(defaults: defaults) }

    private var state: State? { state(in: stateFile) }

    private func state(in file: URL) -> State? {
        (try? Data(contentsOf: file)).flatMap { try? ConfigurationFile.decoder.decode(State.self, from: $0) }
    }

    /// Renamed first: a folder deleted halfway could lose its state before
    /// what was set aside, and the next launch would put that back.
    private func discard() throws {
        if files.fileExists(atPath: discarded.path) { try files.removeItem(at: discarded) }
        guard files.fileExists(atPath: folder.path) else { return }
        try files.moveItem(at: folder, to: discarded)
        didStep()
        try? files.removeItem(at: discarded)
    }

    private func save(_ state: State) throws {
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try ConfigurationFile.encoder.encode(state).write(to: stateFile, options: .atomic)
        didStep()
    }

    // MARK: In a running Host

    var undoableImportDate: Date? {
        guard let state, state.phase == .done else { return nil }
        return state.importedAt
    }

    func schedule(_ staged: StagedConfiguration) throws {
        let values = try incomingPreferences()
        // Until this is saved, an earlier import can still be undone; `swap`
        // removes what that one set aside.
        try save(State(phase: .scheduled))
        preferences.tellMacOSLanguage(in: values)
    }

    func scheduleUndo() throws {
        guard var state, state.phase == .done else { return }
        let values = try state.preferences.map(SavedPreferences.values(inSnapshot:))
        state.phase = .undoing
        try save(state)
        if let values { preferences.tellMacOSLanguage(in: values) }
    }

    func cancelScheduled() {
        guard var state else { return }
        switch state.phase {
        case .scheduled: try? discard()
        case .undoing:
            state.phase = .done
            try? save(state)
        default: return
        }
        preferences.tellMacOSSavedLanguage()
    }

    /// Spinnet quits, so an import can no longer be undone.
    func discardUndo() {
        if state?.phase == .done { try? discard() }
    }

    // MARK: At launch

    /// Only for a launch that no running Spinnet precedes, before it reads
    /// saved data.
    func applyAtLaunch() -> LaunchOutcome {
        if files.fileExists(atPath: discarded.path) { try? files.removeItem(at: discarded) }
        guard files.fileExists(atPath: folder.path) else { return .nothing }
        guard let state else {
            if let restored = state(in: restoredFile) {
                complete { try putBackClipboardHistory(restored) }
                return .nothing
            }
            // Without its state only what was set aside is certain.
            guard files.fileExists(atPath: previous.directory.path) else {
                try? discard()
                return .nothing
            }
            return finish(State(phase: .swapping, present: SavedDataFiles.replaced), as: .putBack)
        }
        switch state.phase {
        case .scheduled:
            do {
                try swap()
                return .imported
            } catch {
                HostLog.lifecycle.error("The configuration could not be imported: \(error.localizedDescription, privacy: .private)")
                guard let state = self.state, state.phase == .swapping else {
                    try? discard()
                    preferences.tellMacOSSavedLanguage()
                    return .putBack
                }
                return finish(state, as: .putBack)
            }
        case .swapping, .launching: return finish(state, as: .putBack)
        case .undoing: return finish(state, as: .undone)
        case .putBack:
            try? discard()
            return .putBack
        case .done:
            try? discard()
            return .nothing
        }
    }

    func launchSucceeded() {
        guard var state, state.phase == .launching else { return }
        try? files.removeItem(at: incoming.directory)
        state.phase = .done
        // An import still marked as launching would be put back next time,
        // with everything changed until then. Better one without Undo.
        do { try save(state) } catch { try? discard() }
    }

    /// True when the earlier configuration is back and Spinnet should launch
    /// again.
    func launchFailed() -> Bool {
        guard var state, state.phase == .launching else { return false }
        do {
            try putBack(state)
            state.phase = .putBack
            try save(state)
            return true
        } catch { return false }
    }

    /// A failure keeps the folder: it holds the only copy, and the next
    /// launch tries again.
    private func finish(_ state: State, as outcome: LaunchOutcome) -> LaunchOutcome {
        complete { try putBack(state) }
        return outcome
    }

    private func complete(_ work: () throws -> Void) {
        do {
            try work()
            try discard()
        } catch {
            HostLog.lifecycle.error("The earlier configuration could not be put back: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func incomingPreferences() throws -> [String: Any] {
        guard incoming.exists(ConfigurationFile.Name.preferences) else { return [:] }
        return try SavedPreferences.values(fromFile: Data(contentsOf: incoming.url(ConfigurationFile.Name.preferences)))
    }

    private func swap() throws {
        guard files.fileExists(atPath: incoming.directory.path) else { throw CocoaError(.fileNoSuchFile) }
        if files.fileExists(atPath: previous.directory.path) { try files.removeItem(at: previous.directory) }
        let values = try incomingPreferences()
        let clipboard = incoming.exists(ConfigurationFile.Name.clipboardHistory)
            ? try ConfigurationFile.decoder.decode(ConfigurationFile.ClipboardPolicy.self,
                                                   from: Data(contentsOf: incoming.url(ConfigurationFile.Name.clipboardHistory))).settings
            : .initial
        var state = State(phase: .swapping, importedAt: now(), present: SavedDataFiles.replaced.filter(data.exists),
                          preferences: try preferences.snapshot(),
                          clipboard: try ClipboardHistoryStore.savedSettings(at: data.clipboardHistoryFile))
        try files.createDirectory(at: previous.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try save(state)
        if let earlier = state.clipboard, clipboard.retentionDays < earlier.retentionDays {
            // This launch expires entries that Undo has to bring back. The
            // name marks a complete copy.
            try files.copyItem(at: data.url(SavedDataFiles.clipboardHistory), to: partialClipboardHistory)
            didStep()
            try files.moveItem(at: partialClipboardHistory, to: previous.url(SavedDataFiles.clipboardHistory))
            didStep()
        }
        for name in SavedDataFiles.replaced {
            if data.exists(name) {
                try files.moveItem(at: data.url(name), to: previous.url(name))
                didStep()
            }
            if incoming.exists(name) {
                try files.moveItem(at: incoming.url(name), to: data.url(name))
                didStep()
            }
        }
        preferences.replaceTravelling(with: values)
        didStep()
        // The sheet showed that collecting starts, so it is not asked again.
        if clipboard.enabled { defaults.set(true, forKey: ClipboardHistorySettingsModel.Keys.collectionAsked) }
        try ClipboardHistoryStore.saveSettings(clipboard, at: data.clipboardHistoryFile)
        didStep()
        state.phase = .launching
        try save(state)
    }

    /// Can be repeated after it stopped anywhere: what is still set aside
    /// replaces the present one, what was never there is removed, and the
    /// rest was never moved or is back already.
    private func putBack(_ state: State) throws {
        // Not needed any more, and the disk may be full.
        for unused in [incoming.directory, partialClipboardHistory] { try? files.removeItem(at: unused) }
        for name in SavedDataFiles.replaced {
            let isSetAside = previous.exists(name)
            if data.exists(name), isSetAside || !state.present.contains(name) {
                try files.removeItem(at: data.url(name))
                didStep()
            }
            if isSetAside {
                try files.moveItem(at: previous.url(name), to: data.url(name))
                didStep()
            }
        }
        if let snapshot = state.preferences { try preferences.restore(snapshot) }
        didStep()
        // Spinnet runs even when the last part fails. Repeating the parts
        // above after that would undo what the user changed meanwhile.
        if files.fileExists(atPath: stateFile.path) {
            if files.fileExists(atPath: restoredFile.path) { try files.removeItem(at: restoredFile) }
            try files.moveItem(at: stateFile, to: restoredFile)
            didStep()
        }
        try putBackClipboardHistory(state)
    }

    private func putBackClipboardHistory(_ state: State) throws {
        if previous.exists(SavedDataFiles.clipboardHistory) {
            if data.exists(SavedDataFiles.clipboardHistory) { try files.removeItem(at: data.url(SavedDataFiles.clipboardHistory)) }
            didStep()
            try files.moveItem(at: previous.url(SavedDataFiles.clipboardHistory), to: data.url(SavedDataFiles.clipboardHistory))
        } else if state.preferences != nil, let present = try ClipboardHistoryStore.savedSettings(at: data.clipboardHistoryFile),
                  present != state.clipboard ?? .initial {
            try ClipboardHistoryStore.saveSettings(state.clipboard ?? .initial, at: data.clipboardHistoryFile)
        }
        didStep()
    }
}
