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

/// A lightweight row; detailed Capability controls are made only on demand.
struct PluginDataEntry: Identifiable, Equatable {
    enum Status: Equatable { case installed, refused, removed }
    let id: PluginID
    let name: String
    let status: Status
    let manifest: PluginManifest?
    /// The installed package, which icon pictures are read from.
    var packageRoot: URL? = nil
}

final class PluginDataManagementModel: ObservableObject {
    static let pageSize = 20
    @Published var search = "" { didSet { visibleCount = Self.pageSize } }
    private(set) var storageUsage: [PluginID: Int] = [:]
    var storedBytes: ((PluginID) -> Int)?
    @Published private(set) var entries: [PluginDataEntry] = []
    @Published private(set) var visibleCount = pageSize
    @Published private(set) var expanded: Set<PluginID> = []
    @Published private(set) var pendingClear: PluginDataEntry?
    @Published private(set) var isLoading = false
    @Published var failure: String?

    var retainedPluginData: () throws -> [RetainedPluginData] = { [] }
    var clearPluginData: ((PluginID) throws -> Void)?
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
        let installed = manifests().map { PluginDataEntry(id: $0.id, name: $0.name, status: .installed, manifest: $0,
                                                       packageRoot: packageRoot($0.id)) }
        let rejected = refused().map { PluginDataEntry(id: $0.id, name: $0.libraryName, status: .refused, manifest: $0.manifest) }
        let active = installed + rejected
        let activeIDs = Set(active.map(\.id))
        let fetch = retainedPluginData
        let storedBytes = self.storedBytes
        let deliver = self.deliver
        generation += 1
        let currentGeneration = generation
        isLoading = true
        if entries.isEmpty { setEntries(active) }
        runInBackground { [weak self] in
            let result = Result { try fetch() }
            let retained = (try? result.get()).map {
                $0.filter { !activeIDs.contains($0.id) }
                    .map { PluginDataEntry(id: $0.id, name: $0.name, status: .removed, manifest: nil) }
            }
            let usage = storedBytes.map { measure in
                Dictionary(uniqueKeysWithValues: Set((active + (retained ?? [])).map(\.id)).map { ($0, measure($0)) })
            } ?? [:]
            deliver { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.storageUsage = usage
                self.isLoading = false
                switch result {
                case .success:
                    self.setEntries(active + (retained ?? []))
                case .failure(let error):
                    self.setEntries(active + self.entries.filter { $0.status == .removed && !activeIDs.contains($0.id) })
                    self.failure = localizedFailure(error)
                }
            }
        }
    }

    private func setEntries(_ values: [PluginDataEntry]) {
        entries = values.sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.id.rawValue < $1.id.rawValue : comparison == .orderedAscending
        }
        expanded.formIntersection(Set(entries.map(\.id)))
    }

    var matching: [PluginDataEntry] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return entries }
        return entries.filter { $0.name.localizedCaseInsensitiveContains(term) || $0.id.rawValue.localizedCaseInsensitiveContains(term) }
    }
    var visible: [PluginDataEntry] { Array(matching.prefix(visibleCount)) }
    var canShowMore: Bool { matching.count > visibleCount }
    func showMore() { visibleCount += Self.pageSize }
    func toggleDetails(_ id: PluginID) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }
    func requestClear(_ entry: PluginDataEntry) { pendingClear = entry }
    func cancelClear() { pendingClear = nil }
    func confirmClear() {
        guard let entry = pendingClear, let clearPluginData else { return }
        pendingClear = nil
        do {
            try clearPluginData(entry.id)
            afterClear()
            refresh()
        } catch {
            afterClear()
            refresh()
            failure = localizedFailure(error)
        }
    }
}
