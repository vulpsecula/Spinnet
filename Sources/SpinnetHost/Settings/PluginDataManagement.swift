import Combine
import Foundation
import SpinnetCore

extension PluginInstallationSource {
    var localizedTitle: String {
        switch self {
        case .unknown: return localized("Source unknown")
        case .localFile: return localized("Local package")
        case .github(let source): return localized("GitHub: \(source.github)")
        }
    }
}

/// What Spinnet keeps for one Plugin besides its package and what the user
/// agreed to when they installed it.
struct PluginKeptData: Equatable {
    var hasSettings = false
    var credentialCount = 0
    /// Plugin Storage.
    var bytes = 0
    /// The hosts the user added to the websites it may contact.
    var addedHosts: [String] = []

    /// Whether removing the Plugin has nothing to ask about. The hosts the
    /// user added always go with it.
    var isEmpty: Bool { !hasSettings && credentialCount == 0 && bytes == 0 }
    /// Whether clearing would change nothing.
    var hasNothingToClear: Bool { isEmpty && addedHosts.isEmpty }

    private var keys: String? {
        switch credentialCount {
        case 0: return nil
        case 1: return localized("1 API key")
        default: return localized("\(credentialCount) API keys")
        }
    }
    private var size: String? { bytes == 0 ? nil : Self.size(bytes) }
    private var websites: String? {
        switch addedHosts.count {
        case 0: return nil
        case 1: return localized("1 added website")
        case let count: return localized("\(count) added websites")
        }
    }

    static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// "Settings, 1 API key, 48 KB".
    var summary: String {
        [hasSettings ? localized("Settings") : nil, keys, size].compactMap { $0 }.joined(separator: localized(", "))
    }

    /// The part of a Plugin Data row: "1 API key, 48 KB, 1 added website".
    /// Settings are named only when nothing else is kept.
    var amount: String {
        let parts = [keys, size, websites].compactMap { $0 }
        return parts.isEmpty ? (hasSettings ? localized("Settings") : "") : parts.joined(separator: localized(", "))
    }

    /// Said once the Plugin is installed again.
    var returned: String? {
        switch (hasSettings, credentialCount) {
        case (true, 0): return localized("Its settings are back")
        case (true, 1): return localized("Its settings and API key are back")
        case (true, _): return localized("Its settings and API keys are back")
        case (false, 1): return localized("Its API key is back")
        case (false, 2...): return localized("Its API keys are back")
        default: return bytes == 0 ? nil : localized("Its data is back")
        }
    }
}

/// One Plugin, installed, refused, or removed with its data kept.
struct PluginDataEntry: Identifiable, Equatable {
    enum Status: Equatable { case installed, refused, removed }
    let id: PluginID
    let name: String
    let status: Status
    let manifest: PluginManifest?
    /// The installed package, which icon pictures are read from.
    var packageRoot: URL? = nil
    var kept = PluginKeptData()
}

/// The Plugins Privacy & Permissions lists, what each keeps, and clearing it.
final class PluginDataManagementModel: ObservableObject {
    @Published private(set) var entries: [PluginDataEntry] = []

    /// Read in the background: credentials and stored files are measured.
    var keptData: (PluginID) -> PluginKeptData = { _ in PluginKeptData() }
    var retainedPluginData: () throws -> [RetainedPluginData] = { [] }
    /// Clears what is kept for a Plugin and returns how to take that back.
    var clearPluginData: ((PluginID) throws -> HostUndoSteps?)?
    /// Takes back a host the user added, and adds it again.
    var removeAddedHost: ((String, PluginManifest) throws -> Void)?
    var addHost: ((String, PluginManifest) throws -> Void)?
    var undo: HostUndoPresenter?
    var afterClear: () -> Void = {}
    var packageRoot: (PluginID) -> URL? = { _ in nil }
    var runInBackground: (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInitiated).async(execute: $0) }
    var deliver: (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }
    private let manifests: () -> [PluginManifest]
    private let refused: () -> [RefusedPlugin]
    private var generation = 0

    init(manifests: @escaping () -> [PluginManifest], refused: @escaping () -> [RefusedPlugin]) {
        self.manifests = manifests
        self.refused = refused
    }

    func refresh() {
        // What was measured before stands until the new measure is in.
        let known = Dictionary(entries.map { ($0.id, $0.kept) }, uniquingKeysWith: { first, _ in first })
        let installed = manifests().map { PluginDataEntry(id: $0.id, name: $0.name, status: .installed, manifest: $0,
                                                          packageRoot: packageRoot($0.id), kept: known[$0.id] ?? .init()) }
        let rejected = refused().map { PluginDataEntry(id: $0.id, name: $0.libraryName, status: .refused, manifest: nil,
                                                       kept: known[$0.id] ?? .init()) }
        let active = installed + rejected
        let activeIDs = Set(active.map(\.id))
        let (fetch, measure, deliver) = (retainedPluginData, keptData, self.deliver)
        generation += 1
        let currentGeneration = generation
        setEntries(active + entries.filter { $0.status == .removed && !activeIDs.contains($0.id) })
        runInBackground { [weak self] in
            let result = Result { try fetch() }
            let retained = (try? result.get())?.filter { !activeIDs.contains($0.id) }
                .map { PluginDataEntry(id: $0.id, name: $0.name, status: .removed, manifest: nil) }
            let measured = (active + (retained ?? [])).map { entry in
                var entry = entry
                entry.kept = measure(entry.id)
                return entry
            }
            deliver { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                if case .failure(let error) = result {
                    self.setEntries(measured + self.entries.filter { $0.status == .removed })
                    self.undo?.tell(localized("Plugin data could not be read"), detail: localizedFailure(error))
                } else {
                    self.setEntries(measured)
                }
            }
        }
    }

    /// Measures one Plugin again, for its own sheet.
    func measure(_ manifest: PluginManifest) {
        let (id, measure, deliver) = (manifest.id, keptData, self.deliver)
        let root = packageRoot(id)
        runInBackground { [weak self] in
            let kept = measure(id)
            deliver { [weak self] in
                guard let self else { return }
                var entry = self.entries.first { $0.id == id }
                    ?? PluginDataEntry(id: id, name: manifest.name, status: .installed, manifest: manifest, packageRoot: root)
                entry.kept = kept
                self.setEntries(self.entries.filter { $0.id != id } + [entry])
            }
        }
    }

    private func setEntries(_ values: [PluginDataEntry]) {
        let sorted = values.sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.id.rawValue < $1.id.rawValue : comparison == .orderedAscending
        }
        if sorted != entries { entries = sorted }
    }

    /// The Plugins that keep something.
    var kept: [PluginDataEntry] { entries.filter { !$0.kept.hasNothingToClear } }
    var keptBytes: Int { kept.reduce(0) { $0 + $1.kept.bytes } }

    /// Clears at once and offers Undo.
    func clear(_ id: PluginID) {
        guard let clearPluginData, let entry = entries.first(where: { $0.id == id }) else { return }
        defer { afterClearing() }
        do {
            guard let steps = try clearPluginData(id) else { return }
            let amount = entry.kept.amount
            let title = entry.status == .removed ? localized("\(entry.name) data deleted, \(amount)")
                : localized("\(entry.name) data cleared, \(amount)")
            undo?.offer(title, detail: entry.status == .installed && entry.kept.hasSettings ? localized("Its settings start over") : nil,
                        HostUndoSteps(undo: { [weak self] in
                            defer { self?.afterClearing() }
                            try steps.undo()
                        }, discard: steps.discard))
        } catch {
            undo?.tell(localized("\(entry.name) data was not cleared"), detail: localizedFailure(error))
        }
    }

    /// Takes back one host the user added, at once and with Undo.
    func removeHost(_ host: String, of id: PluginID) {
        guard let removeAddedHost, let entry = entries.first(where: { $0.id == id }), let manifest = entry.manifest else { return }
        defer { afterClearing() }
        do {
            try removeAddedHost(host, manifest)
            undo?.offer(localized("\(entry.name) can no longer contact \(host)"), detail: nil, HostUndoSteps(undo: { [weak self] in
                // It may have been updated since.
                guard let self, let manifest = manifests().first(where: { $0.id == id }) else { return }
                defer { afterClearing() }
                try addHost?(host, manifest)
            }, discard: {}))
        } catch {
            undo?.tell(localized("\(entry.name) can still contact \(host)"), detail: localizedFailure(error))
        }
    }

    private func afterClearing() {
        afterClear()
        refresh()
    }
}
