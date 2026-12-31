import AppKit
import Combine
import Foundation
import SpinnetCore

extension PluginInstallationReview {
    var unmetPrerequisites: [PluginPrerequisite] { prerequisites.filter { !$0.isSatisfied } }
    var needsConfirmation: Bool { !requestedAccess.isEmpty || !unmetPrerequisites.isEmpty }

    /// Recheck the package and access request at confirmation. Prerequisites
    /// reflect the environment and may be repaired while a review is open.
    func matchesAccessReview(_ other: Self) -> Bool {
        manifest == other.manifest && requestedAccess == other.requestedAccess
    }
}

struct PendingPluginInstallation: Identifiable, Equatable {
    let source: URL
    let review: PluginInstallationReview
    var installationSource: PluginInstallationSource = .localFile
    var installed: InstalledPlugin?
    var isAgreed = false

    var id: URL { source }

    func agreed() -> Self {
        var pending = self
        pending.isAgreed = true
        return pending
    }
}

struct PendingPluginRemoval: Equatable {
    let pluginID: PluginID
    let name: String
    var kept = PluginKeptData()
}

extension RefusedPlugin {
    var libraryName: String { name ?? id.rawValue }

    var localizedReason: String { localizedRefusal(reason) }

    var libraryAccessibilityLabel: String { localized("\(libraryName), refused: \(localizedReason)") }
}

struct PluginInstallationResult: Equatable {
    let title: String
    let message: String
}

struct MenuEditorApp: Identifiable, Equatable {
    let bundleIdentifier: AppBundleIdentifier
    let name: String

    var id: String { bundleIdentifier.rawValue }
}

private struct SlotIdentities: Equatable {
    var defaults: [UUID]
    var byApp: [AppBundleIdentifier: [UUID]]

    init(_ menu: MenuConfiguration) {
        defaults = menu.slots.map { _ in UUID() }
        byApp = menu.appLayouts.mapValues { $0.map { _ in UUID() } }
    }
}

private struct MenuEditorState: Equatable {
    var configuration: HostConfiguration
    var identities: SlotIdentities
    var selectedIndex: Int
    var app: AppBundleIdentifier?
}

/// Address a Slot by its identity, never by index: a drag, a deletion or an
/// undo renumbers the indices, and a pending operation holding one would act on
/// another Slot. Every change to the Menu is one `edit`, so none can leave the
/// selection, history or saved configuration behind.
final class MenuEditorModel: ObservableObject {
    var selectedMenuIndex: Int {
        get { selection }
        set {
            objectWillChange.send()
            selection = newValue
        }
    }
    private var selection = 0
    let libraryFollowsSelection = PassthroughSubject<Void, Never>()
    @Published var editingMenuIndex: Int? {
        didSet {
            guard editingMenuIndex == nil else {
                // Undo would move the Slots under the open sheet.
                undo?.end(editOffer)
                return
            }
            if let title = waitingOffer { offerUndo(title) }
            reportPlacedMenuItem()
        }
    }
    @Published private(set) var pendingPresetSetup: PendingPresetSetup?
    @Published private(set) var menuSlots: [MenuSlotPresentation]
    var undo: HostUndoPresenter?
    private var editOffer: HostUndoPresenter.Offer?
    private var waitingOffer: String?
    var onMenuItemPlaced: ((PluginID, [ActionConfiguration]) -> Void)?
    private var placedMenuItem: (pluginID: PluginID, slotID: UUID, app: AppBundleIdentifier?)?
    @Published private(set) var canUndoSlotEdit = false
    @Published private(set) var canRedoSlotEdit = false

    @Published private(set) var editedApp: MenuEditorApp?
    private var addedApps: [MenuEditorApp] = []
    private let appName: (AppBundleIdentifier) -> String?
    private var appNames: [AppBundleIdentifier: String] = [:]
    private let appURL: (AppBundleIdentifier) -> URL?
    private var appURLs: [AppBundleIdentifier: URL?] = [:]
    private let appIcons: CurrentAppIcons
    @Published private(set) var editedAppIcon: NSImage?

    var editorSlots: [EditorMenuSlot] {
        var ids = slotIDs
        if let setup = pendingPresetSetup, let added = setup.addedSlot { ids.insert(added.id, at: setup.slotIndex) }
        return zip(ids, menuSlots).map { EditorMenuSlot(id: $0.0, presentation: $0.1) }
    }

    private var identities: SlotIdentities
    private(set) var slotIDs: [UUID] {
        get { editedAppID.flatMap { identities.byApp[$0] } ?? identities.defaults }
        set {
            if let app = editedAppID {
                identities.byApp[app] = editor.configuration.menu.appLayouts[app] == nil ? nil : newValue
            } else {
                identities.defaults = newValue
            }
        }
    }
    private var undoHistory: [MenuEdit] = []
    private var redoHistory: [MenuEdit] = []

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
        identities = SlotIdentities(editor.configuration.menu)
        menuSlots = []
        menuSlots = makeMenuSlots()
    }

    private struct MenuEdit {
        var before: MenuEditorState
        var after: MenuEditorState
    }

    private var state: MenuEditorState {
        MenuEditorState(configuration: editor.configuration, identities: identities, selectedIndex: selectedMenuIndex, app: editedAppID)
    }

    @discardableResult
    private func edit(touching: Int? = nil, alreadyPersisted: Bool = false, _ change: () throws -> Void) -> Bool {
        var before = state
        do {
            try change()
        } catch {
            putBack(before)
            undo?.tell(localized("The Menu was not changed"), detail: localizedFailure(error))
            return false
        }
        guard editor.configuration != before.configuration || identities != before.identities else { return false }
        configurationDidChange(alreadyPersisted: alreadyPersisted)
        if let touching { before.selectedIndex = touching }
        endUndoOffer()
        undoHistory.append(MenuEdit(before: before, after: state))
        redoHistory.removeAll()
        refreshUndoState()
        return true
    }

    private func putBack(_ state: MenuEditorState) {
        editor.restore(state.configuration)
        identities = state.identities
        selectedMenuIndex = state.selectedIndex
        switchEditedApp(to: state.app)
    }

    private func configurationDidChange(alreadyPersisted: Bool = false) {
        let configuration = editor.configuration
        assert(slotIDs.count == editedSlots.count)
        refreshMenuSlots()
        selectedMenuIndex = min(selectedMenuIndex, max(menuSlots.count - 1, 0))
        if alreadyPersisted, let onConfigurationSaved { onConfigurationSaved(configuration) }
        else { onConfigurationChanged?(configuration) }
    }

    func migrateActions(_ migrate: (HostConfiguration) throws -> HostConfiguration) throws -> Bool {
        let migrated = try migrate(editor.configuration)
        func moved(_ edits: [MenuEdit]) throws -> [MenuEdit] {
            try edits.map { edit in
                var edit = edit
                edit.before.configuration = try migrate(edit.before.configuration)
                edit.after.configuration = try migrate(edit.after.configuration)
                return edit
            }
        }
        do {
            (undoHistory, redoHistory) = (try moved(undoHistory), try moved(redoHistory))
        } catch {
            (undoHistory, redoHistory) = ([], [])
            endUndoOffer()
            refreshUndoState()
        }
        guard migrated != editor.configuration else { return false }
        editor.restore(migrated)
        configurationDidChange(alreadyPersisted: true)
        return true
    }

    func slotUsage(of pluginID: PluginID) -> (slots: String, count: Int)? {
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

    func usedSlots(of pluginID: PluginID) -> String? { slotUsage(of: pluginID)?.slots }

    static func listed<T: CustomStringConvertible>(_ items: [T]) -> String {
        let names = items.map(\.description)
        guard names.count > 1 else { return names.first ?? "" }
        let head = names.dropLast().joined(separator: localized(", "))
        return localized("\(head) and \(names[names.count - 1])")
    }

    private func slotNumbers(
        usingPlugin pluginID: PluginID
    ) -> (defaultSlots: [Int], overrideSlots: [AppBundleIdentifier: [Int]]) {
        let configuration = editor.configuration
        func uses(_ item: MenuItemConfiguration?) -> Bool {
            item?.boundActionIDs.contains { configuration.action(with: $0)?.pluginID == pluginID } ?? false
        }
        var defaultSlots: [Int] = []
        var overrideSlots: [AppBundleIdentifier: [Int]] = [:]
        for (index, slot) in configuration.menu.slots.enumerated() {
            if uses(slot.item) { defaultSlots.append(index + 1) }
        }
        for app in configuration.menu.overriddenApps {
            for (index, slot) in configuration.menu.appSlots(for: app).enumerated() where uses(slot.replacement?.item) {
                overrideSlots[app, default: []].append(index + 1)
            }
        }
        return (defaultSlots, overrideSlots)
    }

    private func makeMenuSlots() -> [MenuSlotPresentation] {
        var slots = MenuPresentationFactory.makeSlots(
            configuration: editor.configuration, app: editedAppID, plugins: editor.installedPlugins
        )
        if let app = editedAppID {
            for (index, slot) in editor.configuration.menu.appSlots(for: app).enumerated() {
                slots[index].appOverride = slot.defaultIndex == nil ? .added
                    : slot.replacement == nil ? .inherited : .overridden
            }
        }
        if let setup = pendingPresetSetup, setup.addedSlot != nil {
            var placeholder = MenuSlotPresentation.empty
            if editedApp != nil { placeholder.appOverride = .added }
            slots.insert(placeholder, at: setup.slotIndex)
        }
        return slots
    }

    func refreshMenuSlots() {
        // Every App activation asks for this; the same Slots again would
        // redraw the whole Menu page for nothing.
        let slots = makeMenuSlots()
        if slots != menuSlots { menuSlots = slots }
    }

    var libraryFilters: [LibraryFilter] {
        let present = editor.installedPlugins.libraryTags
        return [.all] + PluginTag.allCases.filter(present.contains).map(LibraryFilter.tag)
    }

    func effectiveLibraryFilter(_ filter: LibraryFilter) -> LibraryFilter {
        filter == .all || libraryFilters.contains(filter) ? filter : .all
    }

    func libraryPresets(matching query: String, filter: LibraryFilter = .all) -> [MenuItemPreset] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = effectiveLibraryFilter(filter)
        let presets = editor.installedPlugins.menuItemPresets
        if trimmedQuery.isEmpty && filter == .all { return presets }
        return presets.filter { preset in
            guard filter.includes(preset) else { return false }
            return trimmedQuery.isEmpty
                || preset.name.localizedCaseInsensitiveContains(trimmedQuery)
                || preset.commands.contains {
                    $0.title.localizedCaseInsensitiveContains(trimmedQuery)
                }
        }
    }

    func libraryRefusedPlugins(matching query: String) -> [RefusedPlugin] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return editor.installedPlugins.refusedPlugins.filter { plugin in
            trimmedQuery.isEmpty
                || plugin.libraryName.localizedCaseInsensitiveContains(trimmedQuery)
                || plugin.id.rawValue.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    func selectMenuItem(at index: Int) {
        guard slotIDs.indices.contains(index) else { return }
        selectedMenuIndex = index
    }

    func showSlot(at index: Int, for app: AppBundleIdentifier?) {
        let menu = editor.configuration.menu
        guard editingMenuIndex == nil, menu.slots(for: app).indices.contains(index) else { return }
        editApp(app.flatMap { menu.appLayouts[$0] != nil || editor.isOverridden(slotAt: index, for: $0) ? $0 : nil })
        selectMenuItem(at: index)
    }

    /// The Menu selected the Slot under the pointer and shows it already, so
    /// this announces only what the Library shows of it. A hover that updated
    /// the page cost the Menu its next frames (user report, 2026-12-23).
    func menuDidSelect(_ index: Int) {
        guard slotIDs.indices.contains(index) else { return }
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
        guard acceptsEdits, editingMenuIndex == nil, canAddSlot else { return }
        let index = slotIDs.endIndex
        edit(touching: index - 1) { try insertSlot(at: index) }
    }

    @discardableResult
    func duplicateSlot(at index: Int) -> Bool {
        guard acceptsEdits, editingMenuIndex == nil, canAddSlot, slotIDs.indices.contains(index),
              !menuSlots[index].isEmpty else { return false }
        guard edit(touching: index, {
            let destination = try editor.duplicateSlot(at: index, for: editedAppID)
            slotIDs.insert(UUID(), at: destination)
            selectedMenuIndex = destination
        }) else { return false }
        offerUndo(editedApp.map { localized("Duplicated Slot \(index + 1) for \($0.name)") }
                  ?? localized("Duplicated Slot \(index + 1)"))
        return true
    }

    private func insertSlot(at index: Int) throws {
        try editor.insertSlot(.empty, at: index, for: editedAppID)
        slotIDs.insert(UUID(), at: index)
        selectedMenuIndex = index
    }

    func undoSlotEdit() {
        guard pendingPresetSetup == nil else { return }
        endUndoOffer()
        guard let edit = undoHistory.popLast() else { return }
        redoHistory.append(edit)
        show(edit.before)
    }

    func redoSlotEdit() {
        guard pendingPresetSetup == nil else { return }
        endUndoOffer()
        guard let edit = redoHistory.popLast() else { return }
        undoHistory.append(edit)
        show(edit.after)
    }

    private func show(_ state: MenuEditorState) {
        putBack(state)
        configurationDidChange()
        refreshUndoState()
    }

    @discardableResult
    func deleteSlot(at index: Int) -> Bool {
        guard acceptsEdits, editingMenuIndex == nil, slotIDs.indices.contains(index) else { return false }
        guard slotIDs.count > 1 else {
            undo?.tell(localized("A Menu must contain at least one Slot."))
            return false
        }
        let message = deletionMessage(at: index)
        guard edit(touching: index, {
            try editor.removeSlot(at: index, for: editedAppID)
            slotIDs.remove(at: index)
            selectedMenuIndex = min(index, slotIDs.count - 1)
        }) else { return false }
        offerUndo(message)
        return true
    }

    private func deletionMessage(at index: Int) -> String {
        if let app = editedApp { return localized("Removed Slot \(index + 1) for \(app.name)") }
        let apps = editor.configuration.menu.slots[index].appOverrides.keys
            .map { app(for: $0).name }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if !apps.isEmpty { return localized("Removed Slot \(index + 1) and its App Overrides for \(Self.listed(apps))") }
        return menuSlots[index].isEmpty ? localized("Removed Slot \(index + 1)")
            : localized("Removed Slot \(index + 1), \(menuSlots[index].title)")
    }

    private func offerUndo(_ title: String) {
        guard editingMenuIndex == nil else { return waitingOffer = title }
        waitingOffer = nil
        editOffer = undo?.offer(title, HostUndoSteps(undo: { [weak self] in self?.undoSlotEdit() }))
    }

    private func endUndoOffer() {
        waitingOffer = nil
        undo?.end(editOffer)
        editOffer = nil
    }

    func presetPreview(pluginID: String) -> (title: String, icon: MenuItemIcon)? {
        guard let preset = editor.installedPlugins.menuItemPreset(PluginID(pluginID)) else { return nil }
        return (preset.name, MenuItemIcon(preset: preset))
    }

    func moveSlot(id: UUID, to target: Int) -> Bool {
        guard let source = slotIDs.firstIndex(of: id) else { return false }
        return moveSlot(from: source, to: target)
    }

    private func refreshUndoState() {
        canUndoSlotEdit = !undoHistory.isEmpty
        canRedoSlotEdit = !redoHistory.isEmpty
    }

    func placePreset(pluginID: String, at index: Int) -> Bool {
        let pluginID = PluginID(pluginID)
        let slots = editedSlots
        guard slots.indices.contains(index) else { return false }
        selectedMenuIndex = index
        let replacing = slots[index].item != nil
        guard let preset = editor.installedPlugins.menuItemPreset(pluginID) else {
            undo?.tell(localized("The selected Preset is unavailable."))
            return false
        }
        guard preset.isAvailable else {
            undo?.tell(localized("The selected Preset is unavailable."), detail: preset.unavailableReason?.localizedDescription)
            return false
        }
        if preset.readiness == .setupRequired {
            pendingPresetSetup = PendingPresetSetup(
                pluginID: pluginID,
                slotIndex: index,
                replacing: replacing
            )
            editingMenuIndex = index
            return false
        }
        return applyPreset(pluginID: pluginID, at: index, replacing: replacing)
    }

    func showDefaultMenu() { switchEditedApp(to: nil) }

    @discardableResult
    func fillEmptySlots(withPresetsOf pluginIDs: [PluginID]) -> Int {
        switchEditedApp(to: nil)
        let presets = pluginIDs.filter {
            guard let preset = editor.installedPlugins.menuItemPreset($0) else { return false }
            return preset.isAvailable && preset.readiness == .readyToUse
        }
        var placed: [Int] = []
        edit {
            for pluginID in presets {
                guard let index = editor.configuration.menu.slots.firstIndex(where: { $0.item == nil }) else { break }
                if (try? editor.placePreset(pluginID: pluginID, inSlotAt: index)) != nil { placed.append(index) }
            }
            selectedMenuIndex = placed.first ?? selectedMenuIndex
        }
        return placed.count
    }

    @discardableResult
    func insertPreset(pluginID: String, at index: Int) -> Bool {
        let pluginID = PluginID(pluginID)
        guard editingMenuIndex == nil, canAddSlot, (0...slotIDs.count).contains(index) else { return false }
        guard let preset = editor.installedPlugins.menuItemPreset(pluginID) else {
            undo?.tell(localized("The selected Preset is unavailable."))
            return false
        }
        guard preset.isAvailable else {
            undo?.tell(localized("The selected Preset is unavailable."), detail: preset.unavailableReason?.localizedDescription)
            return false
        }
        if preset.readiness == .setupRequired {
            pendingPresetSetup = PendingPresetSetup(
                pluginID: pluginID, slotIndex: index, replacing: false,
                addedSlot: .init(id: UUID(), selectedBefore: selectedMenuIndex)
            )
            refreshMenuSlots()
            selectedMenuIndex = index
            editingMenuIndex = index
            return false
        }
        guard edit({
            try insertSlot(at: index)
            _ = try editor.placePreset(pluginID: pluginID, inSlotAt: index, replacing: false, for: editedAppID)
        }) else { return false }
        if preset.isConfigurable { editingMenuIndex = index }
        menuItemPlaced(pluginID, at: index)
        return true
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

    private func replacementMessage(of title: String, at index: Int) -> String {
        editedApp.map { localized("Replaced \(title) in Slot \(index + 1) for \($0.name)") }
            ?? localized("Replaced \(title) in Slot \(index + 1)")
    }

    func cancelPresetSetup() {
        let added = pendingPresetSetup?.addedSlot
        pendingPresetSetup = nil
        editingMenuIndex = nil
        if let added {
            selectedMenuIndex = added.selectedBefore
            refreshMenuSlots()
        }
    }

    func savePresetSetup(_ configuration: HostConfiguration, for setup: PendingPresetSetup) {
        let replaced = setup.replacing ? replacementMessage(of: menuSlots[setup.slotIndex].title, at: setup.slotIndex) : nil
        edit(touching: setup.addedSlot?.selectedBefore, alreadyPersisted: true) {
            editor.restore(configuration)
            if let added = setup.addedSlot { slotIDs.insert(added.id, at: setup.slotIndex) }
            pendingPresetSetup = nil
            editingMenuIndex = nil
            selectedMenuIndex = setup.slotIndex
        }
        if let replaced { offerUndo(replaced) }
        menuItemPlaced(setup.pluginID, at: setup.slotIndex)
    }

    func saveMenuItemConfiguration(_ configuration: HostConfiguration) {
        guard configuration != editor.configuration else {
            editingMenuIndex = nil
            // A credential-only save can restore availability without changing
            // an Action's reference. Publish it without inventing an Undo edit.
            configurationDidChange(alreadyPersisted: true)
            return
        }
        edit(alreadyPersisted: true) {
            editor.restore(configuration)
            waitingOffer = nil
            editingMenuIndex = nil
        }
    }

    @discardableResult
    func moveSlot(from sourceIndex: Int, to targetIndex: Int) -> Bool {
        guard slotIDs.indices.contains(sourceIndex), slotIDs.indices.contains(targetIndex) else { return false }
        let plan = CircularSlotReorder(count: slotIDs.count, source: sourceIndex, target: targetIndex, swapping: editedApp != nil)
        return reorderSlots(ids: plan.order.map { slotIDs[$0] }, selectedID: slotIDs[sourceIndex])
    }

    func reorderSlots(ids: [UUID], selectedID: UUID? = nil) -> Bool {
        guard acceptsEdits, editingMenuIndex == nil else { return false }
        guard ids.count == slotIDs.count, Set(ids) == Set(slotIDs) else { return false }
        if let selectedID, !slotIDs.contains(selectedID) { return false }
        let sourceIndex = selectedID.flatMap { slotIDs.firstIndex(of: $0) } ?? selectedMenuIndex
        guard slotIDs.indices.contains(sourceIndex) else { return false }
        let targetIndex = ids.firstIndex(of: slotIDs[sourceIndex]) ?? sourceIndex
        guard ids != slotIDs else { return true }
        if editedApp != nil, ids.indices.allSatisfy({ ids[$0] == slotIDs[$0] || menuSlots[$0].isEmpty }) {
            return true
        }
        return edit(touching: sourceIndex) {
            try editor.reorderSlots(order: ids.compactMap { slotIDs.firstIndex(of: $0) }, for: editedAppID)
            if editedApp == nil { slotIDs = ids }
            selectedMenuIndex = targetIndex
        }
    }

    var canAddSlot: Bool { menuSlots.count < MenuConfiguration.maximumSlotCount }

    var editedAppID: AppBundleIdentifier? { editedApp?.bundleIdentifier }

    var editedSlots: [MenuSlotConfiguration] { editor.configuration.menu.slots(for: editedAppID) }

    var switcherApps: [MenuEditorApp] {
        let overridden = editor.configuration.menu.overriddenApps.map(app(for:))
        let others = (addedApps + [editedApp].compactMap { $0 }).filter { candidate in
            !overridden.contains { $0.bundleIdentifier == candidate.bundleIdentifier }
        }
        var seen = Set<AppBundleIdentifier>()
        let added = others.filter { seen.insert($0.bundleIdentifier).inserted }
        return (overridden + added).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func editApp(_ app: AppBundleIdentifier?) {
        guard editingMenuIndex == nil else { return }
        switchEditedApp(to: app)
    }

    private func switchEditedApp(to app: AppBundleIdentifier?) {
        guard app != editedAppID else { return }
        editedApp = app.map(self.app(for:))
        showEditedAppIcon()
        refreshMenuSlots()
        if !slotIDs.indices.contains(selection) { selectedMenuIndex = slotIDs.count - 1 }
    }

    var centre: MenuEditorCentre {
        MenuEditorCentre(appName: editedApp?.name, appIcon: editedAppIcon)
    }

    static let previewScale: CGFloat = 1.24
    static let previewCanvasDiameter: CGFloat = 432

    static var editedAppIconPixelSide: Int {
        let backing = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let side = RadialMenuView.largestEditorHubIconSide(canvasDiameter: previewCanvasDiameter)
        return Int((side * backing).rounded(.up))
    }

    static let editedAppIconCapacity = 4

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

    @discardableResult
    func addApp(bundleIdentifier: String?, name: String?) -> Bool {
        guard editingMenuIndex == nil else { return false }
        guard let identifier = AppBundleIdentifier(validating: bundleIdentifier) else {
            undo?.tell(localized("Apps without a bundle identifier cannot be added."))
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

    func appSlotCount(of app: AppBundleIdentifier) -> Int {
        let menu = editor.configuration.menu
        return menu.appLayouts[app]?.count ?? menu.slots.count
    }

    func emptySlot(at index: Int) {
        editOverride(at: index, message: { localized("Emptied Slot \(index + 1) for \($0)") }) {
            try editor.emptySlot(at: index, for: $0)
        }
    }

    func resetSlotToDefault(at index: Int) {
        editOverride(at: index, message: { localized("Reset Slot \(index + 1) for \($0)") }) {
            try editor.resetSlotToDefault(at: index, for: $0)
        }
    }

    func removeEditedApp() {
        guard acceptsEdits, editingMenuIndex == nil, let app = editedApp else { return }
        let hadOverrides = editor.configuration.menu.overriddenApps.contains(app.bundleIdentifier)
        edit {
            try editor.removeApp(app.bundleIdentifier)
            identities.byApp[app.bundleIdentifier] = nil
            addedApps.removeAll { $0.bundleIdentifier == app.bundleIdentifier }
            editApp(nil)
        }
        if hadOverrides { offerUndo(localized("Removed \(app.name) and its App Overrides")) }
    }

    private func editOverride(at index: Int, message: (String) -> String, _ change: (AppBundleIdentifier) throws -> Void) {
        guard acceptsEdits, editingMenuIndex == nil, let app = editedApp,
              slotIDs.indices.contains(index) else { return }
        guard edit({
            try change(app.bundleIdentifier)
            selectedMenuIndex = index
        }) else { return }
        offerUndo(message(app.name))
    }

    private func app(for identifier: AppBundleIdentifier) -> MenuEditorApp {
        if let added = addedApps.first(where: { $0.bundleIdentifier == identifier }) { return added }
        if let edited = editedApp, edited.bundleIdentifier == identifier { return edited }
        if let name = appNames[identifier] { return MenuEditorApp(bundleIdentifier: identifier, name: name) }
        let name = appName(identifier) ?? identifier.rawValue
        appNames[identifier] = name
        return MenuEditorApp(bundleIdentifier: identifier, name: name)
    }

    static func installedAppName(_ identifier: AppBundleIdentifier) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier.rawValue).map(displayName(of:))
    }

    static func installedAppURL(_ identifier: AppBundleIdentifier) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier.rawValue)
    }

    private static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private func applyPreset(pluginID: PluginID, at index: Int, replacing: Bool) -> Bool {
        let replaced = replacing ? replacementMessage(of: menuSlots[index].title, at: index) : nil
        guard edit({
            _ = try editor.placePreset(pluginID: pluginID, inSlotAt: index, replacing: replacing, for: editedAppID)
            selectedMenuIndex = index
        }) else { return false }
        if editor.installedPlugins.menuItemPreset(pluginID)?.isConfigurable == true { editingMenuIndex = index }
        if let replaced { offerUndo(replaced) }
        menuItemPlaced(pluginID, at: index)
        return true
    }
}

struct MenuEditorCentre: Equatable {
    var appName: String?
    var appIcon: NSImage?

    static let defaultMenu = MenuEditorCentre(appName: nil, appIcon: nil)

    var label: String? {
        guard let appName else { return nil }
        return appIcon == nil ? appName : nil
    }

    var icon: NSImage? { appName == nil ? nil : appIcon }

    static func == (lhs: MenuEditorCentre, rhs: MenuEditorCentre) -> Bool {
        lhs.appName == rhs.appName && lhs.icon === rhs.icon
    }
}
