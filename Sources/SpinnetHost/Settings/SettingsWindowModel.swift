import AppKit
import Combine
import SpinnetCore

struct PendingPresetSetup: Equatable {
    let pluginID: PluginID
    let slotIndex: Int
    let replacing: Bool
    var addedSlot: AddedSlot? = nil

    struct AddedSlot: Equatable {
        let id: UUID
        let selectedBefore: Int
    }
}

final class SettingsWindowModel: ObservableObject {

    let editor: HostConfigurationEditor
    let metadata: ApplicationMetadata
    let activation: ActivationModel

    @Published var page: SettingsPage = .menu
    @Published var isOpenMenuPanelOpen = false
    @Published var pluginsPanelTab: PluginLibraryPresentation.Tab = .library
    @Published private(set) var requestedPluginDetails: PluginID?
    /// True while Spinnet quits. The window then shows no content, which
    /// takes down every sheet and alert in it: AppKit refuses to quit while a
    /// sheet is attached. Each keeps its own state for a cancelled quit.
    @Published private(set) var isQuitting = false
    #if DEBUG
    @Published var developerTools: DeveloperTools?
    #endif

    let launchAtLogin: LaunchAtLoginModel
    let interfaceLanguage: InterfaceLanguageModel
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
    let menuEditor: MenuEditorModel
    let pluginInstaller: PluginInstaller
    let clipboardHistory: ClipboardHistorySettingsModel
    let privacy: PrivacyPermissionsModel
    let trigger: MenuTriggerModel
    let appearance: MenuAppearanceModel
    let screenshots: ScreenshotSettingsModel
    let pluginUpdates: PluginUpdatesModel
    let spinnetUpdates: SpinnetUpdatesModel
    let welcomeGuide: WelcomeGuideModel
    let officialPlugins: OfficialPluginInstallModel
    let pluginRepositories: PluginRepositoryModel
    let pluginData: PluginDataManagementModel
    let configurationTransfer: ConfigurationTransferModel
    let undo = HostUndoPresenter()

    var onScreenshotSettingsChanged: (() -> Void)?
    var pluginSettingsStore: PluginSettingsStore? { didSet { pluginInstaller.pluginSettings = pluginSettingsStore } }
    var onPluginSettingsChanged: (() -> Void)?
    private var openPluginSettings: PluginSettingsModel?
    private var openConnections: ExternalAppConnectionsModel?
    private(set) var accessReview: UUID?
    var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    /// Whether macOS was told not to let Spinnet control the App. It may wait
    /// for the App, so it is never asked on the main thread.
    var automationDenied: (String) -> Bool = { _ in false }
    var pluginStorage: PluginStorage?
    var onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    var credentialStore: PluginCredentialStore?
    private let defaults: UserDefaults
    var isMenuOpen: () -> Bool = { false }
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
        configurationTransfer = ConfigurationTransferModel(defaults: defaults)
        self.interfaceLanguage = interfaceLanguage ?? InterfaceLanguageModel(defaults: defaults)
        showsStatusItem = defaults.object(forKey: Self.showsStatusItemKey) as? Bool ?? true
        endedTaskRetention = Self.savedEndedTaskRetention(defaults)
        menuEditor = MenuEditorModel(editor: editor)
        pluginInstaller = PluginInstaller(menuEditor: menuEditor)
        privacy = PrivacyPermissionsModel(
            grantStore: capabilityGrantStore,
            manifests: { [editor] in editor.installedPlugins.manifests },
            accessibilityPermissionCheck: accessibilityPermissionCheck,
            defaults: defaults
        )
        trigger = MenuTriggerModel(defaults: defaults, conflictCheck: mouseInputConflictCheck,
                                   trackpadConflictCheck: trackpadConflictCheck)
        appearance = MenuAppearanceModel(defaults: defaults)
        clipboardHistory = ClipboardHistorySettingsModel(store: clipboardHistoryStore, defaults: defaults)
        screenshots = ScreenshotSettingsModel(defaults: defaults)
        pluginData = PluginDataManagementModel(manifests: { [editor] in editor.installedPlugins.manifests },
                                               refused: { [editor] in editor.installedPlugins.refusedPlugins })
        pluginData.undo = undo
        configurationTransfer.undo = undo
        menuEditor.undo = undo
        appearance.undoPresenter = undo
        clipboardHistory.undo = undo
        pluginData.packageRoot = { [editor] in editor.installedPlugins.packageRoot($0) }
        pluginUpdates = PluginUpdatesModel(installed: { [editor] in editor.installedPlugins.allInstalled }, defaults: defaults)
        pluginUpdates.startUpdate = { [weak pluginInstaller] in pluginInstaller?.installUpdate($0, agreed: $1) }
        spinnetUpdates = SpinnetUpdatesModel(defaults: defaults)
        welcomeGuide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { [editor] in
            !editor.installedPlugins.isEmpty
        })
        officialPlugins = OfficialPluginInstallModel(installer: pluginInstaller)
        pluginRepositories = PluginRepositoryModel(defaults: defaults, installer: pluginInstaller)
        configurationTransfer.hasSecret = { [weak self] in self?.credentialStore?.hasSecret(for: $0, reference: $1) ?? false }
        configurationTransfer.kept = { [weak self] in self?.keptOnThisMac(with: $0) ?? KeptOnThisMac() }
        // The imported configuration is a finished one.
        configurationTransfer.willImport = { [weak welcomeGuide] in
            if welcomeGuide?.isPresented == true { welcomeGuide?.skip() }
        }
        pluginData.afterClear = { [weak self, weak menuEditor] in
            self?.openPluginSettings?.reload()
            menuEditor?.refreshMenuSlots()
        }
        pluginData.removeAddedHost = { [weak privacy] in try privacy?.removeAddedHTTPSHosts([$0], for: $1) }
        pluginData.addHost = { [weak privacy] in try privacy?.addHTTPSHosts([$0], for: $1) }
        pluginInstaller.keptData = { [weak self] in self?.keptData(of: $0) ?? PluginKeptData() }
        pluginData.retainedPluginData = { [weak pluginInstaller] in try pluginInstaller?.retainedData() ?? [] }
        pluginData.clearPluginData = { [weak pluginInstaller] in try pluginInstaller?.clearData(of: $0) }
        privacy.agreeToPlugin = { [weak pluginInstaller] in try pluginInstaller?.agree(to: $0) }
        pluginData.keptData = { [weak self] in self?.keptData(of: $0) ?? PluginKeptData() }
        welcomeGuide.onOpen = { [weak self] in
            self?.placedStarterMenu = false
            self?.officialPlugins.reset()
        }
        welcomeGuide.onClose = { [weak officialPlugins] in officialPlugins?.cancel() }
        officialPlugins.onInstalled = { [weak welcomeGuide] in
            guard let welcomeGuide, welcomeGuide.isPresented, welcomeGuide.step == .officialPlugins else { return }
            welcomeGuide.next()
        }
        welcomeGuide.onMenuNeeded = { [weak self] in
            self?.menuEditor.showDefaultMenu()
            self?.placeStarterMenu()
        }
        welcomeGuide.onLeave = { [weak self] left in
            guard let self, left == .addPlugin, welcomeGuide.step != .officialPlugins else { return }
            officialPlugins.cancel()
        }
        welcomeGuide.onComplete = { [weak self] in self?.selectPage(.menu) }
        pluginUpdates.observeInstalledPlugins(pluginInstaller.$revision.dropFirst())
        privacy.onAuthorityChanged = { [weak menuEditor] in menuEditor?.refreshMenuSlots() }
        screenshots.onChange = { [weak self] in
            self?.menuEditor.refreshMenuSlots()
            self?.onScreenshotSettingsChanged?()
        }
        menuEditor.onMenuItemPlaced = { [weak self] pluginID, actions in
            self?.remindOfMissingAccess(for: actions, of: pluginID)
        }
        pluginInstaller.onUpdate = { [weak pluginUpdates] candidate, previous, outcome in
            pluginUpdates?.recordApplication(of: candidate, replacing: previous, outcome)
        }
        privacy.onAgreementFailed = { [undo] manifest, error in
            undo.tell(localized("\(manifest.name) was not allowed"), detail: localizedFailure(error))
        }
    }

    static let relaunchPageKey = "settings.relaunch-page"

    @discardableResult
    func openAtLaunch() -> Bool {
        let relaunchPage = defaults.string(forKey: Self.relaunchPageKey).flatMap(SettingsPage.init(rawValue:))
        defaults.removeObject(forKey: Self.relaunchPageKey)
        if let relaunchPage { selectPage(relaunchPage) }
        welcomeGuide.openAtLaunchIfNeeded()
        return relaunchPage != nil || welcomeGuide.isPresented
    }

    func continueWelcomeGuide() {
        if welcomeGuide.step == .officialPlugins, officialPlugins.canInstallSelected { officialPlugins.installSelected() }
        else { welcomeGuide.next() }
    }

    var offersStarterMenu: Bool {
        editor.configuration.menu.slots.allSatisfy { $0.item == nil }
            && OfficialPlugin.starterMenu.contains(where: officialPlugins.isWanted)
    }

    private func placeStarterMenu() {
        guard welcomeGuide.menuStart == .starterMenu, offersStarterMenu || placedStarterMenu else { return }
        let onMenu = Set(welcomeGuideSlotPlugins.compactMap { $0 })
        if menuEditor.fillEmptySlots(withPresetsOf: OfficialPlugin.starterMenu.filter { !onMenu.contains($0) }) > 0 {
            placedStarterMenu = true
        }
    }

    private var welcomeGuideSlotPlugins: [PluginID?] {
        let configuration = editor.configuration
        let plugins = Dictionary(configuration.actions.map { ($0.id, $0.pluginID) }, uniquingKeysWith: { first, _ in first })
        return configuration.menu.slots.map { $0.item.flatMap { plugins[$0.primaryActionID] } }
    }

    var welcomeGuideMenu: WelcomeGuideMenu {
        let plugins = welcomeGuideSlotPlugins
        return WelcomeGuideMenu(slotCount: plugins.count,
                                copySlot: plugins.firstIndex(of: OfficialPlugin.copySelectedText),
                                pasteSlot: plugins.firstIndex(of: OfficialPlugin.paste),
                                openLinkSlot: plugins.firstIndex(of: OfficialPlugin.smartJump),
                                isEmpty: editor.configuration.menu.slots.allSatisfy { $0.item == nil })
    }

    @discardableResult
    func addToMenuInWelcomeGuide(_ pluginID: PluginID, at slot: Int? = nil) -> Bool {
        let slots = editor.configuration.menu.slots
        if let slot = slot ?? slots.firstIndex(where: { $0.item == nil }) {
            guard slots.indices.contains(slot), slots[slot].item == nil else { return false }
            return menuEditor.placePreset(pluginID: pluginID.rawValue, at: slot)
        }
        return slots.count < MenuConfiguration.maximumSlotCount && menuEditor.insertPreset(pluginID: pluginID.rawValue, at: slots.count)
    }

    var welcomeGuideStageSlots: [EditorMenuSlot] {
        let current = menuEditor.editorSlots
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

    private func welcomeGuideSlot(for plugin: OfficialPlugin) -> MenuSlotPresentation? {
        let installed = menuEditor.presetPreview(pluginID: plugin.id.rawValue)
        guard let icon = installed?.icon ?? plugin.symbolName.map(MenuItemIcon.init(symbolName:)) else { return nil }
        var availability = ActionAvailability.available
        if welcomeGuide.step == .systemPermissions, let permission = plugin.systemPermission, !privacy.isGranted(permission) {
            availability = .unavailable(permission == .screenRecording ? .screenRecordingDenied : .systemPermissionDenied)
        }
        return RadialMenuView.previewSlot(title: installed?.title ?? plugin.title, icon: icon, availability: availability)
    }

    func menuDidOpen() {
        if welcomeGuide.isPresented { welcomeGuide.practice.menuDidOpen() }
    }

    func actionWillRun(of pluginID: PluginID) {
        if welcomeGuide.isPresented { welcomeGuide.practice.actionWillRun(of: pluginID) }
    }

    func openWelcomeGuide() {
        welcomeGuide.open()
    }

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

    private func keptOnThisMac(with plugins: [PluginManifest]) -> KeptOnThisMac {
        clipboardHistory.refreshEntryCount()
        let pluginIDs = Set((plugins + editor.installedPlugins.manifests).map(\.id))
        var isActivated = false
        if case .activated = activation.state { isActivated = true }
        return KeptOnThisMac(clipboardEntries: clipboardHistory.entryCount,
                             credentials: pluginIDs.reduce(0) { $0 + (credentialStore?.secretCount(for: $1) ?? 0) },
                             isActivated: isActivated)
    }

    func keptData(of pluginID: PluginID) -> PluginKeptData {
        PluginKeptData(hasSettings: pluginSettingsStore.map { !$0.values(for: pluginID).isEmpty } ?? false,
                       credentialCount: credentialStore?.secretCount(for: pluginID) ?? 0,
                       bytes: pluginStorage?.usage(of: pluginID) ?? 0,
                       addedHosts: editor.installedPlugins.manifest(pluginID).map(privacy.addedHTTPSHosts) ?? [])
    }

    func hasPluginSettings(_ manifest: PluginManifest) -> Bool {
        manifest.hasSettings || manifest.capturesScreen || !manifest.externalAppConnections.isEmpty
    }

    func showPluginSettings(_ pluginID: PluginID) {
        guard let manifest = editor.installedPlugins.manifest(pluginID) else { return }
        if !privacy.missingAccess(of: manifest).isEmpty { privacy.reviewAccess(of: pluginID) }
        else if hasPluginSettings(manifest) { privacy.showPluginSettings(pluginID) }
        else { showPluginDetails(pluginID) }
    }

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
        menuEditor.acceptsEdits = page == .menu
    }
}
