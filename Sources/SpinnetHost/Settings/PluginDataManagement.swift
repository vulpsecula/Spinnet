import Combine
import SpinnetCore
import SwiftUI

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
}

final class PluginDataManagementModel: ObservableObject {
    static let pageSize = 20
    @Published var search = "" { didSet { visibleCount = Self.pageSize } }
    @Published private(set) var entries: [PluginDataEntry] = []
    @Published private(set) var visibleCount = pageSize
    @Published private(set) var expanded: Set<PluginID> = []
    @Published private(set) var pendingClear: PluginDataEntry?
    @Published private(set) var isLoading = false
    @Published var failure: String?

    var retainedPluginData: () throws -> [RetainedPluginData] = { [] }
    var clearPluginData: ((PluginID) throws -> Void)?
    var afterClear: () -> Void = {}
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
        let installed = manifests().map { PluginDataEntry(id: $0.id, name: $0.name, status: .installed, manifest: $0) }
        let rejected = refused().map { PluginDataEntry(id: $0.id, name: $0.libraryName, status: .refused, manifest: $0.manifest) }
        let active = installed + rejected
        let activeIDs = Set(active.map(\.id))
        let fetch = retainedPluginData
        let deliver = self.deliver
        generation += 1
        let currentGeneration = generation
        isLoading = true
        setEntries(active)
        runInBackground { [weak self] in
            let result = Result { try fetch() }
            deliver { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.isLoading = false
                switch result {
                case .success(let data):
                    let retained = data.filter { !activeIDs.contains($0.id) }
                        .map { PluginDataEntry(id: $0.id, name: $0.name, status: .removed, manifest: nil) }
                    self.setEntries(active + retained)
                case .failure(let error):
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

struct PluginDataManagementView: View {
    @ObservedObject var model: PluginDataManagementModel
    @ObservedObject var privacy: PrivacyPermissionsModel

    /// The Plugins layer as its board draws it: a search field, then one
    /// row per Plugin that opens to its Capabilities, each granted or
    /// revoked in place, and its stored data.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Phosphor(.magnifyingGlass, size: 14).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                TextField(localized("Search Plugins"), text: $model.search)
                    .textFieldStyle(.plain)
                    .hostFont(size: 13)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.07)))
            .padding(.top, 14)
            .padding(.bottom, 6)
            if model.matching.isEmpty && model.isLoading {
                Text(localized("Loading Plugins…")).hostFont(size: 12).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .padding(.vertical, 12)
            } else if model.matching.isEmpty {
                Text(localized("No matching Plugins.")).hostFont(size: 12).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    .padding(.vertical, 12)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.visible.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { SettingsRowDivider() }
                        row(entry)
                    }
                }
                if model.canShowMore {
                    Button(localized("Show More Plugins"), action: model.showMore)
                        .buttonStyle(PanelPillButtonStyle(prominent: false))
                        .padding(.vertical, 8)
                }
            }
            SettingsRowDivider()
            Text(localized("Commands that need a denied Capability stay unavailable; their Menu Items are kept."))
                .hostFont(size: 11.5)
                .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .padding(.bottom, 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Plugin Access & Data"))
        .onAppear(perform: model.refresh)
        .alert(localized("Clear Plugin Data?"), isPresented: Binding(
            get: { model.pendingClear != nil }, set: { if !$0 { model.cancelClear() } }
        )) {
            Button(localized("Cancel"), role: .cancel, action: model.cancelClear)
            Button(localized("Clear Plugin Data"), role: .destructive, action: model.confirmClear)
        } message: {
            Text(localized("Clear settings, Plugin Storage, credentials, access decisions and view preferences for \(model.pendingClear?.name ?? "")? Its Menu Items and installed package remain."))
        }
        .alert(localized("Could Not Manage Plugin Data"), isPresented: Binding(
            get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }
        )) {
            Button(localized("OK"), role: .cancel) { model.failure = nil }
        } message: {
            Text(model.failure ?? "")
        }
    }

    private func row(_ entry: PluginDataEntry) -> some View {
        let isOpen = model.expanded.contains(entry.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(HostMotion.layout.animation) { model.toggleDetails(entry.id) }
            } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 8.3, style: .continuous)
                        .fill(SwiftUIHostStyle.Chrome.well(0.07))
                        .frame(width: 32, height: 32)
                        .overlay {
                            MenuItemIconImage(icon: icon(for: entry), side: 24)
                                .hostFont(size: 17)
                                .foregroundStyle(entry.status == .installed ? Color.accentColor : SwiftUIHostStyle.Chrome.secondary)
                        }
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(entry.name).hostFont(size: 13, weight: .semibold).foregroundStyle(SwiftUIHostStyle.Chrome.label)
                        Text(status(entry)).hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Phosphor(.caretRight, size: 12)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.name)
            .accessibilityValue(status(entry))
            .accessibilityHint(isOpen ? localized("Hide Access") : localized("Manage Access"))
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    if entry.status == .installed, let manifest = entry.manifest {
                        ForEach(manifest.capabilities, id: \.self) { capability in
                            capabilityRow(capability, manifest: manifest)
                        }
                    }
                    HStack(spacing: 8) {
                        Text(localized("Stored Data")).hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(localized("Clear Plugin Data…")) { model.requestClear(entry) }
                            .buttonStyle(.plain)
                            .hostFont(size: 12, weight: .semibold)
                            .foregroundStyle(SwiftUIHostStyle.Chrome.refused)
                            .accessibilityLabel(localized("Clear Plugin Data: \(entry.name)"))
                    }
                    .padding(.top, 10)
                    .overlay(alignment: .top) { SettingsRowDivider() }
                }
                .padding(.leading, 42)
                .padding(.bottom, 12)
                .transition(.opacity)
            }
        }
    }

    /// One Capability of an open Plugin row: its name, whether it is
    /// optional, the decision, and Grant or Revoke.
    private func capabilityRow(_ capability: PluginCapability, manifest: PluginManifest) -> some View {
        let decision = privacy.capabilityGrants(for: manifest).first { $0.capability == capability }?.decision ?? .notDetermined
        let granted = decision == .granted
        let optional = manifest.commands.contains { manifest.optionalCapabilities(forCommand: $0).contains(capability) }
        return HStack(spacing: 8) {
            (Text(capability.localizedTitle).fontWeight(.medium).foregroundColor(SwiftUIHostStyle.Chrome.label)
             + Text(optional ? " · " + localized("Optional") : "").foregroundColor(SwiftUIHostStyle.Chrome.tertiary))
                .hostFont(size: 12.5)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(decision == .notDetermined ? localized("Not reviewed") : decision.localizedTitle)
                .hostFont(size: 11.5)
                .foregroundStyle(granted ? SwiftUIHostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A) : SwiftUIHostStyle.Chrome.tertiary)
            Button(granted ? localized("Revoke") : localized("Grant")) {
                privacy.setCapabilityDecision(granted ? .denied : .granted, for: manifest.id,
                                              pluginVersion: manifest.version, capability: capability)
            }
            .buttonStyle(PanelPillButtonStyle(prominent: false, height: 22))
            .accessibilityLabel("\(granted ? localized("Revoke Access") : localized("Grant Access")): \(manifest.name), \(capability.localizedTitle)")
        }
        .padding(.vertical, 4)
        .frame(minHeight: 38)
        .overlay(alignment: .top) { SettingsRowDivider() }
    }

    private func icon(for entry: PluginDataEntry) -> MenuItemIcon {
        guard let manifest = entry.manifest, entry.status == .installed else { return .neutral }
        return MenuItemIcon.resolve(pluginIcon: manifest.icon, primaryAvailability: .available)
    }

    private func status(_ entry: PluginDataEntry) -> String {
        let count = entry.manifest?.capabilities.count ?? 0
        let capabilities = count == 1 ? localized("1 Capability") : localized("\(count) Capabilities")
        switch entry.status {
        case .installed: return count == 0 ? localized("Installed") : localized("Installed · \(capabilities)")
        case .refused: return localized("Refused Plugin · no access")
        case .removed: return localized("Removed · Data Kept")
        }
    }
}
