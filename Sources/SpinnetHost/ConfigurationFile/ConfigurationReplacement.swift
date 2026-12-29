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
        /// The import failed and the earlier configuration is back.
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
    private var data: SavedDataFiles { SavedDataFiles(directory: dataDirectory) }
    private var incoming: SavedDataFiles { SavedDataFiles(directory: Self.incoming(in: dataDirectory)) }
    private var previous: SavedDataFiles {
        SavedDataFiles(directory: folder.appendingPathComponent("Previous", isDirectory: true)) // Not localized: a folder name
    }
    private var preferences: SavedPreferences { SavedPreferences(defaults: defaults) }

    private var state: State? {
        (try? Data(contentsOf: stateFile)).flatMap { try? ConfigurationFile.decoder.decode(State.self, from: $0) }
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
        if files.fileExists(atPath: previous.directory.path) { try files.removeItem(at: previous.directory) }
        try save(State(phase: .scheduled))
        preferences.tellMacOSLanguage(in: try incomingPreferences())
    }

    func scheduleUndo() throws {
        guard var state, state.phase == .done else { return }
        state.phase = .undoing
        try save(state)
        if let snapshot = state.preferences { preferences.tellMacOSLanguage(in: try SavedPreferences.values(inSnapshot: snapshot)) }
    }

    /// The relaunch was called off.
    func cancelScheduled() {
        guard var state else { return }
        switch state.phase {
        case .scheduled: try? files.removeItem(at: folder)
        case .undoing:
            state.phase = .done
            try? save(state)
        default: return
        }
        preferences.tellMacOSSavedLanguage()
    }

    /// Spinnet quits, so an import can no longer be undone.
    func discardUndo() {
        if state?.phase == .done { try? files.removeItem(at: folder) }
    }

    // MARK: At launch

    /// Only for a launch that no running Spinnet precedes, before it reads
    /// saved data.
    func applyAtLaunch() -> LaunchOutcome {
        guard files.fileExists(atPath: folder.path) else { return .nothing }
        guard let state else {
            // Without its state only what was set aside is certain.
            guard files.fileExists(atPath: previous.directory.path) else {
                try? files.removeItem(at: folder)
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
                    try? files.removeItem(at: folder)
                    preferences.tellMacOSSavedLanguage()
                    return .putBack
                }
                return finish(state, as: .putBack)
            }
        case .swapping, .launching: return finish(state, as: .putBack)
        case .undoing: return finish(state, as: .undone)
        case .putBack:
            try? files.removeItem(at: folder)
            return .putBack
        case .done:
            try? files.removeItem(at: folder)
            return .nothing
        }
    }

    func launchSucceeded() {
        guard var state, state.phase == .launching else { return }
        state.phase = .done
        try? save(state)
        try? files.removeItem(at: incoming.directory)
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
        do {
            try putBack(state)
            try files.removeItem(at: folder)
        } catch {
            HostLog.lifecycle.error("The earlier configuration could not be put back: \(error.localizedDescription, privacy: .private)")
        }
        return outcome
    }

    private func incomingPreferences() throws -> [String: Any] {
        guard incoming.exists(ConfigurationFile.Name.preferences) else { return [:] }
        return try SavedPreferences.values(fromFile: Data(contentsOf: incoming.url(ConfigurationFile.Name.preferences)))
    }

    private func swap() throws {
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
            let partial = previous.url("ClipboardHistory.partial") // Not localized: a folder name
            try files.copyItem(at: data.url(SavedDataFiles.clipboardHistory), to: partial)
            didStep()
            try files.moveItem(at: partial, to: previous.url(SavedDataFiles.clipboardHistory))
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
        if previous.exists(SavedDataFiles.clipboardHistory) {
            if data.exists(SavedDataFiles.clipboardHistory) { try files.removeItem(at: data.url(SavedDataFiles.clipboardHistory)) }
            didStep()
            try files.moveItem(at: previous.url(SavedDataFiles.clipboardHistory), to: data.url(SavedDataFiles.clipboardHistory))
        } else if state.preferences != nil, data.exists(SavedDataFiles.clipboardHistory) {
            try ClipboardHistoryStore.saveSettings(state.clipboard ?? .initial, at: data.clipboardHistoryFile)
        }
        didStep()
    }
}
