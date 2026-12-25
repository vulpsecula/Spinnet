import AppKit
import Combine
import SpinnetCore

struct PendingPresetSetup: Equatable {
    let pluginID: PluginID
    let slotIndex: Int
    let replacing: Bool
    /// Set when the setup is for a Slot the drop added, which goes again if
    /// the setup is cancelled.
    var insertion: PendingSlotInsertion? = nil
}

/// The Menu as it was before a drop added a Slot.
struct PendingSlotInsertion: Equatable {
    let configurationBefore: HostConfiguration
    let slotIDsBefore: [UUID]
    let selectedIndexBefore: Int
}

final class SettingsWindowModel: ObservableObject {

    let editor: HostConfigurationEditor
    let metadata: ApplicationMetadata
    /// The Trial or Activation About shows. A source build is never limited.
    let activation: ActivationModel

    @Published var page: SettingsPage = .menu
    /// Whether the Open Menu panel is open over the stage.
    @Published var isOpenMenuPanelOpen = false
    /// The Plugins panel's tab on the Menu page.
    @Published var pluginsPanelTab: PluginLibraryPresentation.Tab = .library
    /// The Plugin whose details the Library should open, until it did.
    @Published private(set) var requestedPluginDetails: PluginID?
    /// True while Spinnet quits. The window then shows no content, which
    /// takes down every sheet and alert in it: AppKit refuses to quit while a
    /// sheet is attached. Each keeps its own state for a cancelled quit.
    @Published private(set) var isQuitting = false
    #if DEBUG
    /// What General's Developer section runs. Only a DEBUG Host sets it.
    @Published var developerTools: DeveloperTools?
    #endif

    /// Launch at Login reads and changes the system's login item.
    let launchAtLogin: LaunchAtLoginModel
    /// General's interface language, applied when Spinnet relaunches.
    let interfaceLanguage: InterfaceLanguageModel
    /// Whether the Status Item shows while there are no Host Activities.
    @Published var showsStatusItem: Bool {
        didSet {
            guard showsStatusItem != oldValue else { return }
            defaults.set(showsStatusItem, forKey: Self.showsStatusItemKey)
            onShowsStatusItemChanged?(showsStatusItem)
        }
    }
    static let endedTaskRetentionKey = "general.ended-task-retention"
    @Published var endedTaskRetention: EndedTaskRetention {
        didSet {
            guard endedTaskRetention != oldValue else { return }
            defaults.set(endedTaskRetention.rawValue, forKey: Self.endedTaskRetentionKey)
            onEndedTaskRetentionChanged?(endedTaskRetention)
        }
    }
    var onEndedTaskRetentionChanged: ((EndedTaskRetention) -> Void)?
    static func savedEndedTaskRetention(_ defaults: UserDefaults) -> EndedTaskRetention {
        defaults.string(forKey: endedTaskRetentionKey).flatMap(EndedTaskRetention.init(rawValue:)) ?? .oneHour
    }
    static let showsStatusItemKey = "general.show-status-item"
    var onShowsStatusItemChanged: ((Bool) -> Void)?
    /// The Menu Editor owns Slot selection, composition edits and their undo
    /// history.
    let menuEditor: MenuEditorModel
    /// Clipboard History settings own their own state, persistence and
    /// submission to the Store.
    let clipboardHistory: ClipboardHistorySettingsModel
    /// Privacy & Permissions owns System Permission status and what the user
    /// agreed to for each Plugin.
    let privacy: PrivacyPermissionsModel
    /// The Menu Trigger owns its own values, persistence and conflict detection.
    let trigger: MenuTriggerModel
    /// Appearance owns its own values, persistence and undo history.
    let appearance: MenuAppearanceModel
    /// What the Host does after every screenshot.
    let screenshots: ScreenshotSettingsModel
    /// The Library's Check for Update and Update per Plugin, and General's
    /// checks of every Plugin.
    let pluginUpdates: PluginUpdatesModel
    /// General's checks for a newer Spinnet release, also shown in the
    /// Status Item.
    let spinnetUpdates: SpinnetUpdatesModel
    /// The first-run Welcome Guide, also reopened from General.
    let welcomeGuide: WelcomeGuideModel
    /// The Welcome Guide's checklist of Official Plugins.
    let officialPlugins: OfficialPluginInstallModel
    /// The Library's browser for public GitHub Plugin repositories.
    let pluginRepositories: PluginRepositoryModel
    let pluginData: PluginDataManagementModel
    /// Undo for what was removed or cleared, in place of a question before.
    let undo = HostUndoPresenter()
    var pluginInstallationSource: (PluginID) -> PluginInstallationSource = { _ in .unknown }

    var onConfigurationChanged: ((HostConfiguration) -> Void)?
    var onScreenshotSettingsChanged: (() -> Void)?
    /// Where Plugin Settings are kept, and who hears that they changed.
    var pluginSettingsStore: PluginSettingsStore?
    var onPluginSettingsChanged: (() -> Void)?
    /// The settings of the open Plugin Settings sheet.
    private var openPluginSettings: PluginSettingsModel?
    private var openConnections: ExternalAppConnectionsModel?
    /// Finding out what the Menu Item just added still needs.
    private(set) var accessReview: UUID?
    /// Opens a System Settings pane.
    var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    /// Whether macOS was told not to let Spinnet control the App. It may wait
    /// for the App, so it is never asked on the main thread.
    var automationDenied: (String) -> Bool = { _ in false }
    /// Where Plugins keep their Plugin Storage, shown and cleared per Plugin.
    var pluginStorage: PluginStorage?
    var onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    /// Where Configuration Sheets keep secrets typed into credential fields.
    var credentialStore: PluginCredentialStore?
    private let defaults: UserDefaults
    /// The open Welcome Guide filled the default Menu itself.
    private var placedStarterMenu = false

    init(
        editor: HostConfigurationEditor,
        metadata: ApplicationMetadata,
        capabilityGrantStore: PluginCapabilityGrantStore = PluginCapabilityGrantStore(),
        defaults: UserDefaults = .standard,
        clipboardHistoryStore: ClipboardHistoryStore? = nil,
        loginItem: LoginItemService = AppBundleLoginItemService(),
        interfaceLanguage: InterfaceLanguageModel? = nil,
        activation: ActivationModel? = nil,
        accessibilityPermissionCheck: @escaping () -> Bool = { AXIsProcessTrusted() },
        mouseInputConflictCheck: @escaping (Int, TimeInterval) -> [MouseInputConflict] = { button, delay in
            MouseInputConflictDetector().detect(mouseButton: button, openingDelay: delay)
        },
        trackpadConflictCheck: @escaping (MenuTriggerConfiguration) -> [TrackpadGestureConflict] = {
            TrackpadGestureConflictDetector().detect($0)
        }
    ) {
        self.editor = editor
        self.metadata = metadata
        self.activation = activation ?? ActivationModel(defaults: defaults)
        self.defaults = defaults
        launchAtLogin = LaunchAtLoginModel(service: loginItem)
        self.interfaceLanguage = interfaceLanguage ?? InterfaceLanguageModel(defaults: defaults)
        showsStatusItem = defaults.object(forKey: Self.showsStatusItemKey) as? Bool ?? true
        endedTaskRetention = Self.savedEndedTaskRetention(defaults)
        menuEditor = MenuEditorModel(editor: editor)
        privacy = PrivacyPermissionsModel(
            grantStore: capabilityGrantStore,
            manifests: { [editor] in editor.installedPlugins.manifests },
            accessibilityPermissionCheck: accessibilityPermissionCheck,
            defaults: defaults,
            backgroundOperationsRequest: HostBackgroundOperationsStatus.requestCurrent,
            enablesBackgroundOperationsAsynchronously: true
        )
        trigger = MenuTriggerModel(defaults: defaults, conflictCheck: mouseInputConflictCheck,
                                   trackpadConflictCheck: trackpadConflictCheck)
        appearance = MenuAppearanceModel(defaults: defaults)
        clipboardHistory = ClipboardHistorySettingsModel(store: clipboardHistoryStore, defaults: defaults)
        screenshots = ScreenshotSettingsModel(defaults: defaults)
        pluginData = PluginDataManagementModel(manifests: { [editor] in editor.installedPlugins.manifests },
                                               refused: { [editor] in editor.installedPlugins.refusedPlugins })
        pluginData.undo = undo
        menuEditor.undo = undo
        appearance.undoPresenter = undo
        clipboardHistory.undo = undo
        pluginData.packageRoot = { [editor] in editor.installedPlugins.packageRoot($0) }
        // A refused Plugin can be updated too, to a version this Host runs.
        pluginUpdates = PluginUpdatesModel(installed: { [editor] in editor.installedPlugins.allInstalled }, defaults: defaults)
        pluginUpdates.startUpdate = { [weak menuEditor] in menuEditor?.installPluginUpdate($0, agreed: $1) }
        spinnetUpdates = SpinnetUpdatesModel(defaults: defaults)
        // A Refused Plugin is installed too.
        welcomeGuide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { [editor] in
            !editor.installedPlugins.isEmpty
        })
        // A Refused Plugin is offered again: installing replaces it and keeps
        // its data and Slots.
        let isInstalled: (PluginID) -> Bool = { [editor] in editor.installedPlugins.manifest($0) != nil }
        // Official Plugins install through the Library's review and install.
        officialPlugins = OfficialPluginInstallModel(
            isInstalled: isInstalled,
            review: { [weak menuEditor] url in
                guard let review = menuEditor?.reviewPluginInstallation else { throw CocoaError(.featureUnsupported) }
                return try review(url)
            },
            install: { [weak menuEditor] in try menuEditor?.installReviewed($0) })
        pluginRepositories = PluginRepositoryModel(
            defaults: defaults,
            isInstalled: isInstalled,
            review: { [weak menuEditor] url in
                guard let review = menuEditor?.reviewPluginInstallation else { throw CocoaError(.featureUnsupported) }
                return try review(url)
            },
            install: { [weak menuEditor] pending in
                guard let menuEditor, try menuEditor.installReviewed(pending) != nil else {
                    throw CocoaError(.featureUnsupported)
                }
            })
        pluginRepositories.observeInstalledPlugins(menuEditor.$refreshToken.dropFirst())
        pluginData.afterClear = { [weak self, weak menuEditor] in
            self?.openPluginSettings?.reload()
            menuEditor?.refreshMenuSlots()
        }
        pluginData.removeAddedHost = { [weak privacy] in try privacy?.removeAddedHTTPSHosts([$0], for: $1) }
        pluginData.addHost = { [weak privacy] in try privacy?.addHTTPSHosts([$0], for: $1) }
        menuEditor.keptData = { [weak self] in self?.keptData(of: $0) ?? PluginKeptData() }
        pluginData.keptData = { [weak self] in self?.keptData(of: $0) ?? PluginKeptData() }
        welcomeGuide.onOpen = { [weak self] in
            self?.placedStarterMenu = false
            self?.officialPlugins.reset()
        }
        welcomeGuide.onClose = { [weak officialPlugins] in officialPlugins?.cancel() }
        // Continue waited for the installs.
        officialPlugins.onInstalled = { [weak welcomeGuide] in
            guard let welcomeGuide, welcomeGuide.isPresented, welcomeGuide.step == .officialPlugins else { return }
            welcomeGuide.next()
        }
        // The user adds to the Starter Menu and then runs it, so it is
        // placed as the first of those steps begins.
        welcomeGuide.onMenuNeeded = { [weak self] in
            self?.menuEditor.showDefaultMenu()
            self?.placeStarterMenu()
        }
        // What the Marketplace row still downloads goes with its step.
        welcomeGuide.onLeave = { [weak self] left in
            guard let self, left == .addPlugin, welcomeGuide.step != .officialPlugins else { return }
            officialPlugins.cancel()
        }
        welcomeGuide.onComplete = { [weak self] in self?.selectPage(.menu) }
        // The Library bumps its token after each install, update or removal.
        pluginUpdates.observeInstalledPlugins(menuEditor.$refreshToken.dropFirst())
        // Authority decides Menu Item availability, so a change of it has to
        // recompute the Slots.
        privacy.onAuthorityChanged = { [weak menuEditor] in menuEditor?.refreshMenuSlots() }
        // So does the save folder, while the settings save.
        screenshots.onChange = { [weak self] in
            self?.menuEditor.refreshMenuSlots()
            self?.onScreenshotSettingsChanged?()
        }
        menuEditor.onMenuItemPlaced = { [weak self] pluginID, actions in
            self?.remindOfMissingAccess(for: actions, of: pluginID)
        }
        menuEditor.onPluginUpdate = { [weak pluginUpdates] candidate, previous, error in
            pluginUpdates?.recordApplication(of: candidate, replacing: previous, error: error)
        }
        privacy.onAgreementFailed = { [undo] manifest, error in
            undo.tell(localized("\(manifest.name) was not allowed"), detail: localizedFailure(error))
        }
    }

    /// The Settings page that was open when Spinnet reopened itself.
    static let relaunchPageKey = "settings.relaunch-page"

    /// Shows what this launch owes the user: Settings on the page a relaunch
    /// left open, with its Welcome Guide step, or the Welcome Guide when it
    /// has never been completed or skipped and no Plugin is installed.
    /// Returns whether Settings should show.
    @discardableResult
    func openAtLaunch() -> Bool {
        let relaunchPage = defaults.string(forKey: Self.relaunchPageKey).flatMap(SettingsPage.init(rawValue:))
        defaults.removeObject(forKey: Self.relaunchPageKey)
        if let relaunchPage { selectPage(relaunchPage) }
        welcomeGuide.openAtLaunchIfNeeded()
        return relaunchPage != nil || welcomeGuide.isPresented
    }

    /// The guide's Continue. The Official Plugins step first installs what is
    /// checked and goes on once that is done.
    func continueWelcomeGuide() {
        if welcomeGuide.step == .officialPlugins, officialPlugins.canInstallSelected { officialPlugins.installSelected() }
        else { welcomeGuide.next() }
    }

    /// The Official Plugins step offers the Starter Menu while the default
    /// Menu has no Menu Item and a Plugin of it is installed or chosen.
    var offersStarterMenu: Bool {
        editor.configuration.menu.slots.allSatisfy { $0.item == nil }
            && OfficialPlugin.starterMenu.contains(where: officialPlugins.isWanted)
    }

    /// Places the Starter Menu, unless the user chose an empty Menu or the
    /// default Menu held Menu Items when the guide opened. A Plugin that
    /// failed and was retried joins the ones already placed.
    private func placeStarterMenu() {
        guard welcomeGuide.menuStart == .starterMenu, offersStarterMenu || placedStarterMenu else { return }
        let onMenu = Set(welcomeGuideSlotPlugins.compactMap { $0 })
        if menuEditor.fillEmptySlots(withPresetsOf: OfficialPlugin.starterMenu.filter { !onMenu.contains($0) }) > 0 {
            placedStarterMenu = true
        }
    }

    /// The Plugin of each default Menu Slot's Primary Action.
    private var welcomeGuideSlotPlugins: [PluginID?] {
        let configuration = editor.configuration
        let plugins = Dictionary(configuration.actions.map { ($0.id, $0.pluginID) }, uniquingKeysWith: { first, _ in first })
        return configuration.menu.slots.map { $0.item.flatMap { plugins[$0.primaryActionID] } }
    }

    /// The default Menu as the guide's practice reads it.
    var welcomeGuideMenu: WelcomeGuideMenu {
        let plugins = welcomeGuideSlotPlugins
        return WelcomeGuideMenu(slotCount: plugins.count,
                                copySlot: plugins.firstIndex(of: OfficialPlugin.copySelectedText),
                                pasteSlot: plugins.firstIndex(of: OfficialPlugin.paste),
                                openLinkSlot: plugins.firstIndex(of: OfficialPlugin.smartJump),
                                isEmpty: editor.configuration.menu.slots.allSatisfy { $0.item == nil })
    }

    /// Puts an installed Plugin on the default Menu where the user let it go
    /// in the guide, or without a Slot into the first empty one.
    @discardableResult
    func addToMenuInWelcomeGuide(_ pluginID: PluginID, at slot: Int? = nil) -> Bool {
        let slots = editor.configuration.menu.slots
        if let slot = slot ?? slots.firstIndex(where: { $0.item == nil }) {
            guard slots.indices.contains(slot), slots[slot].item == nil else { return false }
            return menuEditor.placePreset(pluginID: pluginID.rawValue, at: slot)
        }
        return slots.count < 12 && menuEditor.insertPreset(pluginID: pluginID.rawValue, at: slots.count)
    }

    /// The Menu on the guide's stage: the default Menu once it holds Menu
    /// Items, else what the guide would place there.
    var welcomeGuideStageSlots: [EditorMenuSlot] {
        let current = menuEditor.editorSlots
        // The Add a Plugin step's Menu is the real one, empty or not.
        guard current.allSatisfy(\.presentation.isEmpty), welcomeGuide.step != .addPlugin else { return current }
        var plugins = OfficialPlugin.all.filter(\.inStarterMenu)
        if welcomeGuide.step == .officialPlugins || welcomeGuide.step == .tryIt {
            plugins = welcomeGuide.menuStart == .empty ? [] : plugins.filter { officialPlugins.isWanted($0.id) }
        }
        return current.enumerated().map { index, slot in
            guard index < plugins.count, let presentation = welcomeGuideSlot(for: plugins[index]) else { return slot }
            return EditorMenuSlot(id: slot.id, presentation: presentation)
        }
    }

    /// The Menu Item the Plugin would have, dimmed on the System Permissions
    /// step while it waits for one.
    private func welcomeGuideSlot(for plugin: OfficialPlugin) -> MenuSlotPresentation? {
        let installed = menuEditor.presetPreview(pluginID: plugin.id.rawValue)
        guard let icon = installed?.icon ?? plugin.symbolName.map(MenuItemIcon.init(symbolName:)) else { return nil }
        var availability = ActionAvailability.available
        if welcomeGuide.step == .systemPermissions, let permission = plugin.systemPermission, !privacy.isGranted(permission) {
            availability = .unavailable(permission == .screenRecording ? .screenRecordingDenied : .systemPermissionDenied)
        }
        return RadialMenuView.previewSlot(title: installed?.title ?? plugin.title, icon: icon, availability: availability)
    }

    /// The Host opened the Menu for the user.
    func menuDidOpen() {
        if welcomeGuide.isPresented { welcomeGuide.practice.menuDidOpen() }
    }

    /// The user chose an Action on the Menu, and it is about to run.
    func actionWillRun(of pluginID: PluginID) {
        if welcomeGuide.isPresented { welcomeGuide.practice.actionWillRun(of: pluginID) }
    }

    /// General's Open Welcome Guide, available whatever is installed.
    func openWelcomeGuide() {
        welcomeGuide.open()
    }

    /// Spinnet is quitting. When it reopens itself with Settings open, such
    /// as for Screen Recording, the next launch shows the same page and
    /// Welcome Guide step; an ordinary quit leaves nothing to restore.
    func prepareToQuit(reopeningSettings: Bool = false) {
        if reopeningSettings {
            defaults.set(page.rawValue, forKey: Self.relaunchPageKey)
            welcomeGuide.rememberStepForNextLaunch()
        }
        isQuitting = true
    }

    func cancelQuit() {
        defaults.removeObject(forKey: Self.relaunchPageKey)
        welcomeGuide.forgetStepForNextLaunch()
        isQuitting = false
    }

    /// Persist a sheet draft before changing editor state, Undo or presentation.
    func saveMenuItem(_ draft: MenuItemSaveDraft) throws {
        let previous = editor.configuration
        let setup = menuEditor.pendingPresetSetup
        try ConfigurationSave.perform(
            pluginID: draft.pluginID, secrets: draft.secrets, credentialStore: credentialStore,
            consent: draft.consent, allowedHosts: draft.allowedHosts,
            values: .init(write: { try self.menuEditor.persistConfiguration?(draft.configuration) },
                          restore: { try self.menuEditor.persistConfiguration?(previous) }),
            commitConsent: { [privacy] in try privacy.approveEndpointConsent($0, allowedHosts: $1) }
        )
        if let setup { menuEditor.savePresetSetup(draft.configuration, for: setup) }
        else { menuEditor.saveMenuItemConfiguration(draft.configuration) }
    }

    /// What Spinnet keeps for the Plugin and removing it could keep.
    func keptData(of pluginID: PluginID) -> PluginKeptData {
        PluginKeptData(hasSettings: pluginSettingsStore.map { !$0.values(for: pluginID).isEmpty } ?? false,
                       credentialCount: credentialStore?.secretCount(for: pluginID) ?? 0,
                       bytes: pluginStorage?.usage(of: pluginID) ?? 0,
                       addedHosts: editor.installedPlugins.manifest(pluginID).map(privacy.addedHTTPSHosts) ?? [])
    }

    /// Whether Plugin Settings have anything to show for the Plugin.
    func hasPluginSettings(_ manifest: PluginManifest) -> Bool {
        manifest.hasSettings || manifest.capturesScreen || !manifest.externalAppConnections.isEmpty
    }

    /// Opens what the user can do about the Plugin: allow what it still waits
    /// for, change its settings, or read its details where it has none.
    func showPluginSettings(_ pluginID: PluginID) {
        guard let manifest = editor.installedPlugins.manifest(pluginID) else { return }
        if !privacy.missingAccess(of: manifest).isEmpty { privacy.reviewAccess(of: pluginID) }
        else if hasPluginSettings(manifest) { privacy.showPluginSettings(pluginID) }
        else { showPluginDetails(pluginID) }
    }

    /// Opens the Plugin's details in the Library.
    func showPluginDetails(_ pluginID: PluginID) {
        selectPage(.menu)
        guard page == .menu else { return }
        pluginsPanelTab = .library
        requestedPluginDetails = pluginID
    }

    func pluginDetailsShown() {
        guard requestedPluginDetails != nil else { return }
        requestedPluginDetails = nil
    }

    /// The settings section for a Plugin that declares settings.
    func pluginSettingsModel(for manifest: PluginManifest) -> PluginSettingsModel? {
        guard manifest.hasSettings, let store = pluginSettingsStore else { return nil }
        if let open = openPluginSettings, open.manifest == manifest { return open }
        let model = PluginSettingsModel(
            manifest: manifest, store: store, credentialStore: credentialStore,
            approveConsent: { [privacy] in try privacy.approveEndpointConsent($0, allowedHosts: $1) },
            forgetConsent: { [privacy] in try privacy.removeAddedHTTPSHosts($0, for: manifest) },
            consent: { [privacy] in privacy.endpointConsent(for: manifest, settings: $0) },
            onSaved: { [weak self] in
                self?.menuEditor.refreshMenuSlots()
                self?.onPluginSettingsChanged?()
                self?.pluginData.measure(manifest)
            }
        )
        openPluginSettings = model
        return model
    }

    /// The same check from the start: one whose Plugin lost the user's
    /// agreement in between cannot go on.
    func renewConnectionSettings(for manifest: PluginManifest) -> ExternalAppConnectionsModel? {
        guard !manifest.externalAppConnections.isEmpty else { return nil }
        openConnections?.close()
        openConnections = privacy.connectionSettings?(manifest.id)
        return openConnections
    }

    /// Adding a Menu Item never waits for access; what is missing is said
    /// afterwards, once, with the way to allow it. The Slot stays marked.
    private func remindOfMissingAccess(for actions: [ActionConfiguration], of pluginID: PluginID) {
        guard let manifest = editor.installedPlugins.manifest(pluginID) else { return }
        let missing = MenuItemAccessReminder(manifest: manifest, actions: actions, privacy: privacy)
        let used = Set(actions.map(\.commandID))
        let connections = privacy.connectionSettings?(pluginID)
        let connected = Set(manifest.externalAppConnections.filter { !used.isDisjoint(with: $0.commandIDs) }.map(\.bundleID))
        let scripted = Set(used.flatMap { manifest.scripts(for: $0) }.map(\.bundleID)).subtracting(connected)
        guard !scripted.isEmpty || !connected.isEmpty else {
            accessReview = nil
            remind(missing)
            return
        }
        let revision = UUID()
        accessReview = revision
        let finish = { [weak self, automationDenied] (unconnected: [String]) in
            DispatchQueue.global(qos: .userInitiated).async {
                let denied = scripted.filter(automationDenied)
                DispatchQueue.main.async {
                    guard let self, self.accessReview == revision else { return }
                    self.accessReview = nil
                    var missing = missing
                    missing.connections = unconnected
                    missing.automation = (manifest.scope(for: .controlExternalApp)?.externalApps ?? [])
                        .filter { denied.contains($0.bundleID) }.map(\.displayName)
                    self.remind(missing)
                }
            }
        }
        guard let connections, !connected.isEmpty else { return finish([]) }
        connections.refresh { rows in
            finish(rows.filter { connected.contains($0.id) && [.permissionNeeded, .permissionDenied].contains($0.status) }
                .map(\.check.app.displayName))
            connections.close()
        }
    }

    private func remind(_ missing: MenuItemAccessReminder) {
        guard let next = missing.next else { return }
        undo.suggest(next.title(pluginName: missing.pluginName), action: next.action) { [weak self] in
            guard let self else { return }
            switch next {
            case .connect: showPluginSettings(missing.pluginID)
            case .allow(let permission): privacy.performAction(for: permission, openURL: openURL)
            case .control: if let url = MenuItemAccessReminder.automationSettingsURL { _ = openURL(url) }
            }
        }
    }

    /// Goes where what the marked Slot misses can be allowed.
    func allowAccess(forSlotAt index: Int) {
        guard menuEditor.menuSlots.indices.contains(index), let missing = menuEditor.menuSlots[index].item?.missingAccess,
              let action = editor.configuration.actions.first(where: { $0.id == missing.action }) else { return }
        switch missing.reason {
        case .systemPermissionDenied: privacy.performAction(for: .accessibility, openURL: openURL)
        case .screenRecordingDenied: privacy.performAction(for: .screenRecording, openURL: openURL)
        default: showPluginSettings(action.pluginID)
        }
    }

    func closePluginSettings() {
        openConnections?.close()
        openConnections = nil
        privacy.pluginSettingsManifest = nil
        openPluginSettings = nil
    }

    func selectPage(_ page: SettingsPage) {
        guard menuEditor.editingMenuIndex == nil, SettingsPage.allCases.contains(page) else { return }
        if page.showsEditorMode {
            menuEditor.refreshMenuSlots()
        }
        self.page = page
        // Composition edits belong to the Menu page only.
        menuEditor.acceptsEdits = page == .menu
    }

    var accessibleNames: [String] {
        var names = SettingsPage.allCases.map(\.title)
        if page.showsEditorMode { names.append(localized("Editor Mode")) }
        names.append(contentsOf: page.contentAccessibilityNames(metadata: metadata))
        if page == .menu {
            names.append(localized("Trackpad: \(trigger.trackpadTrigger.displayName)"))
            names.append(contentsOf: trigger.trackpadConflicts.map(\.guidance))
            let presets = editor.installedPlugins.menuItemPresets
            names.append(contentsOf: presets.map(\.localizedAccessibilityLabel))
            let slots = menuEditor.editedSlots
            let selectedSlotIsEmpty = slots.indices.contains(menuEditor.selectedMenuIndex)
                && slots[menuEditor.selectedMenuIndex].item == nil
            if selectedSlotIsEmpty {
                for preset in presets {
                    names.append(localized("Add \(preset.name) to selected Slot"))
                }
            }
            for (index, slot) in slots.enumerated()
                where slot.item != nil {
                names.append(localized("Edit Menu Item in Slot \(index + 1)"))
            }
            names.append(contentsOf: [
                menuEditor.deleteSlotLabel,
                localized("Undo Slot edit"),
                localized("Redo Slot edit")
            ])
        } else if page == .general {
            names.append(contentsOf: launchAtLogin.accessibleNames)
            names.append(contentsOf: InterfaceLanguageRow.accessibleNames(for: interfaceLanguage))
            names.append(MenuOpeningDelayRow.accessibleName(for: trigger.mouseOpeningDelay))
            if trigger.trackpadTrigger != .off {
                names.append(TrackpadOpeningDelayRow.accessibleName(for: trigger.trackpadOpeningDelay))
            }
            if let note = MenuOpeningDelayRow.shortcutNote(trigger: trigger,
                                                           accessibilityGranted: privacy.accessibilityPermissionGranted) {
                names.append(note)
            }
            names.append(contentsOf: pluginUpdates.accessibleNames)
            names.append(contentsOf: spinnetUpdates.accessibleNames)
            #if DEBUG
            if developerTools != nil { names.append(contentsOf: DeveloperSettingsSection.accessibleNames) }
            #endif
        } else if page == .privacyAndPermissions {
            names.append(localized("Collect what you copy"))
            if clipboardHistory.collectionEnabled || clipboardHistory.entryCount > 0 { names.append(localized("Keep entries for")) }
            if clipboardHistory.collectionEnabled { names.append(localized("Never collect from")) }
        } else if page == .about {
            names.append(contentsOf: activation.accessibleNames)
        }
        if welcomeGuide.isPresented {
            names.append(contentsOf: welcomeGuideAccessibleNames)
        }
        return names
    }

}

/// The Settings stage drawn once, blurred and saturated as the boards'
/// key glass sees it (`blur(24px) saturate(1.7)`), for the Editor Mode Menu
/// to draw behind its keys. Kept per size and appearance.
final class StageBackdrop {
    @MainActor
    func image(for size: CGSize, dark: Bool) -> CGImage? {
        SettingsStagePainter.image(size: size, scale: NSScreen.main?.backingScaleFactor ?? 2, dark: dark,
                                   blur: 24, saturation: 1.7)
    }
}
