import AppKit
import SpinnetWindowing
import Combine
import Foundation
import UniformTypeIdentifiers
import SpinnetCore

extension PluginManifest {
    /// The Capabilities it declares that `previous` did not declare, or
    /// declared with another scope.
    func newCapabilities(since previous: PluginManifest?) -> [PluginCapability] {
        capabilities.filter { previous?.capabilities.contains($0) != true || previous?.scope(for: $0) != scope(for: $0) }
    }
}

extension PluginInstallationReview {
    var unmetPrerequisites: [PluginPrerequisite] { prerequisites.filter { !$0.isSatisfied } }
    var needsConfirmation: Bool { !requestedAccess.isEmpty || !unmetPrerequisites.isEmpty }

    /// Recheck the package and access request at confirmation. Prerequisites
    /// reflect the environment and may be repaired while a review is open.
    func matchesAccessReview(_ other: Self) -> Bool {
        manifest == other.manifest && requestedAccess == other.requestedAccess
    }

    /// What this version asks for that `installed` did not, or not with the
    /// same reach.
    func newAccess(since installed: PluginManifest) -> [PluginCapability] {
        requestedAccess.filter(manifest.newCapabilities(since: installed).contains)
    }
}

/// A candidate package and its installation review.
struct PendingPluginInstallation: Identifiable, Equatable {
    let source: URL
    let review: PluginInstallationReview
    var installationSource: PluginInstallationSource = .localFile
    /// What this package updates, nil for a first install.
    var installed: PluginManifest?
    /// The access the user turned off before installing.
    var declined: Set<PluginCapability> = []

    /// The access the user left on.
    var allowed: Set<PluginCapability> { Set(review.requestedAccess).subtracting(declined) }

    var id: URL { source }

    func declining(_ access: Set<PluginCapability>) -> Self {
        var pending = self
        pending.declined = access
        return pending
    }
}

/// A Plugin the user asked to remove that keeps something, waiting for them
/// to say whether its data goes too.
struct PendingPluginRemoval: Equatable {
    let pluginID: PluginID
    let name: String
    var kept = PluginKeptData()
}

extension RefusedPlugin {
    /// What the Library calls it: its name, or its ID when its manifest
    /// could not be read.
    var libraryName: String { name ?? id.rawValue }

    var localizedReason: String { localizedRefusal(reason) }

    /// What VoiceOver reads for its Library row: the name, then why the Host
    /// refused it.
    var libraryAccessibilityLabel: String { localized("\(libraryName), refused: \(localizedReason)") }
}

/// Why an install failed, reported as an alert. One that succeeded is a toast.
struct PluginInstallationResult: Equatable {
    let title: String
    let message: String
}

/// An App in the Menu Editor's App switcher: one with App Overrides, or one
/// the user has just added to give some.
struct MenuEditorApp: Identifiable, Equatable {
    let bundleIdentifier: AppBundleIdentifier
    let name: String

    var id: String { bundleIdentifier.rawValue }
}

/// Drives the Menu Editor: which Menu Slot is selected, what each one presents,
/// and every edit that can be made to the Menu from Settings.
///
/// Slots are addressed by a stable identity rather than by index. A drag,
/// a deletion, or an undo renumbers the indices, so a pending operation that
/// held an index would silently retarget a different Slot; `slotIDs` keeps that
/// identity alongside the configuration's positional slots.
///
/// Edits go through HostConfigurationEditor, which owns the configuration
/// itself. This model owns what the editor does not: selection, the undo
/// history over composition changes, the confirmation state for a deletion or
/// a replacement, and the Library's setup sheet.
final class MenuEditorModel: ObservableObject {
    /// The Slot the next edit acts on. Setting it announces itself; the Menu
    /// moves it through `menuDidSelect(_:)`.
    var selectedMenuIndex: Int {
        get { selection }
        set {
            objectWillChange.send()
            selection = newValue
        }
    }
    private var selection = 0
    /// What the last edit did, in the row under the Library. It announces
    /// itself through `libraryFollowsSelection`: nothing else shows it.
    var placementMessage: String? {
        didSet { if placementMessage != oldValue { libraryFollowsSelection.send() } }
    }
    /// The message changed, or the pointer went from an empty Slot to a filled
    /// one or back: all of the page that follows a hover is the Library's
    /// message row, the cards' help and Add.
    let libraryFollowsSelection = PassthroughSubject<Void, Never>()
    @Published var editingMenuIndex: Int? {
        didSet { if editingMenuIndex == nil { reportPlacedMenuItem() } }
    }
    @Published private(set) var presetPendingReplacement: PendingPresetReplacement?
    @Published private(set) var pendingPresetSetup: PendingPresetSetup?
    @Published private(set) var refreshToken = 0
    @Published private(set) var menuSlots: [MenuSlotPresentation]
    @Published private(set) var pendingInstallation: PendingPluginInstallation?
    @Published var installationResult: PluginInstallationResult?
    var reviewPluginInstallation: ((URL) throws -> PluginInstallationReview)?
    var installPluginWithSource: ((URL, PluginInstallationSource) throws -> PluginManifest)?
    var installPlugin: ((URL) throws -> PluginManifest)?
    /// Applies a Plugin Update through the same install-and-replace path.
    var applyPluginUpdate: ((PluginUpdateOffer) throws -> PluginManifest)?
    var onPluginInstalled: ((PluginManifest, ((Error) -> Void)?) -> Void)?
    /// The version applied, the one it replaced, the new access the user
    /// turned on, and why it failed.
    var onPluginUpdate: ((PluginManifest, PluginManifest?, Set<PluginCapability>, Error?) -> Void)?
    var refreshPluginAccess: (() -> Void)?
    /// Records the access the user turned on, and off, in the sheet that
    /// installed or updated the Plugin.
    var decideRequestedAccess: ((PluginManifest, Set<PluginCapability>, Set<PluginCapability>) -> Void)?
    /// Removes a Plugin, keeping its data when the flag says so, and returns
    /// how to take that back.
    var removePlugin: ((PluginID, Bool) throws -> HostUndoSteps?)?
    /// What Spinnet keeps for a Plugin besides its package and access.
    var keptData: (PluginID) -> PluginKeptData = { _ in PluginKeptData() }
    /// Offers Undo for a removal and says what an install brought back.
    var undo: HostUndoPresenter?
    /// A Plugin's Preset is in a Slot and its Configuration Sheet, if it has
    /// one, is closed. The Actions are the ones the user kept.
    var onMenuItemPlaced: ((PluginID, [ActionConfiguration]) -> Void)?
    private var placedMenuItem: (pluginID: PluginID, slotID: UUID, app: AppBundleIdentifier?)?
    @Published private(set) var pluginPendingRemoval: PendingPluginRemoval?
    @Published private(set) var canUndoSlotEdit = false
    @Published private(set) var canRedoSlotEdit = false
    /// A Slot just removed by dragging it off the Menu, named with Undo
    /// under the stage until another edit, Undo or Redo.
    @Published private(set) var removalNotice: RemovalNotice?

    struct RemovalNotice: Identifiable, Equatable {
        let id = UUID()
        let message: String
    }
    /// The App whose App Overrides are being edited, or nil for the default
    /// Menu.
    @Published private(set) var editedApp: MenuEditorApp?
    /// Apps added in the switcher this session that have no overrides yet.
    private var addedApps: [MenuEditorApp] = []
    private let appName: (AppBundleIdentifier) -> String?
    /// Names already looked up, so listing the switcher does not ask
    /// Launch Services again on every evaluation.
    private var appNames: [AppBundleIdentifier: String] = [:]
    private let appURL: (AppBundleIdentifier) -> URL?
    /// Bundles already looked up, nil for an App not installed, so
    /// switching between Apps does not ask Launch Services again.
    private var appURLs: [AppBundleIdentifier: URL?] = [:]
    /// The edited Apps' icons, kept apart from the Menu's own so editing
    /// never evicts an icon the Menu's next opening would draw, and only a
    /// few of them, so they cost little once Settings closes.
    private let appIcons: CurrentAppIcons
    /// The edited App's icon for the Menu Editor's centre, nil for the
    /// default Menu and until it has been read.
    @Published private(set) var editedAppIcon: NSImage?

    var editorSlots: [EditorMenuSlot] {
        zip(slotIDs, menuSlots).map { EditorMenuSlot(id: $0.0, presentation: $0.1) }
    }

    private(set) var slotIDs: [UUID]
    @Published private(set) var slotPendingDeletion: UUID?

    var deletionTitle: String {
        guard let id = slotPendingDeletion, let index = slotIDs.firstIndex(of: id) else { return localized("Delete Slot?") }
        return localized("Delete Slot \(index + 1) — \(menuSlots[index].title)?")
    }

    /// Says what deleting the pending Slot removes, naming the Apps whose
    /// App Overrides of it go with it.
    var deletionMessage: String {
        let base = localized("This removes the whole Slot from the Menu. You can undo the deletion.")
        guard let id = slotPendingDeletion, let index = slotIDs.firstIndex(of: id),
              editor.configuration.menu.slots.indices.contains(index) else { return base }
        let names = editor.configuration.menu.slots[index].appOverrides.keys
            .map { app(for: $0).name }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !names.isEmpty else { return base }
        return HostLocalization.joiningSentences([
            base, localized("Its App Overrides for \(Self.listed(names)) are removed with it.")
        ])
    }
    private var undoHistory: [MenuHistoryEntry] = []
    private var redoHistory: [MenuHistoryEntry] = []

    let editor: HostConfigurationEditor
    var onConfigurationChanged: ((HostConfiguration) -> Void)?
    /// Sheet saves persist before publishing editor state or Undo history.
    var persistConfiguration: ((HostConfiguration) throws -> Void)?
    var onConfigurationSaved: ((HostConfiguration) -> Void)?

    /// Composition edits are refused unless the Menu Editor is the visible
    /// surface. A drag or a delete arriving from a stale view would otherwise
    /// mutate the Menu while the user is looking at another page.
    var acceptsEdits = true

    init(
        editor: HostConfigurationEditor,
        appName: @escaping (AppBundleIdentifier) -> String? = MenuEditorModel.installedAppName,
        appURL: @escaping (AppBundleIdentifier) -> URL? = MenuEditorModel.installedAppURL,
        appIcons: CurrentAppIcons = CurrentAppIcons(capacity: MenuEditorModel.editedAppIconCapacity)
    ) {
        self.editor = editor
        self.appName = appName
        self.appURL = appURL
        self.appIcons = appIcons
        slotIDs = editor.configuration.menu.slots.map { _ in UUID() }
        menuSlots = []
        menuSlots = makeMenuSlots()
    }

    private struct SlotHistoryEntry {
        enum Kind: Equatable {
            case addition
            case removal
        }

        let kind: Kind
        let slotID: UUID
        let slot: MenuSlotConfiguration
        let index: Int
    }

    private enum SlotHistoryDirection {
        case undo
        case redo
    }

    private struct CompositionHistoryEntry {
        let before: HostConfiguration
        let after: HostConfiguration
        let selectedIndexBefore: Int
        let selectedIndexAfter: Int
        /// The App whose App Overrides the edit changed, nil for the default
        /// Menu. Undo and redo show it again.
        var app: AppBundleIdentifier? = nil
        /// Set when the edit also added or removed Slots, whose identities
        /// have to follow the configuration.
        var slotIDsBefore: [UUID]? = nil
        var slotIDsAfter: [UUID]? = nil
    }

    private enum MenuHistoryEntry {
        case slot(SlotHistoryEntry)
        case composition(CompositionHistoryEntry)
        case reorder(before: [UUID], after: [UUID], source: Int, target: Int)
    }

    func choosePluginPackage() {
        let panel = HostDialogs.makeOpenPanel()
        panel.title = localized("Install Plugin from File")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        installPluginPackage(at: url)
    }

    var removalTitle: String {
        guard let plugin = pluginPendingRemoval else { return localized("Remove Plugin?") }
        return localized("Remove \(plugin.name)?")
    }

    /// Names the Slots whose Menu Items use the Plugin, in the default Menu
    /// and in App Overrides, since those stay and stop working.
    var removalConsequence: String? {
        guard let plugin = pluginPendingRemoval, let usage = slotUsage(of: plugin.pluginID) else { return nil }
        return usage.count == 1 ? localized("\(usage.slots) becomes unavailable") : localized("\(usage.slots) become unavailable")
    }

    /// The Slots that use the Plugin, "Slots 3 and 6" or "Slot 2 for
    /// Safari", and how many they are; nil when none does.
    private func slotUsage(of pluginID: PluginID) -> (slots: String, count: Int)? {
        let usage = slotNumbers(usingPlugin: pluginID)
        var parts: [String] = []
        switch usage.defaultSlots.count {
        case 0: break
        case 1: parts.append(localized("Slot \(usage.defaultSlots[0])"))
        default: parts.append(localized("Slots \(Self.listed(usage.defaultSlots))"))
        }
        parts += usage.overrideSlots
            .map { app, slots in (name: self.app(for: app).name, slots: slots) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map {
                $0.slots.count == 1
                    ? localized("Slot \(Self.listed($0.slots)) for \($0.name)")
                    : localized("Slots \(Self.listed($0.slots)) for \($0.name)")
            }
        guard !parts.isEmpty else { return nil }
        return (Self.listed(parts), usage.defaultSlots.count + usage.overrideSlots.values.map(\.count).reduce(0, +))
    }

    /// "Slots 3 and 6", as the Plugin's own sheet names where it is used; nil
    /// when no Slot does.
    func usedSlots(of pluginID: PluginID) -> String? { slotUsage(of: pluginID)?.slots }

    static func listed<T: CustomStringConvertible>(_ items: [T]) -> String {
        let names = items.map(\.description)
        guard names.count > 1 else { return names.first ?? "" }
        let head = names.dropLast().joined(separator: localized(", "))
        return localized("\(head) and \(names[names.count - 1])")
    }

    /// The Slot numbers whose default Menu Item, and whose App Override for
    /// each App, binds an Action of the Plugin.
    private func slotNumbers(
        usingPlugin pluginID: PluginID
    ) -> (defaultSlots: [Int], overrideSlots: [AppBundleIdentifier: [Int]]) {
        let configuration = editor.configuration
        let pluginActions = Set(configuration.actions.filter { $0.pluginID == pluginID }.map(\.id))
        func uses(_ item: MenuItemConfiguration?) -> Bool {
            item?.boundActionIDs.contains(where: pluginActions.contains) ?? false
        }
        var defaultSlots: [Int] = []
        var overrideSlots: [AppBundleIdentifier: [Int]] = [:]
        for (index, slot) in configuration.menu.slots.enumerated() {
            if uses(slot.item) { defaultSlots.append(index + 1) }
            for (app, override) in slot.appOverrides where uses(override.item) {
                overrideSlots[app, default: []].append(index + 1)
            }
        }
        return (defaultSlots, overrideSlots)
    }

    func requestPluginRemoval(_ preset: MenuItemPreset) {
        requestPluginRemoval(preset.pluginID, name: preset.name)
    }

    /// Removal of an installed Plugin known only by its identity, as in the
    /// Marketplace, whether it is in use or refused.
    func requestPluginRemoval(_ pluginID: PluginID) {
        let installed = editor.installedPlugins
        if let manifest = installed.manifest(pluginID) {
            requestPluginRemoval(pluginID, name: manifest.name)
        } else if let refused = installed.refusedPlugin(pluginID) {
            requestPluginRemoval(refused)
        }
    }

    /// A Refused Plugin is removed as any Plugin is: Plugin Removal.
    func requestPluginRemoval(_ refused: RefusedPlugin) {
        requestPluginRemoval(refused.id, name: refused.libraryName)
    }

    /// A Plugin that keeps nothing goes at once. Only one that does asks
    /// whether its data goes too.
    private func requestPluginRemoval(_ pluginID: PluginID, name: String) {
        let plugin = PendingPluginRemoval(pluginID: pluginID, name: name, kept: keptData(pluginID))
        if plugin.kept.isEmpty { remove(plugin, keepingData: false) } else { pluginPendingRemoval = plugin }
    }

    func cancelPluginRemoval() {
        pluginPendingRemoval = nil
    }

    func confirmPluginRemoval(keepingData: Bool) {
        guard let plugin = pluginPendingRemoval else { return }
        pluginPendingRemoval = nil
        remove(plugin, keepingData: keepingData)
    }

    private func remove(_ plugin: PendingPluginRemoval, keepingData: Bool) {
        guard let removePlugin else { return }
        // Removing can unregister the Plugin before a later cleanup fails.
        // The Slots show that state while the retained data stays retryable.
        defer { refreshAfterInstallation() }
        do {
            let steps = try removePlugin(plugin.pluginID, keepingData)
            let detail = slotUsage(of: plugin.pluginID).map {
                $0.count == 1 ? localized("\($0.slots) is unavailable") : localized("\($0.slots) are unavailable")
            }
            let title = localized("\(plugin.name) removed")
            guard let steps else {
                undo?.tell(title, detail: detail)
                return
            }
            undo?.offer(title, detail: detail, HostUndoSteps(undo: { [weak self] in
                defer { self?.refreshAfterInstallation() }
                try steps.undo()
            }, discard: steps.discard))
        } catch {
            undo?.tell(localized("\(plugin.name) was not removed"), detail: localizedFailure(error))
        }
    }

    /// The native picker and automated Settings workflow enter the same install
    /// intent. Show the review when there is new access or an unmet prerequisite.
    func installPluginPackage(at url: URL) {
        guard let reviewPluginInstallation else { return }
        let installed = editor.installedPlugins
        do {
            let review = try reviewPluginInstallation(url)
            try install(PendingPluginInstallation(source: url, review: review), presentReview: true)
        } catch {
            // A readable declaration identifies a local update even when the
            // package fails the Host's install checks.
            let manifestURL = url.appendingPathComponent("manifest.json")
            if let data = try? Data(contentsOf: manifestURL), let candidate = try? PluginManifestLoader.decode(data),
               installed.isInstalled(candidate.id) {
                let previous = installed.manifest(candidate.id) ?? installed.refusedPlugin(candidate.id)?.manifest
                if previous?.version != candidate.version, let onPluginUpdate {
                    // The update summary reports it.
                    onPluginUpdate(candidate, previous, [], error)
                    return
                }
            }
            reportInstallationFailure(error)
        }
    }

    /// Applies an accepted offer through the updater's validation and install
    /// path, keeping the Capability decisions prepared by the install store
    /// and granting the new access the user turned on.
    func installPluginUpdate(_ update: PluginUpdateOffer, allowing allowed: Set<PluginCapability> = []) {
        guard let applyPluginUpdate else { return }
        let installed = editor.installedPlugins
        let id = update.manifest.id
        let previous = installed.manifest(id) ?? installed.refusedPlugin(id)?.manifest
        performPluginUpdate(update.manifest, replacing: previous, allowing: allowed) { try applyPluginUpdate(update) }
    }

    private func performPluginUpdate(_ candidate: PluginManifest, replacing previous: PluginManifest?,
                                     allowing allowed: Set<PluginCapability>, install: () throws -> PluginManifest?) {
        do {
            guard let manifest = try install() else { return }
            var configurationFailure: Error?
            onPluginInstalled?(manifest, { configurationFailure = $0 })
            refreshPluginAccess?()
            // What the user left off stays undecided, so the Plugin sheet
            // still shows it as new.
            if !allowed.isEmpty { decideRequestedAccess?(manifest, allowed, []) }
            refreshAfterInstallation()
            onPluginUpdate?(manifest, previous, allowed, configurationFailure)
        } catch {
            onPluginUpdate?(candidate, previous, [], error)
        }
    }

    func confirmPendingInstallation(declining declined: Set<PluginCapability> = []) {
        guard let pending = pendingInstallation else { return }
        pendingInstallation = nil
        do {
            try install(pending.declining(declined))
        } catch {
            reportInstallationFailure(error)
        }
    }

    private func reportInstallationFailure(_ error: Error) {
        installationResult = PluginInstallationResult(title: localized("Plugin Not Installed"),
                                                      message: error.localizedDescription)
    }

    func cancelPendingInstallation() {
        pendingInstallation = nil
    }

    private func install(_ pending: PendingPluginInstallation, presentReview: Bool = false) throws {
        let installed = editor.installedPlugins
        let candidate = pending.review.manifest
        let previous = installed.manifest(candidate.id) ?? installed.refusedPlugin(candidate.id)?.manifest
        if installed.isInstalled(candidate.id), previous?.version != candidate.version {
            if presentReview, let previous, !pending.review.newAccess(since: previous).isEmpty {
                var pending = pending
                pending.installed = previous
                pendingInstallation = pending
                return
            }
            // Without the question, new access stays off.
            performPluginUpdate(candidate, replacing: previous, allowing: pending.installed == nil ? [] : pending.allowed) {
                try installPackage(pending)
            }
            return
        }
        if presentReview, pending.review.needsConfirmation {
            pendingInstallation = pending
            return
        }
        try installReviewed(pending, announcing: true)
    }

    /// Installs a reviewed package, grants the access the user left on and
    /// denies what they turned off. Nothing is placed into Slots. Returns nil when the Host cannot install. A
    /// Plugin that finds data kept from before always says so.
    @discardableResult
    func installReviewed(_ pending: PendingPluginInstallation, announcing: Bool = false) throws -> PluginManifest? {
        let id = pending.review.manifest.id
        let wasInstalled = editor.installedPlugins.isInstalled(id)
        let returned = wasInstalled ? nil : keptData(id).returned
        // A removal is final once its Plugin may be back.
        undo?.end()
        guard let manifest = try installPackage(pending) else { return nil }
        onPluginInstalled?(manifest, nil)
        decideRequestedAccess?(manifest, pending.allowed, pending.declined)
        refreshAfterInstallation()
        if announcing || returned != nil {
            undo?.tell(wasInstalled ? localized("\(manifest.name) installed again") : localized("\(manifest.name) installed"),
                       detail: returned)
        }
        return manifest
    }

    private func installPackage(_ pending: PendingPluginInstallation) throws -> PluginManifest? {
        if let installPluginWithSource {
            return try installPluginWithSource(pending.source, pending.installationSource)
        }
        return try installPlugin?(pending.source)
    }

    private func refreshAfterInstallation() {
        refreshMenuSlots()
        refreshToken += 1
    }

    private func makeMenuSlots() -> [MenuSlotPresentation] {
        let slots = MenuPresentationFactory.makeSlots(
            configuration: editor.configuration, app: editedAppID, plugins: editor.installedPlugins
        )
        guard let app = editedAppID else { return slots }
        return slots.enumerated().map { index, slot in
            var slot = slot
            slot.appOverride = editor.isOverridden(slotAt: index, for: app) ? .overridden : .inherited
            return slot
        }
    }

    /// Refreshes availability-sensitive Menu Slot presentation without tying
    /// it to every Appearance sample from the size Slider.
    func refreshMenuSlots() {
        // Every App activation asks for this; the same Slots again would
        // redraw the whole Menu page for nothing.
        let slots = makeMenuSlots()
        if slots != menuSlots { menuSlots = slots }
    }

    /// The Library's Plugin Tag filters: All, then each vocabulary tag an
    /// installed Plugin declares, in vocabulary order. A Plugin declaring
    /// none is listed under All only. All is always offered.
    var libraryFilters: [LibraryFilter] {
        let present = Set(editor.installedPlugins.menuItemPresets.flatMap(\.tags))
        return [.all] + PluginTag.allCases.filter(present.contains).map(LibraryFilter.tag)
    }

    /// `filter` when the Library offers it, else All, so a filter whose
    /// last Plugin was removed shows every Preset rather than none.
    func effectiveLibraryFilter(_ filter: LibraryFilter) -> LibraryFilter {
        libraryFilters.contains(filter) ? filter : .all
    }

    /// The Presets the Library lists under `filter`, matched by Preset name
    /// or Command title. Refused Plugins are listed apart and never filtered
    /// by tag (`libraryRefusedPlugins(matching:)`).
    func libraryPresets(matching query: String, filter: LibraryFilter = .all) -> [MenuItemPreset] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = effectiveLibraryFilter(filter)
        return editor.installedPlugins.menuItemPresets.filter { preset in
            filter.includes(preset)
        }.filter { preset in
            trimmedQuery.isEmpty
                || preset.name.localizedCaseInsensitiveContains(trimmedQuery)
                || preset.commands.contains {
                    $0.title.localizedCaseInsensitiveContains(trimmedQuery)
                }
        }
    }


    /// The Refused Plugins the Library lists below its Presets, matched by
    /// name or ID. None can be added to a Menu.
    func libraryRefusedPlugins(matching query: String) -> [RefusedPlugin] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return editor.installedPlugins.refusedPlugins.filter { plugin in
            trimmedQuery.isEmpty
                || plugin.libraryName.localizedCaseInsensitiveContains(trimmedQuery)
                || plugin.id.rawValue.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    func configurationDidChange(_ configuration: HostConfiguration, alreadyPersisted: Bool = false) {
        selectedMenuIndex = min(selectedMenuIndex, max(configuration.menu.slots.count - 1, 0))
        refreshMenuSlots()
        refreshToken += 1
        if alreadyPersisted, let onConfigurationSaved { onConfigurationSaved(configuration) }
        else { onConfigurationChanged?(configuration) }
    }

    func selectMenuItem(at index: Int) {
        guard editor.configuration.menu.slots.indices.contains(index) else { return }
        selectedMenuIndex = index
        placementMessage = nil
    }

    /// The Menu selected the Slot under the pointer and shows it already, so
    /// this announces only what the Library shows of it. A hover that updated
    /// the page cost the Menu its next frames (user report, 2026-12-23).
    func menuDidSelect(_ index: Int) {
        guard editor.configuration.menu.slots.indices.contains(index) else { return }
        placementMessage = nil
        guard index != selection else { return }
        let wasEmpty = selectedSlotIsEmpty
        selection = index
        if selectedSlotIsEmpty != wasEmpty { libraryFollowsSelection.send() }
    }

    private var selectedSlotIsEmpty: Bool {
        editedSlots.indices.contains(selection) && editedSlots[selection].item == nil
    }

    func requestEdit(at index: Int) {
        guard editedSlots.indices.contains(index),
              editedSlots[index].item != nil else { return }
        selectedMenuIndex = index
        editingMenuIndex = index
    }

    func addEmptySlot() {
        guard requireDefaultMenuForArrangement() else { return }
        let index = editor.configuration.menu.slots.endIndex
        let slotID = UUID()
        if insertSlot(.empty, at: index, slotID: slotID) {
            record(.slot(SlotHistoryEntry(
                kind: .addition,
                slotID: slotID,
                slot: .empty,
                index: index
            )))
        }
    }

    func undoSlotEdit() {
        removalNotice = nil
        guard let entry = undoHistory.popLast(), apply(entry, direction: .undo) else {
            refreshUndoState()
            return
        }
        showApp(of: entry)
        redoHistory.append(entry)
        refreshUndoState()
    }

    func redoSlotEdit() {
        removalNotice = nil
        guard let entry = redoHistory.popLast(), apply(entry, direction: .redo) else {
            refreshUndoState()
            return
        }
        showApp(of: entry)
        undoHistory.append(entry)
        refreshUndoState()
    }

    @discardableResult
    private func insertSlot(
        _ slot: MenuSlotConfiguration,
        at index: Int,
        slotID: UUID
    ) -> Bool {
        do {
            try editor.insertSlot(slot, at: index)
            slotIDs.insert(slotID, at: index)
            selectedMenuIndex = index
            placementMessage = slot.item == nil
                ? localized("Empty Slot \(index + 1) added. Drag a Menu Item Preset onto it.")
                : localized("Slot \(index + 1) restored.")
            configurationDidChange(editor.configuration)
            return true
        } catch {
            placementMessage = error.localizedDescription
            return false
        }
    }

    var deleteSlotLabel: String { localized("Delete selected Slot") }

    /// Every UI deletion first captures an identity, never a mutable index.
    @discardableResult
    func requestSlotDeletion(at index: Int) -> Bool {
        guard acceptsEdits, editingMenuIndex == nil,
              slotIDs.indices.contains(index) else { return false }
        guard requireDefaultMenuForArrangement() else { return false }
        guard slotIDs.count > 1 else {
            placementMessage = localized("A Menu must contain at least one Slot.")
            return false
        }
        slotPendingDeletion = slotIDs[index]
        return true
    }

    func requestSelectedSlotDeletion() {
        _ = requestSlotDeletion(at: selectedMenuIndex)
    }

    func cancelSlotDeletion() {
        slotPendingDeletion = nil
    }

    func confirmSlotDeletion() {
        guard let id = slotPendingDeletion else { return }
        slotPendingDeletion = nil
        guard let index = slotIDs.firstIndex(of: id) else { return }
        _ = removeSlot(at: index, recordHistory: true)
    }

    /// Removes a Slot dragged off the Menu at once, as the drag design
    /// does: no question first, a notice with Undo after.
    @discardableResult
    func removeSlotNow(at index: Int) -> Bool {
        guard acceptsEdits, editingMenuIndex == nil, slotIDs.indices.contains(index),
              requireDefaultMenuForArrangement() else { return false }
        guard slotIDs.count > 1 else {
            placementMessage = localized("A Menu must contain at least one Slot.")
            return false
        }
        let title = menuSlots[index].isEmpty ? nil : menuSlots[index].title
        guard removeSlot(at: index, recordHistory: true) else { return false }
        removalNotice = RemovalNotice(message: title.map { localized("Removed Slot \(index + 1) · \($0)") }
                                      ?? localized("Removed Slot \(index + 1)"))
        return true
    }

    func dismissRemovalNotice() {
        removalNotice = nil
    }

    /// A Library Preset's name and icon, for showing it on the Menu while
    /// it is dragged there.
    func presetPreview(pluginID: String) -> (title: String, icon: MenuItemIcon)? {
        guard let preset = editor.installedPlugins.menuItemPreset(PluginID(pluginID)) else { return nil }
        return (preset.name, MenuItemIcon(preset: preset))
    }

    func requestSlotDeletion(id: UUID) -> Bool {
        guard let index = slotIDs.firstIndex(of: id) else { return false }
        return requestSlotDeletion(at: index)
    }

    func moveSlot(id: UUID, to target: Int) -> Bool {
        guard let source = slotIDs.firstIndex(of: id) else { return false }
        return moveSlot(from: source, to: target)
    }

    @discardableResult
    private func removeSlot(at index: Int, recordHistory: Bool) -> Bool {
        guard editor.configuration.menu.slots.indices.contains(index) else { return false }
        let removedSlot = editor.configuration.menu.slots[index]
        let removedSlotID = slotIDs[index]
        do {
            try editor.removeSlot(at: index)
            slotIDs.remove(at: index)
            selectedMenuIndex = min(index, editor.configuration.menu.slots.count - 1)
            placementMessage = localized("Slot \(index + 1) removed.")
            configurationDidChange(editor.configuration)
            if recordHistory {
                record(.slot(SlotHistoryEntry(
                    kind: .removal,
                    slotID: removedSlotID,
                    slot: removedSlot,
                    index: index
                )))
            }
            return true
        } catch {
            placementMessage = error.localizedDescription
            return false
        }
    }

    private func refreshUndoState() {
        canUndoSlotEdit = !undoHistory.isEmpty
        canRedoSlotEdit = !redoHistory.isEmpty
    }

    private func record(_ entry: MenuHistoryEntry) {
        removalNotice = nil
        undoHistory.append(entry)
        redoHistory.removeAll()
        refreshUndoState()
    }

    private func apply(
        _ entry: MenuHistoryEntry,
        direction: SlotHistoryDirection
    ) -> Bool {
        switch entry {
        case .reorder(let before, let after, let source, let target):
            do {
                let restoredIDs = direction == .undo ? before : after
                let order = restoredIDs.compactMap { slotIDs.firstIndex(of: $0) }
                try editor.reorderSlots(order: order)
                slotIDs = restoredIDs
                selectedMenuIndex = direction == .undo ? source : target
                configurationDidChange(editor.configuration)
                return true
            } catch {
                placementMessage = error.localizedDescription
                return false
            }
        case .slot(let entry):
            return applySlot(entry, direction: direction)
        case .composition(let entry):
            let configuration = direction == .undo ? entry.before : entry.after
            editor.restore(configuration)
            if let ids = direction == .undo ? entry.slotIDsBefore : entry.slotIDsAfter { slotIDs = ids }
            selectedMenuIndex = direction == .undo
                ? entry.selectedIndexBefore
                : entry.selectedIndexAfter
            placementMessage = direction == .undo ? localized("Menu edit undone.") : localized("Menu edit redone.")
            configurationDidChange(configuration)
            return true
        }
    }

    private func applySlot(
        _ entry: SlotHistoryEntry,
        direction: SlotHistoryDirection
    ) -> Bool {
        switch (entry.kind, direction) {
        case (.addition, .undo):
            guard let index = slotIDs.firstIndex(of: entry.slotID),
                  editor.configuration.menu.slots[index].item == entry.slot.item else { return false }
            return removeSlot(at: index, recordHistory: false)
        case (.removal, .undo), (.addition, .redo):
            let index = min(entry.index, editor.configuration.menu.slots.endIndex)
            return insertSlot(
                entry.slot,
                at: index,
                slotID: entry.slotID
            )
        case (.removal, .redo):
            guard let index = slotIDs.firstIndex(of: entry.slotID) else { return false }
            return removeSlot(at: index, recordHistory: false)
        }
    }

    func placePreset(pluginID: String, at index: Int) -> Bool {
        let pluginID = PluginID(pluginID)
        let slots = editedSlots
        guard slots.indices.contains(index) else { return false }
        selectedMenuIndex = index
        guard slots[index].item == nil else {
            presetPendingReplacement = PendingPresetReplacement(
                pluginID: pluginID,
                slotIndex: index
            )
            placementMessage = localized("Replace the Menu Item in Slot \(index + 1)?")
            return false
        }
        guard let preset = editor.installedPlugins.menuItemPreset(pluginID) else {
            placementMessage = localized("The selected Preset is unavailable.")
            return false
        }
        guard preset.isAvailable else {
            placementMessage = preset.unavailableReason?.localizedDescription ?? localized("The selected Preset is unavailable.")
            return false
        }
        if preset.readiness == .setupRequired {
            pendingPresetSetup = PendingPresetSetup(
                pluginID: pluginID,
                slotIndex: index,
                replacing: false
            )
            editingMenuIndex = index
            placementMessage = nil
            return false
        }
        return applyPreset(pluginID: pluginID, at: index, replacing: false)
    }

    /// Places each Plugin's Menu Item Preset, in order, into the next empty
    /// Slot of the default Menu: the Welcome Guide's Starter Menu. Only an
    /// installed, available Ready-to-Use Preset is placed, so no Configuration
    /// Sheet opens; one undo takes them all back. Returns how many it placed.
    @discardableResult
    func fillEmptySlots(withPresetsOf pluginIDs: [PluginID]) -> Int {
        switchEditedApp(to: nil)
        let before = editor.configuration
        let selectedIndexBefore = selectedMenuIndex
        var placed: [Int] = []
        for pluginID in pluginIDs {
            guard let preset = editor.installedPlugins.menuItemPreset(pluginID),
                  preset.isAvailable, preset.readiness == .readyToUse,
                  let index = editor.configuration.menu.slots.firstIndex(where: { $0.item == nil }) else { continue }
            do {
                _ = try editor.placePreset(pluginID: pluginID, inSlotAt: index)
                placed.append(index)
            } catch {
                continue
            }
        }
        guard let first = placed.first else { return 0 }
        selectedMenuIndex = first
        placementMessage = nil
        configurationDidChange(editor.configuration)
        recordComposition(before: before, selectedIndexBefore: selectedIndexBefore)
        return placed.count
    }

    /// Adds a new Slot at `index` holding the Preset: what dropping a Preset
    /// from the Library onto an occupied Slot does. One undo takes it back.
    @discardableResult
    func insertPreset(pluginID: String, at index: Int) -> Bool {
        let pluginID = PluginID(pluginID)
        guard requireDefaultMenuForArrangement() else { return false }
        guard (0...editor.configuration.menu.slots.count).contains(index) else { return false }
        guard let preset = editor.installedPlugins.menuItemPreset(pluginID) else {
            placementMessage = localized("The selected Preset is unavailable.")
            return false
        }
        guard preset.isAvailable else {
            placementMessage = preset.unavailableReason?.localizedDescription ?? localized("The selected Preset is unavailable.")
            return false
        }
        let insertion = PendingSlotInsertion(
            configurationBefore: editor.configuration,
            slotIDsBefore: slotIDs,
            selectedIndexBefore: selectedMenuIndex
        )
        do {
            try editor.insertSlot(.empty, at: index)
            slotIDs.insert(UUID(), at: index)
            selectedMenuIndex = index
            if preset.readiness == .setupRequired {
                pendingPresetSetup = PendingPresetSetup(
                    pluginID: pluginID, slotIndex: index, replacing: false, insertion: insertion
                )
                editingMenuIndex = index
                placementMessage = nil
                configurationDidChange(editor.configuration)
                return false
            }
            _ = try editor.placePreset(pluginID: pluginID, inSlotAt: index, replacing: false)
        } catch {
            editor.restore(insertion.configurationBefore)
            slotIDs = insertion.slotIDsBefore
            selectedMenuIndex = insertion.selectedIndexBefore
            placementMessage = error.localizedDescription
            return false
        }
        placementMessage = localized("Menu Item added in a new Slot \(index + 1).")
        configurationDidChange(editor.configuration)
        record(.composition(CompositionHistoryEntry(
            before: insertion.configurationBefore,
            after: editor.configuration,
            selectedIndexBefore: insertion.selectedIndexBefore,
            selectedIndexAfter: index,
            slotIDsBefore: insertion.slotIDsBefore,
            slotIDsAfter: slotIDs
        )))
        if preset.isConfigurable { editingMenuIndex = index }
        menuItemPlaced(pluginID, at: index)
        return true
    }

    func confirmPresetReplacement() {
        guard let pending = presetPendingReplacement else { return }
        presetPendingReplacement = nil
        guard let preset = editor.installedPlugins.menuItemPreset(pending.pluginID) else {
            placementMessage = localized("The selected Preset is unavailable.")
            return
        }
        if preset.readiness == .setupRequired {
            pendingPresetSetup = PendingPresetSetup(
                pluginID: pending.pluginID,
                slotIndex: pending.slotIndex,
                replacing: true
            )
            editingMenuIndex = pending.slotIndex
            return
        }
        _ = applyPreset(pluginID: pending.pluginID, at: pending.slotIndex, replacing: true)
    }

    private func menuItemPlaced(_ pluginID: PluginID, at index: Int) {
        guard slotIDs.indices.contains(index) else { return }
        placedMenuItem = (pluginID, slotIDs[index], editedAppID)
        if editingMenuIndex == nil { reportPlacedMenuItem() }
    }

    private func reportPlacedMenuItem() {
        guard let placed = placedMenuItem else { return }
        placedMenuItem = nil
        guard placed.app == editedAppID, let index = slotIDs.firstIndex(of: placed.slotID),
              editedSlots.indices.contains(index), let item = editedSlots[index].item else { return }
        let ids = Set([item.primaryActionID] + item.alternateActionIDs)
        onMenuItemPlaced?(placed.pluginID, editor.configuration.actions.filter {
            ids.contains($0.id) && $0.pluginID == placed.pluginID
        })
    }

    /// What confirming the pending replacement changes. For an App's
    /// inherited Slot only that App's Menu Item is replaced.
    var replacementMessage: String {
        if let app = editedApp, let pending = presetPendingReplacement,
           !editor.isOverridden(slotAt: pending.slotIndex, for: app.bundleIdentifier) {
            return localized("Only \(app.name)'s Menu Item in this Slot is replaced. The default Menu stays unchanged.")
        }
        return localized("The current Menu Item and its Actions will be replaced by the selected Preset.")
    }

    func cancelPresetReplacement() {
        presetPendingReplacement = nil
    }

    func cancelPresetSetup() {
        let insertion = pendingPresetSetup?.insertion
        pendingPresetSetup = nil
        editingMenuIndex = nil
        // A Slot added for the drop goes with the cancelled setup.
        if let insertion {
            editor.restore(insertion.configurationBefore)
            slotIDs = insertion.slotIDsBefore
            selectedMenuIndex = insertion.selectedIndexBefore
            configurationDidChange(editor.configuration)
        }
    }

    func savePresetSetup(_ configuration: HostConfiguration, for setup: PendingPresetSetup) {
        let before = setup.insertion?.configurationBefore ?? editor.configuration
        let selectedIndexBefore = setup.insertion?.selectedIndexBefore ?? selectedMenuIndex
        editor.restore(configuration)
        pendingPresetSetup = nil
        editingMenuIndex = nil
        selectedMenuIndex = setup.slotIndex
        placementMessage = setup.replacing
            ? localized("Menu Item in Slot \(setup.slotIndex + 1) replaced.")
            : localized("Menu Item added to Slot \(setup.slotIndex + 1).")
        configurationDidChange(configuration, alreadyPersisted: true)
        record(.composition(CompositionHistoryEntry(
            before: before,
            after: editor.configuration,
            selectedIndexBefore: selectedIndexBefore,
            selectedIndexAfter: selectedMenuIndex,
            app: editedAppID,
            slotIDsBefore: setup.insertion?.slotIDsBefore,
            slotIDsAfter: setup.insertion == nil ? nil : slotIDs
        )))
        menuItemPlaced(setup.pluginID, at: setup.slotIndex)
    }

    func saveMenuItemConfiguration(_ configuration: HostConfiguration) {
        let before = editor.configuration
        let selectedIndexBefore = selectedMenuIndex
        guard configuration != before else {
            editingMenuIndex = nil
            // A credential-only save can restore availability without changing
            // an Action's reference. Publish it without inventing an Undo edit.
            configurationDidChange(configuration, alreadyPersisted: true)
            return
        }
        editor.restore(configuration)
        editingMenuIndex = nil
        placementMessage = localized("Menu Item in Slot \(selectedMenuIndex + 1) updated.")
        configurationDidChange(configuration, alreadyPersisted: true)
        recordComposition(before: before, selectedIndexBefore: selectedIndexBefore)
    }

    @discardableResult
    func moveSlot(from sourceIndex: Int, to targetIndex: Int) -> Bool {
        guard slotIDs.indices.contains(sourceIndex), slotIDs.indices.contains(targetIndex) else { return false }
        let plan = CircularSlotReorder(count: slotIDs.count, source: sourceIndex, target: targetIndex)
        return reorderSlots(ids: plan.order.map { slotIDs[$0] }, selectedID: slotIDs[sourceIndex])
    }

    func reorderSlots(ids: [UUID], selectedID: UUID? = nil) -> Bool {
        guard acceptsEdits, editingMenuIndex == nil else { return false }
        guard ids == slotIDs || requireDefaultMenuForArrangement() else { return false }
        guard ids.count == slotIDs.count, Set(ids) == Set(slotIDs) else { return false }
        if let selectedID, !slotIDs.contains(selectedID) { return false }
        let previousIDs = slotIDs
        let sourceIndex = selectedID.flatMap { slotIDs.firstIndex(of: $0) } ?? selectedMenuIndex
        guard slotIDs.indices.contains(sourceIndex) else { return false }
        let targetIndex = ids.firstIndex(of: slotIDs[sourceIndex]) ?? sourceIndex
        do {
            guard ids != slotIDs else { return true }
            try editor.reorderSlots(order: ids.compactMap { slotIDs.firstIndex(of: $0) })
            slotIDs = ids
            selectedMenuIndex = targetIndex
            placementMessage = localized("Slot moved.")
            configurationDidChange(editor.configuration)
            record(.reorder(before: previousIDs, after: slotIDs, source: sourceIndex, target: targetIndex))
            return true
        } catch {
            placementMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - App Overrides

    /// Slots are added, moved and deleted only in the default Menu; an App
    /// changes only what its Slots contain.
    var canArrangeSlots: Bool { editedApp == nil }

    /// The bundle identifier of the App being edited, or nil for the
    /// default Menu.
    var editedAppID: AppBundleIdentifier? { editedApp?.bundleIdentifier }

    /// The Slots as the edited App sees them: its overrides, and the default
    /// Menu's Menu Items elsewhere.
    var editedSlots: [MenuSlotConfiguration] { editor.configuration.menu.slots(for: editedAppID) }

    /// The switcher's Apps after Default: each App with App Overrides and
    /// each App added this session, by name.
    var switcherApps: [MenuEditorApp] {
        let overridden = editor.configuration.menu.overriddenApps.map(app(for:))
        // The edited App stays listed after its last override is reset.
        let others = (addedApps + [editedApp].compactMap { $0 }).filter { candidate in
            !overridden.contains { $0.bundleIdentifier == candidate.bundleIdentifier }
        }
        var seen = Set<AppBundleIdentifier>()
        let added = others.filter { seen.insert($0.bundleIdentifier).inserted }
        return (overridden + added).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Edits `app`'s App Overrides, or the default Menu for nil.
    func editApp(_ app: AppBundleIdentifier?) {
        guard editingMenuIndex == nil else { return }
        placementMessage = nil
        switchEditedApp(to: app)
    }

    /// Shows `app`'s Slots. A replacement was asked for in the App shown
    /// before, so it is dropped.
    private func switchEditedApp(to app: AppBundleIdentifier?) {
        guard app != editedAppID else { return }
        presetPendingReplacement = nil
        editedApp = app.map(self.app(for:))
        showEditedAppIcon()
        refreshMenuSlots()
        refreshToken += 1
    }

    /// What the Menu Editor's centre shows, which its view draws.
    var centre: MenuEditorCentre {
        MenuEditorCentre(appName: editedApp?.name, appIcon: editedAppIcon)
    }

    /// The scale the Menu Editor draws its Menu at, before fitting it to
    /// its canvas.
    static let previewScale: CGFloat = 1.24
    /// The side, in points, of the Menu Editor's square canvas.
    static let previewCanvasDiameter: CGFloat = 432

    /// The pixel side an edited App's icon is read at: the largest square
    /// the Menu Editor's canvas draws it in, at the largest Menu Size, on
    /// the densest screen attached now.
    static var editedAppIconPixelSide: Int {
        let backing = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let side = RadialMenuView.largestEditorHubIconSide(canvasDiameter: previewCanvasDiameter)
        return Int((side * backing).rounded(.up))
    }

    /// How many edited Apps' icons the Menu Editor keeps.
    static let editedAppIconCapacity = 4

    /// Shows the edited App's icon in the centre, read from its bundle off
    /// the main thread the first time; an icon arriving after another App
    /// was chosen is not shown.
    private func showEditedAppIcon() {
        editedAppIcon = nil
        guard let app = editedAppID, let url = installedURL(of: app) else { return }
        let show: (NSImage) -> Void = { [weak self] icon in
            guard let self, self.editedAppID == app else { return }
            self.editedAppIcon = icon
        }
        if let cached = appIcons.icon(forAppAt: url, pixelSide: Self.editedAppIconPixelSide, loaded: show) {
            show(cached)
        }
    }

    private func installedURL(of app: AppBundleIdentifier) -> URL? {
        if let url = appURLs[app] { return url }
        let url = appURL(app)
        appURLs[app] = .some(url)
        return url
    }

    /// Adds an App to the switcher and edits it. An App is identified by its
    /// bundle identifier; one without cannot be added.
    @discardableResult
    func addApp(bundleIdentifier: String?, name: String?) -> Bool {
        guard editingMenuIndex == nil else { return false }
        guard let identifier = AppBundleIdentifier(validating: bundleIdentifier) else {
            placementMessage = localized("Apps without a bundle identifier cannot be added.")
            return false
        }
        if !switcherApps.contains(where: { $0.bundleIdentifier == identifier }) {
            addedApps.append(MenuEditorApp(
                bundleIdentifier: identifier,
                name: name ?? appName(identifier) ?? identifier.rawValue
            ))
        }
        editApp(identifier)
        return true
    }

    /// How many Slots `app` shows something else in than the default Menu.
    func overriddenSlotCount(of app: AppBundleIdentifier) -> Int {
        editor.configuration.menu.slots.filter { $0.appOverrides[app] != nil }.count
    }

    /// Empties the Slot at `index` for the edited App.
    func emptySlot(at index: Int) {
        editOverride(at: index, message: localized("Slot \(index + 1) emptied for \(editedApp?.name ?? localized("this App")).")) {
            try editor.emptySlot(at: index, for: $0)
        }
    }

    /// Returns the Slot at `index` to the default Menu's Menu Item for the
    /// edited App.
    func resetSlotToDefault(at index: Int) {
        editOverride(at: index, message: localized("Slot \(index + 1) reset to the default.")) {
            try editor.resetSlotToDefault(at: index, for: $0)
        }
    }

    /// Removes the edited App and all its App Overrides, and returns to the
    /// default Menu. One undo brings them back.
    func removeEditedApp() {
        guard acceptsEdits, editingMenuIndex == nil, let app = editedApp else { return }
        let before = editor.configuration
        do {
            try editor.removeApp(app.bundleIdentifier)
        } catch {
            placementMessage = error.localizedDescription
            return
        }
        addedApps.removeAll { $0.bundleIdentifier == app.bundleIdentifier }
        editApp(nil)
        placementMessage = localized("\(app.name) removed. Its Slots use the default Menu.")
        configurationDidChange(editor.configuration)
        recordComposition(before: before, selectedIndexBefore: selectedMenuIndex, app: app.bundleIdentifier)
    }

    private func editOverride(at index: Int, message: String, _ edit: (AppBundleIdentifier) throws -> Void) {
        guard acceptsEdits, editingMenuIndex == nil, let app = editedAppID,
              slotIDs.indices.contains(index) else { return }
        let before = editor.configuration
        let selectedIndexBefore = selectedMenuIndex
        do {
            try edit(app)
        } catch {
            placementMessage = error.localizedDescription
            return
        }
        selectedMenuIndex = index
        placementMessage = message
        configurationDidChange(editor.configuration)
        recordComposition(before: before, selectedIndexBefore: selectedIndexBefore)
    }

    /// After an undo or redo, shows where the edit was made: the App whose
    /// App Overrides it changed, or the default Menu, where Slots are
    /// arranged and every other edit is made.
    private func showApp(of entry: MenuHistoryEntry) {
        guard case .composition(let composition) = entry else {
            switchEditedApp(to: nil)
            return
        }
        switchEditedApp(to: composition.app)
    }

    private func requireDefaultMenuForArrangement() -> Bool {
        guard canArrangeSlots else {
            placementMessage = localized("Slots are added, moved and deleted in the default Menu.")
            return false
        }
        return true
    }

    private func app(for identifier: AppBundleIdentifier) -> MenuEditorApp {
        if let added = addedApps.first(where: { $0.bundleIdentifier == identifier }) { return added }
        if let edited = editedApp, edited.bundleIdentifier == identifier { return edited }
        if let name = appNames[identifier] { return MenuEditorApp(bundleIdentifier: identifier, name: name) }
        let name = appName(identifier) ?? identifier.rawValue
        appNames[identifier] = name
        return MenuEditorApp(bundleIdentifier: identifier, name: name)
    }

    /// The name of the installed App with `identifier`, read only while the
    /// Menu Editor lists it, never when the Menu opens.
    static func installedAppName(_ identifier: AppBundleIdentifier) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier.rawValue).map(displayName(of:))
    }

    /// Where the installed App with `identifier` is, read only while the
    /// Menu Editor edits it, never when the Menu opens.
    static func installedAppURL(_ identifier: AppBundleIdentifier) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier.rawValue)
    }

    private static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private func recordComposition(
        before: HostConfiguration,
        selectedIndexBefore: Int,
        app: AppBundleIdentifier? = nil
    ) {
        record(.composition(CompositionHistoryEntry(
            before: before,
            after: editor.configuration,
            selectedIndexBefore: selectedIndexBefore,
            selectedIndexAfter: selectedMenuIndex,
            app: app ?? editedAppID
        )))
    }

    private func applyPreset(pluginID: PluginID, at index: Int, replacing: Bool) -> Bool {
        let before = editor.configuration
        let selectedIndexBefore = selectedMenuIndex
        do {
            _ = try editor.placePreset(
                pluginID: pluginID,
                inSlotAt: index,
                replacing: replacing,
                for: editedAppID
            )
            selectedMenuIndex = index
            placementMessage = replacing
                ? localized("Menu Item in Slot \(index + 1) replaced.")
                : localized("Menu Item added to Slot \(index + 1).")
            configurationDidChange(editor.configuration)
            recordComposition(before: before, selectedIndexBefore: selectedIndexBefore)
            if editor.installedPlugins.menuItemPreset(pluginID)?.isConfigurable == true {
                editingMenuIndex = index
            }
            menuItemPlaced(pluginID, at: index)
            return true
        } catch {
            placementMessage = error.localizedDescription
            return false
        }
    }
}

/// What the Menu Editor's centre shows (#122): Spinnet's cap for the default Menu;
/// for an edited App, its icon once read and its name until then.
struct MenuEditorCentre: Equatable {
    /// The edited App's name, nil for the default Menu.
    var appName: String?
    /// The edited App's icon once read; ignored for the default Menu.
    var appIcon: NSImage?

    static let defaultMenu = MenuEditorCentre(appName: nil, appIcon: nil)

    /// The text drawn in the centre, nil while the App's icon is.
    var label: String? {
        // The default Menu shows Spinnet's cap, with no text (#136).
        guard let appName else { return nil }
        return appIcon == nil ? appName : nil
    }

    /// The icon drawn in the centre, nil while a label is.
    var icon: NSImage? { appName == nil ? nil : appIcon }

    static func == (lhs: MenuEditorCentre, rhs: MenuEditorCentre) -> Bool {
        lhs.appName == rhs.appName && lhs.icon === rhs.icon
    }
}
