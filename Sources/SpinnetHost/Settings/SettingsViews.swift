import AppKit
import SpinnetWindowing
import Darwin
import SwiftUI
import SpinnetCore
import UniformTypeIdentifiers

struct PendingPresetReplacement: Equatable {
    let pluginID: PluginID
    let slotIndex: Int
}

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
    @Published var pluginsPanelTab: MenuEditorView.Tab = .library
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
    /// Privacy & Permissions owns System Permission status, Capability
    /// decisions, and the consent sheet.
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
    let spinnetReleases: SpinnetReleaseChecksModel
    /// The first-run Welcome Guide, also reopened from General.
    let welcomeGuide: WelcomeGuideModel
    /// The Welcome Guide's checklist of Official Plugins.
    let officialPlugins: OfficialPluginInstallModel
    /// The Library's browser for public GitHub Plugin repositories.
    let pluginRepositories: PluginRepositoryModel
    let pluginData: PluginDataManagementModel
    var pluginInstallationSource: (PluginID) -> PluginInstallationSource = { _ in .unknown }

    var onConfigurationChanged: ((HostConfiguration) -> Void)?
    var onScreenshotSettingsChanged: (() -> Void)?
    /// Where Plugin Settings are kept, and who hears that they changed.
    var pluginSettingsStore: PluginSettingsStore?
    var onPluginSettingsChanged: (() -> Void)?
    /// The settings section of the open Plugin Settings sheet, kept while it
    /// is open so edits survive a redraw.
    private var openPluginSettings: PluginSettingsModel?
    private var openConnections: ExternalAppConnectionsModel?
    private var pendingConnectionPlacement: (id: UUID, pluginID: PluginID, completion: (Bool) -> Void)?
    private var completedConnectionPlacement: (() -> Void)?
    var connectionSetupRequired: Bool { pendingConnectionPlacement != nil }
    /// Where Plugins keep their Plugin Storage, shown and cleared per Plugin.
    var pluginStorage: PluginStorage?
    private var openPluginStorage: PluginStorageModel?
    var onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    /// Where Configuration Sheets keep secrets typed into credential fields.
    var credentialStore: PluginCredentialStore?
    private let defaults: UserDefaults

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
        // A refused Plugin can be updated too, to a version this Host runs.
        pluginUpdates = PluginUpdatesModel(manifests: { [editor] in
            let installed = editor.installedPlugins
            return installed.manifests + installed.refusedPlugins.compactMap(\.manifest)
        }, defaults: defaults)
        pluginUpdates.startUpdate = { [weak menuEditor] in menuEditor?.installPluginUpdate($0) }
        spinnetReleases = SpinnetReleaseChecksModel(defaults: defaults)
        // A Refused Plugin is installed too.
        welcomeGuide = WelcomeGuideModel(defaults: defaults, hasInstalledPlugins: { [editor] in
            !editor.installedPlugins.isEmpty
        })
        let isInstalled: (PluginID) -> Bool = { [editor] in editor.installedPlugins.isInstalled($0) }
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
        pluginData.afterClear = { [weak privacy, weak menuEditor] in
            privacy?.refreshCapabilityGrants()
            menuEditor?.refreshMenuSlots()
        }
        welcomeGuide.onOpen = { [weak officialPlugins] in officialPlugins?.reset() }
        welcomeGuide.hasInstallsUnderWay = { [weak officialPlugins] in officialPlugins?.hasInstallsUnderWay ?? false }
        // The guide's permission step stood in for the first-run banner.
        welcomeGuide.onComplete = { [weak self] in
            guard let self else { return }
            privacy.dismissPermissionGuide()
            if offersStarterMenu, welcomeGuide.menuStart == .starterMenu {
                menuEditor.fillEmptySlots(withPresetsOf: OfficialPlugin.starterMenu)
            }
            selectPage(.menu)
        }
        // The Library bumps its token after each install, update or removal.
        pluginUpdates.observeInstalledPlugins(menuEditor.$refreshToken.dropFirst())
        // Authority decides Menu Item availability, so a grant or permission
        // change has to recompute the Slots.
        privacy.onAuthorityChanged = { [weak menuEditor] in menuEditor?.refreshMenuSlots() }
        // So does the save folder, while the settings save.
        screenshots.onChange = { [weak self] in
            self?.menuEditor.refreshMenuSlots()
            self?.onScreenshotSettingsChanged?()
        }
        menuEditor.preparePluginConnections = { [weak self] pluginID, completion in
            self?.prepareConnections(for: pluginID, completion: completion) ?? false
        }
        menuEditor.onPluginUpdate = { [weak pluginUpdates] candidate, previous, error in
            pluginUpdates?.recordApplication(of: candidate, replacing: previous, error: error)
        }
        menuEditor.refreshPluginAccess = { [weak privacy] in privacy?.refreshCapabilityGrants() }
        // Allowing an install is the user's decision on the access it asked for.
        menuEditor.grantRequestedAccess = { [weak privacy] manifest, requested in
            privacy?.grantRequestedAccess(manifest, requested)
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

    /// The guide's Continue: on the Official Plugins step it also installs
    /// what is checked.
    func continueWelcomeGuide() {
        if welcomeGuide.step == .officialPlugins { officialPlugins.installSelected() }
        welcomeGuide.next()
    }

    /// The finish step offers the Starter Menu when the user chose to install
    /// a Plugin of it in this guide and the default Menu has no Menu Item.
    var offersStarterMenu: Bool {
        !officialPlugins.started.isDisjoint(with: OfficialPlugin.starterMenu)
            && editor.configuration.menu.slots.allSatisfy { $0.item == nil }
    }

    /// General's Open Welcome Guide…, available whatever is installed.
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

    /// The settings section for a Plugin that declares settings.
    func pluginSettingsModel(for manifest: PluginManifest) -> PluginSettingsModel? {
        guard manifest.hasSettings, let store = pluginSettingsStore else { return nil }
        if let open = openPluginSettings, open.manifest == manifest { return open }
        let model = PluginSettingsModel(
            manifest: manifest, store: store, credentialStore: credentialStore,
            approveConsent: { [privacy] in try privacy.approveEndpointConsent($0, allowedHosts: $1) },
            consent: { [privacy] in privacy.endpointConsent(for: manifest, settings: $0) },
            onSaved: { [weak self] in
                self?.menuEditor.refreshMenuSlots()
                self?.onPluginSettingsChanged?()
            }
        )
        openPluginSettings = model
        return model
    }

    func connectionSettingsModel(for manifest: PluginManifest) -> ExternalAppConnectionsModel? {
        guard !manifest.externalAppConnections.isEmpty else { return nil }
        if let openConnections, openConnections.pluginID == manifest.id { return openConnections }
        if let pending = pendingConnectionPlacement, pending.pluginID != manifest.id {
            pending.completion(false)
            pendingConnectionPlacement = nil
        }
        openConnections?.close()
        let model = privacy.connectionSettings?(manifest.id)
        openConnections = model
        return model
    }

    private func prepareConnections(for pluginID: PluginID, completion: @escaping (Bool) -> Void) -> Bool {
        guard let manifest = editor.installedPlugins.manifest(pluginID),
              !manifest.externalAppConnections.isEmpty,
              let model = privacy.connectionSettings?(pluginID) else { return false }
        let presetCommands = Set([manifest.preset.defaultPrimaryCommandID ?? manifest.commands[0].id] + manifest.preset.defaultAlternateCommandIDs)
        guard manifest.externalAppConnections.contains(where: {
            !Set($0.commandIDs).isDisjoint(with: presetCommands)
        }) else { return false }
        model.placementCommandIDs = presetCommands
        pendingConnectionPlacement?.completion(false)
        openConnections?.close()
        let intent = UUID()
        pendingConnectionPlacement = (intent, pluginID, completion)
        openConnections = model
        model.refresh { [weak self, weak model] connected in
            guard let self, let model, self.pendingConnectionPlacement?.id == intent else { return }
            if connected {
                self.pendingConnectionPlacement = nil
                self.openConnections = nil
                model.close()
                completion(model.isConnected)
            } else {
                model.onConnected = { [weak self] in self?.finishPluginSettings() }
                self.privacy.showPluginSettings(pluginID)
            }
        }
        return true
    }

    /// The placement continues from the sheet's dismissal, so a configurable
    /// Preset can safely open its own Configuration Sheet afterwards.
    func finishPluginSettings() {
        if let pending = pendingConnectionPlacement {
            guard let model = openConnections, model.isConnected else { return }
            completedConnectionPlacement = { pending.completion(model.isConnected) }
            pendingConnectionPlacement = nil
        }
        closePluginSettings()
    }

    func pluginSettingsDidDismiss() {
        let completion = completedConnectionPlacement
        completedConnectionPlacement = nil
        completion?()
    }

    /// The Stored Data section, which every Plugin has.
    func pluginStorageModel(for manifest: PluginManifest) -> PluginStorageModel? {
        guard let pluginStorage else { return nil }
        if let open = openPluginStorage, open.pluginID == manifest.id { return open }
        let model = PluginStorageModel(pluginID: manifest.id, storage: pluginStorage)
        openPluginStorage = model
        return model
    }

    func closePluginSettings() {
        pendingConnectionPlacement?.completion(false)
        pendingConnectionPlacement = nil
        openConnections?.close()
        openConnections = nil
        privacy.pluginSettingsManifest = nil
        openPluginSettings = nil
        openPluginStorage = nil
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
            names.append(contentsOf: spinnetReleases.accessibleNames)
            #if DEBUG
            if developerTools != nil { names.append(contentsOf: DeveloperSettingsSection.accessibleNames) }
            #endif
        } else if page == .privacyAndPermissions {
            names.append(contentsOf: [
                localized("Collect Clipboard History"),
                localized("Pause Clipboard History collection"),
                localized("Clipboard retention")
            ])
            names.append(contentsOf: privacy.capabilityGrants.map { grant in
                "\(grant.capability.localizedTitle): \(grant.decision.localizedTitle)"
            })
        } else if page == .about {
            names.append(contentsOf: activation.accessibleNames)
        }
        if welcomeGuide.isPresented {
            names.append(contentsOf: welcomeGuideAccessibleNames)
        } else if privacy.permissionGuidePresented {
            names.append(localized("Spinnet Permissions"))
            names.append(localized("Open Accessibility Settings"))
            names.append(localized("Skip for now"))
        }
        return names
    }

}

struct SettingsRootView: View {
    @ObservedObject var model: SettingsWindowModel
    /// Observed separately: a nested ObservableObject does not republish
    /// through its owner.
    @ObservedObject var appearance: MenuAppearanceModel
    @ObservedObject var trigger: MenuTriggerModel
    @ObservedObject var clipboardHistory: ClipboardHistorySettingsModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @ObservedObject var menuEditor: MenuEditorModel
    @ObservedObject var screenshots: ScreenshotSettingsModel
    @ObservedObject var welcomeGuide: WelcomeGuideModel
    @ObservedObject var pluginRepositories: PluginRepositoryModel
    let openURL: (URL) -> Bool

    init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) {
        self.model = model
        self.menuEditor = model.menuEditor
        self.appearance = model.appearance
        self.trigger = model.trigger
        self.clipboardHistory = model.clipboardHistory
        self.privacy = model.privacy
        self.screenshots = model.screenshots
        self.welcomeGuide = model.welcomeGuide
        self.pluginRepositories = model.pluginRepositories
        self.openURL = openURL
    }
    @FocusState private var focusedPage: SettingsPage?
    /// A Slot drag on the Menu, for the remove well under it.
    @State private var slotDragPhase: RadialMenuView.SlotDragPhase?
    @Environment(\.colorScheme) private var colorScheme
    private let menuPreviewScale = MenuEditorModel.previewScale
    private let menuPreviewCanvasDiameter = MenuEditorModel.previewCanvasDiameter

    var body: some View {
        if model.isQuitting {
            Color(nsColor: .windowBackgroundColor)
        } else {
            // Text Size reaches every view's text; text that sets no font
            // takes the system's 13 at that size.
            content
                .hostFont(size: 13)
                .environment(\.hostTextScale, CGFloat(appearance.textScale))
        }
    }

    /// The Settings window (#143): the sidebar as an inset card with how
    /// the Menu opens at its foot, and the page's title over its stage.
    private var content: some View {
        // Positions from the Settings boards: the sidebar card inset 8, the
        // page title at x 240 over a stage from x 232, y 52, 12 from the
        // window's right and bottom edges.
        HStack(spacing: 0) {
            navigation
                .frame(width: 204)
                .padding(8)
            VStack(alignment: .leading, spacing: 0) {
                Text(model.page.title)
                    .hostFont(size: 15, weight: .bold)
                    .tracking(-0.15)
                    .foregroundStyle(HostStyle.Chrome.label)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, 8)
                    .padding(.top, 16)
                    .frame(height: 52, alignment: .topLeading)
                GeometryReader { stage in
                    HStack(spacing: 0) {
                        if model.page.showsEditorMode {
                            editorMode
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            pageContent
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                    .environment(\.settingsStage, SettingsStageInfo(size: stage.size, soft: !model.page.showsEditorMode))
                }
                .coordinateSpace(name: StageGlass.space)
                .background(SettingsStage(soft: !model.page.showsEditorMode))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.trailing, 12)
                .padding(.bottom, 12)
            }
            .padding(.leading, 12)
        }
        .overlay(alignment: .bottomLeading) { openMenuPanelLayer }
        .background(HostStyle.Chrome.window)
        .ignoresSafeArea()
        .frame(minWidth: 1_280, maxWidth: .infinity, minHeight: 720, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            focusedPage = model.page
            menuEditor.refreshMenuSlots()
        }
        .onChange(of: model.page) { focusedPage = $0 }
        .sheet(isPresented: Binding(
            get: { privacy.pluginSettingsManifest != nil },
            set: { if !$0 { model.closePluginSettings() } }
        ), onDismiss: model.pluginSettingsDidDismiss) {
            if let manifest = privacy.pluginSettingsManifest {
                PluginConsentSheet(privacy: privacy, manifest: manifest,
                                   onDone: model.finishPluginSettings,
                                   onCancel: model.closePluginSettings,
                                   connections: model.connectionSettingsModel(for: manifest),
                                   requiresConnection: model.connectionSetupRequired,
                                   screenshotSettings: manifest.commands.contains { $0.hostCommand?.captureSource != nil } ? screenshots : nil,
                                   pluginSettings: model.pluginSettingsModel(for: manifest),
                                   pluginStorage: model.pluginStorageModel(for: manifest))
            }
        }
        .sheet(item: Binding(
            get: { menuEditor.pendingInstallation },
            set: { if $0 == nil { menuEditor.cancelPendingInstallation() } }
        )) { installation in
            PluginInstallSheet(installation: installation,
                               onCancel: menuEditor.cancelPendingInstallation,
                               onInstall: menuEditor.confirmPendingInstallation)
        }
        .alert(menuEditor.installationResult?.title ?? "", isPresented: Binding(
            get: { menuEditor.installationResult != nil },
            set: { if !$0 { menuEditor.installationResult = nil } }
        )) {
            Button(localized("OK"), role: .cancel) { menuEditor.installationResult = nil }
        } message: {
            Text(menuEditor.installationResult?.message ?? "")
        }
        .alert(menuEditor.deletionTitle, isPresented: Binding(
            get: { menuEditor.slotPendingDeletion != nil },
            set: { if !$0 { menuEditor.cancelSlotDeletion() } }
        )) {
            Button(localized("Cancel"), role: .cancel, action: menuEditor.cancelSlotDeletion)
            Button(localized("Delete Slot"), role: .destructive, action: menuEditor.confirmSlotDeletion)
        } message: {
            Text(menuEditor.deletionMessage)
        }
        .alert(menuEditor.removalTitle, isPresented: Binding(
            get: { menuEditor.pluginPendingRemoval != nil },
            set: { if !$0 { menuEditor.cancelPluginRemoval() } }
        )) {
            Button(localized("Cancel"), role: .cancel, action: menuEditor.cancelPluginRemoval)
            Button(localized("Remove and Keep Data")) { menuEditor.confirmPluginRemoval(keepingData: true) }
            Button(localized("Remove and Delete Data"), role: .destructive) { menuEditor.confirmPluginRemoval(keepingData: false) }
        } message: {
            Text(menuEditor.removalMessage)
        }
        .alert(
            localized("Replace Menu Item in Slot \((menuEditor.presetPendingReplacement?.slotIndex ?? 0) + 1)?"),
            isPresented: presetReplacementAlertBinding
        ) {
            Button(localized("Cancel"), role: .cancel, action: menuEditor.cancelPresetReplacement)
            Button(localized("Replace"), role: .destructive, action: menuEditor.confirmPresetReplacement)
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(menuEditor.replacementMessage)
        }
        .sheet(isPresented: Binding(
            get: { welcomeGuide.isPresented },
            // Closing the sheet any other way counts as skipping it; a quit
            // takes it down without closing it.
            set: { if !$0, welcomeGuide.isPresented, !model.isQuitting { welcomeGuide.skip() } }
        )) {
            WelcomeGuideSheet(guide: welcomeGuide, officialPlugins: model.officialPlugins, privacy: privacy, openURL: openURL,
                              triggerControls: menuTriggerSettings,
                              offersStarterMenu: { model.offersStarterMenu }, continueGuide: model.continueWelcomeGuide)
        }
        .overlay(alignment: .topTrailing) {
            if privacy.permissionGuidePresented, !welcomeGuide.isPresented {
                PermissionGuideBanner(
                    openSettings: openAccessibilitySettings,
                    dismiss: privacy.dismissPermissionGuide
                )
                .padding(16)
            }
        }
    }

    /// The Open Menu panel, as its board places it: over the stage, 12
    /// points right of the sidebar and 8 above the window's bottom edge,
    /// growing out of the sidebar's foot. A click elsewhere or Esc closes it.
    @ViewBuilder private var openMenuPanelLayer: some View {
        if model.isOpenMenuPanelOpen {
            GeometryReader { window in
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { closeTriggerPanel() }
                    .accessibilityHidden(true)
                OpenMenuPanel(trigger: trigger, privacy: privacy, onMouseCaptureChanged: model.onMouseCaptureChanged,
                              openAccessibilitySettings: openAccessibilitySettings,
                              onPointerLeft: {
                                  // Leaving closes it briskly; the panel is not
                                  // what the pointer went for.
                                  withAnimation(HostMotion.settle.animation) { model.isOpenMenuPanelOpen = false }
                              })
                    .background {
                        // The board's glass: what is behind, blurred, under a
                        // near-white veil. The stage is what shows through.
                        StageGlass(stageSize: CGSize(width: max(window.size.width - 244, 1),
                                                     height: max(window.size.height - 64, 1)),
                                   space: "settings-window", stageOrigin: CGPoint(x: 232, y: 52),
                                   cornerRadius: 22, veil: 0.86, blur: 30, soft: !model.page.showsEditorMode)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(HostStyle.Chrome.line(0.12), lineWidth: 0.5))
                    .shadow(color: HostStyle.Chrome.shadow.opacity(0.24), radius: 25, y: 18)
                    .shadow(color: HostStyle.Chrome.shadow.opacity(0.08), radius: 3, y: 2)
                    .padding(.leading, 224)
                    .padding(.bottom, 8)
                    .onExitCommand { closeTriggerPanel() }
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.94, anchor: .bottomLeading).combined(with: .opacity),
                        removal: .scale(scale: 0.97, anchor: .bottomLeading).combined(with: .opacity)))
            }
            }
            .coordinateSpace(name: "settings-window")
        }
    }

    private func closeTriggerPanel() {
        withAnimation(HostMotion.openClose.animation) { model.isOpenMenuPanelOpen = false }
    }

    private var presetReplacementAlertBinding: Binding<Bool> {
        Binding(
            get: { menuEditor.presetPendingReplacement != nil },
            set: { if !$0 { menuEditor.cancelPresetReplacement() } }
        )
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The window's buttons sit above the title (InsetWindowButtons).
            Text("Spinnet")
                .hostFont(size: 17, weight: .bold)
                .tracking(-0.25)
                .foregroundStyle(HostStyle.Chrome.label)
                .frame(height: 26)
                .padding(.leading, 20)
                .padding(.top, 46)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 2) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    navigationButton(page)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 12)

            Spacer()
            SettingsTriggerStatusBar(trigger: trigger, privacy: privacy, isPanelOpen: Binding(
                get: { model.isOpenMenuPanelOpen },
                set: { open in withAnimation(HostMotion.openClose.animation) { model.isOpenMenuPanelOpen = open } }
            ))
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        // The foot's open state fills to the card's rounded corners.
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background {
            // The boards' sidebar card: a cool grey gradient, a white top
            // highlight, a hairline ring and a soft shadow.
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [HostStyle.Chrome.sidebarTop, HostStyle.Chrome.sidebarBottom],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [HostStyle.Chrome.highlight, .clear],
                                                     startPoint: .top, endPoint: .init(x: 0.5, y: 0.02)), lineWidth: 1)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(HostStyle.increaseContrast ? Color.primary.opacity(0.4) : HostStyle.Chrome.line(0.10),
                                      lineWidth: 0.5)
                }
                .shadow(color: HostStyle.Chrome.shadow.opacity(0.08), radius: 9, y: 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Settings Navigation"))
    }

    private func navigationButton(_ page: SettingsPage) -> some View {
        Button {
            model.selectPage(page)
            if model.page == page {
                focusedPage = page
            }
        } label: {
            Label { Text(page.title).lineLimit(1).minimumScaleFactor(0.75) } icon: { Phosphor(page.phosphorIcon, size: 17) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(SettingsNavigationButtonStyle(isSelected: page == model.page))
        .modifier(NoFocusRing())
        .accessibilityLabel(page.title)
        .accessibilityIdentifier(page.accessibilityIdentifier.rawValue)
        .accessibilityHint(localized("Show \(page.title) settings."))
        .accessibilityValue(page == model.page ? localized("Selected") : localized("Not selected"))
        .focused($focusedPage, equals: page)
    }

    /// The Menu on its stage (#145), placed as the Settings boards place
    /// it: the panel 340 wide at the right, inset 12; the Menu centred in
    /// the room left of it (x 370 and y 356 on the 1036 × 736 stage, y 386
    /// on Appearance, whose Menu has no hint chip above it); its tools on a
    /// palette at the left, centred vertically; a line of hints under it.
    /// The Menu page always draws the Menu at Medium, whatever Menu Size
    /// says; Appearance previews the chosen size.
    private var editorMode: some View {
        let menuSlots = menuEditor.menuSlots
        let isMenuPage = model.page == .menu
        return GeometryReader { proxy in
            let size = proxy.size
            // The Menu page's Plugin Library and the Appearance panel float
            // on the stage at its right; the Menu is centred in what is left.
            let panelWidth = isMenuPage ? MenuEditorView.width : Self.stagePanelWidth
            let panelLeft = size.width - 12 - panelWidth
            let centre = CGPoint(x: ((56 + panelLeft) / 2).rounded(),
                                 y: (size.height / 2 + (isMenuPage ? -12 : 18)).rounded())
            // The Menu page's canvas stops short of the panel, so drags over
            // the panel never reach the Menu.
            let canvas: CGFloat = isMenuPage ? min(600, ((panelLeft - centre.x) * 2 - 8).rounded()) : 760
            // The stage's top-left corner in the Menu canvas.
            let backdrop = MenuEditorStageView.Backdrop(size: size, origin: CGPoint(x: canvas / 2 - centre.x,
                                                                                     y: canvas / 2 - centre.y),
                                                        dark: colorScheme == .dark)
            ZStack(alignment: .topLeading) {
                MenuEditorModeRepresentable(
                    slots: menuEditor.editorSlots,
                    selectedIndex: menuEditor.selectedMenuIndex,
                    appearance: isMenuPage ? appearance.configuration.atMediumSize : appearance.configuration,
                    mode: .editor,
                    allowsEditing: isMenuPage,
                    allowsArrangement: menuEditor.canArrangeSlots,
                    centre: menuEditor.centre,
                    previewScale: menuPreviewScale,
                    previewCanvasDiameter: canvas,
                    drawsAtMenuSize: true,
                    backdrop: backdrop,
                    onSelection: menuEditor.selectMenuItem,
                    onEdit: menuEditor.requestEdit,
                    onSlotDelete: { _ = menuEditor.requestSlotDeletion(at: $0) },
                    onSlotEmpty: menuEditor.emptySlot,
                    onSlotReset: menuEditor.resetSlotToDefault,
                    onPresetDrop: menuEditor.placePreset,
                    onPresetInsert: menuEditor.insertPreset,
                    onSlotDrop: { menuEditor.reorderSlots(ids: $0, selectedID: $1) },
                    onSlotRemove: { menuEditor.removeSlotNow(at: $0) },
                    onSlotDragPhase: { phase in
                        withAnimation(HostMotion.settle.animation) { slotDragPhase = phase }
                    },
                    presetPreview: { menuEditor.presetPreview(pluginID: $0) }
                )
                .id(model.page)
                .frame(width: canvas, height: canvas)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(localized("Editor Mode"))
                .position(centre)

                Text(stageHint)
                    .hostFont(size: 11.5, weight: .medium)
                    .foregroundStyle(HostStyle.Chrome.body)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(StageGlass(stageSize: size, cornerRadius: 12, veil: 0.52, blur: 16, saturation: 1.5))
                    .fixedSize()
                    .position(x: centre.x, y: size.height - 46 + 12.5)
                    .allowsHitTesting(false)
                    .opacity(slotDragPhase == nil && menuEditor.removalNotice == nil ? 1 : 0)

                if isMenuPage, let phase = slotDragPhase {
                    SlotRemoveWell(isHot: phase == .removing, stageSize: size)
                        .position(x: centre.x, y: size.height - 14 - 22)
                        .transition(.offset(y: 30).combined(with: .opacity))
                }

                if isMenuPage, slotDragPhase == nil, let notice = menuEditor.removalNotice {
                    SlotRemovalToast(message: notice.message, undo: menuEditor.undoSlotEdit)
                        .position(x: centre.x, y: size.height - 22 - 18)
                        .transition(.offset(y: 14).combined(with: .opacity))
                        .task(id: notice.id) {
                            try? await Task.sleep(nanoseconds: 3_200_000_000)
                            if menuEditor.removalNotice?.id == notice.id {
                                withAnimation(HostMotion.settle.animation) { menuEditor.dismissRemovalNotice() }
                            }
                        }
                }

                if isMenuPage {
                    VStack(spacing: 2) {
                        appSwitcher
                        Rectangle().fill(HostStyle.Chrome.line(0.14)).frame(width: 22, height: 1).padding(.vertical, 4)
                        paletteButton(.plus, size: 19, label: localized("Add empty Slot"), action: menuEditor.addEmptySlot)
                            .disabled(menuSlots.count >= 12 || !menuEditor.canArrangeSlots)
                        paletteButton(.arrowUUpLeft, size: 18, label: localized("Undo Slot edit"), action: menuEditor.undoSlotEdit)
                            .disabled(!menuEditor.canUndoSlotEdit)
                            .keyboardShortcut("z", modifiers: .command)
                        paletteButton(.arrowUUpRight, size: 18, label: localized("Redo Slot edit"), action: menuEditor.redoSlotEdit)
                            .disabled(!menuEditor.canRedoSlotEdit)
                            .keyboardShortcut("z", modifiers: [.command, .shift])
                    }
                    .padding(6)
                    .frame(width: 48)
                    .background(StageGlass(stageSize: size, cornerRadius: 24, veil: 0.62, blur: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(HostStyle.Chrome.line(0.06), lineWidth: 0.5))
                    .shadow(color: HostStyle.Chrome.shadow.opacity(0.16), radius: 13, y: 10)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(localized("Menu tools"))
                    .position(x: 14 + 24, y: size.height / 2)
                }

                // The Plugin Library or the Appearance panel: glass on the
                // stage, the stage blurred through it.
                pageContent
                    .frame(width: panelWidth, height: max(size.height - 24, 0), alignment: .topLeading)
                    .background(StageGlass(stageSize: size, cornerRadius: 20, veil: 0.72))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(HostStyle.Chrome.line(0.08), lineWidth: 0.5))
                    .shadow(color: HostStyle.Chrome.shadow.opacity(0.20), radius: 22, y: 18)
                    .padding(.leading, panelLeft)
                    .padding(.top, 12)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .coordinateSpace(name: StageGlass.space)
        }
    }

    /// The width of the panel on the Appearance stage.
    static let stagePanelWidth: CGFloat = 340

    private static func paletteIcon(_ image: NSImage) -> NSImage {
        NSImage(size: NSSize(width: 26, height: 26), flipped: false) { rect in
            image.draw(in: rect)
            return true
        }
    }

    private var stageHint: String {
        guard model.page == .menu else {
            return localized("Preview in Editor Mode · Appearance changes show here at once · Nothing runs")
        }
        if let app = menuEditor.editedApp {
            return localized("Editing \(app.name) · Default Slots follow the default Menu · Right-click a Slot to reset it")
        }
        return localized("Double-click a Slot to edit · Drag it off the Menu to remove · ⌘Z to undo")
    }

    private func paletteButton(_ icon: PhosphorIcon, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Phosphor(icon, size: size)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(SettingsPaletteButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    /// Chooses whether the Menu Editor edits the default Menu or one App's
    /// App Overrides: Default, each App with overrides, and Add App…. The
    /// Hub then shows that App.
    private var appSwitcher: some View {
        VStack(spacing: 6) {
            Menu {
                Button(localized("Default Menu")) { menuEditor.editApp(nil) }
                let apps = menuEditor.switcherApps
                if !apps.isEmpty {
                    Divider()
                    ForEach(apps) { app in
                        Button(app.name) { menuEditor.editApp(app.bundleIdentifier) }
                    }
                }
                Divider()
                Menu(localized("Add App")) {
                    let running = menuEditor.runningAppsToAdd
                    ForEach(running) { app in
                        Button(app.name) {
                            menuEditor.addApp(bundleIdentifier: app.bundleIdentifier.rawValue, name: app.name)
                        }
                    }
                    if !running.isEmpty { Divider() }
                    Button(localized("Choose from Applications…"), action: menuEditor.chooseAppToAdd)
                }
                if let app = menuEditor.editedApp {
                    Divider()
                    Button(localized("Remove \(app.name)…"), action: menuEditor.removeEditedApp)
                        .accessibilityLabel(localized("Remove App \(app.name)"))
                }
            } label: {
                // A menu's label draws an image at its own size, so the
                // icon is resized before it gets there.
                Image(nsImage: Self.paletteIcon(menuEditor.centre.icon ?? NSApp.applicationIconImage))
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
            }
            // A button-style menu draws its label as the view lays it out.
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .modifier(SettingsPaletteHover())
            .disabled(menuEditor.editingMenuIndex != nil)
            .accessibilityLabel(localized("App"))
            .accessibilityValue(menuEditor.editedApp?.name ?? localized("Default"))
            .help(localized("Edit the default Menu, or what one App shows in its Slots"))
        }
    }

    /// The Welcome Guide's Menu Trigger step: the Open Menu panel itself
    /// (#144), on a card.
    private var menuTriggerSettings: some View {
        OpenMenuPanel(trigger: trigger, privacy: privacy, onMouseCaptureChanged: model.onMouseCaptureChanged,
                      openAccessibilitySettings: openAccessibilitySettings)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(HostStyle.Chrome.glass(1)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(HostStyle.Chrome.line(0.08), lineWidth: 0.5))
            .frame(maxWidth: .infinity)
    }

    private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        _ = openURL(url)
    }

    private var pageContent: some View {
        Group {
            switch model.page {
            case .general:
                GeneralSettingsView(model: model, launchAtLogin: model.launchAtLogin, pluginUpdates: model.pluginUpdates,
                                    interfaceLanguage: model.interfaceLanguage)
            case .menu:
                VStack(spacing: 0) {
                MenuEditorView(
                    editor: model.editor,
                    app: menuEditor.editedAppID,
                    selectedMenuIndex: $menuEditor.selectedMenuIndex,
                    placementMessage: menuEditor.placementMessage,
                    libraryPresetsForQuery: menuEditor.libraryPresets(matching:filter:),
                    libraryFilters: menuEditor.libraryFilters,
                    onPresetPlacement: menuEditor.placePreset,
                    onInstallPlugin: menuEditor.choosePluginPackage,
                    pluginSource: model.pluginInstallationSource,
                    onPluginSettings: privacy.showPluginSettings,
                    onRemovePlugin: menuEditor.requestPluginRemoval,
                    refusedPluginsForQuery: menuEditor.libraryRefusedPlugins(matching:),
                    onRemoveRefusedPlugin: menuEditor.requestPluginRemoval,
                    pluginUpdates: model.pluginUpdates,
                    repositories: model.pluginRepositories,
                    tab: $model.pluginsPanelTab
                )
                }
                .id(menuEditor.refreshToken)
                .onAppear { privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false) }
            case .appearance:
                AppearanceSettingsView(
                    alternateActionMode: $trigger.alternateActionMode,
                    theme: $appearance.theme,
                    menuSize: $appearance.menuSize,
                    menuItemNames: $appearance.menuItemNames,
                    font: $appearance.font,
                    fontWeight: $appearance.fontWeight,
                    fontSize: $appearance.fontSize,
                    textScale: $appearance.textScale,
                    reducesMotion: $appearance.reducesMotion,
                    beginMenuSizeAdjustment: appearance.beginMenuSizeAdjustment,
                    endMenuSizeAdjustment: appearance.endMenuSizeAdjustment,
                    canUndo: appearance.canUndo,
                    canRedo: appearance.canRedo,
                    undo: appearance.undo,
                    redo: appearance.redo,
                    reset: appearance.reset
                )
            case .privacyAndPermissions:
                PrivacySettingsView(
                    pluginData: model.pluginData,
                    privacy: privacy,
                    clipboardCollectionEnabled: $clipboardHistory.collectionEnabled,
                    clipboardCollectionPaused: $clipboardHistory.collectionPaused,
                    clipboardRetention: $clipboardHistory.retention,
                    clipboardCollectionStatus: clipboardHistory.status,
                    clearHistory: { clipboardHistory.clear() },
                    turnOffHistory: clipboardHistory.turnOff,
                    excludedApplications: clipboardHistory.excludedApplications,
                    addExcludedApplication: clipboardHistory.addExcludedApplication,
                    removeExcludedApplication: clipboardHistory.removeExcludedApplication,
                    exclusionsFocus: clipboardHistory.exclusionsFocus,
                    openURL: openURL,
                    backgroundOperationsStatus: privacy.backgroundOperationsStatus,
                    backgroundOperationsError: privacy.backgroundOperationsError,
                    backgroundOperationsEnabling: privacy.backgroundOperationsEnabling,
                    manageBackgroundOperations: privacy.manageBackgroundOperations
                )
                .onAppear {
                    privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
                    privacy.refreshBackgroundOperationsStatusAsynchronously()
                }
            case .about:
                AboutSettingsView(metadata: model.metadata, activation: model.activation, releases: model.spinnetReleases,
                                  openURL: openURL)
            }
        }
        // Every page lays out its own insets, as its board does.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("\(model.page.title) Page Content"))
        .sheet(isPresented: editingSheetBinding) {
            if let index = menuEditor.editingMenuIndex {
                SlotConfigurationSheet(
                    editor: model.editor,
                    app: menuEditor.editedAppID,
                    slotIndex: index,
                    presetPluginID: menuEditor.pendingPresetSetup?.pluginID,
                    permissionModel: privacy,
                    onSaved: model.saveMenuItem,
                    credentialStore: model.credentialStore,
                    pluginSettings: { [store = model.pluginSettingsStore] manifest in
                        manifest.resolvedSettings(stored: store?.values(for: manifest.id) ?? [:])
                    },
                    pluginSettingsSheet: { [model, privacy, screenshots] manifest, done in
                        AnyView(PluginConsentSheet(
                            privacy: privacy, manifest: manifest,
                            onDone: { model.closePluginSettings(); done() },
                            onCancel: { model.closePluginSettings(); done() },
                            connections: model.connectionSettingsModel(for: manifest),
                            screenshotSettings: manifest.commands.contains { $0.hostCommand?.captureSource != nil } ? screenshots : nil,
                            pluginSettings: model.pluginSettingsModel(for: manifest),
                            pluginStorage: model.pluginStorageModel(for: manifest)))
                    }
                )
            }
        }
    }

    private var editingSheetBinding: Binding<Bool> {
        Binding(
            get: { menuEditor.editingMenuIndex != nil },
            set: {
                guard !$0 else { return }
                if menuEditor.pendingPresetSetup != nil {
                    menuEditor.cancelPresetSetup()
                } else {
                    menuEditor.editingMenuIndex = nil
                }
            }
        )
    }
}

private struct SettingsNavigationButtonStyle: ButtonStyle {
    let isSelected: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .hostFont(size: 13, weight: isSelected ? .semibold : .medium)
            .foregroundStyle(isSelected ? Color.white : HostStyle.Chrome.label)
            .labelStyle(SettingsNavigationLabelStyle(isSelected: isSelected))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background {
                // Selected: the accent, lighter at the top, with a top
                // highlight and a soft accent shadow, as on the boards.
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(HostStyle.accentGradient)
                        .overlay(alignment: .top) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear],
                                                             startPoint: .top, endPoint: .init(x: 0.5, y: 0.12)),
                                              lineWidth: 1)
                        }
                        .shadow(color: HostStyle.accentShadow.opacity(0.26), radius: 3, y: 2)
                } else {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(HostStyle.Chrome.well(configuration.isPressed ? 0.10 : isHovered ? 0.05 : 0))
                }
            }
            .onHover { isHovered = $0 }
            .animation(HostMotion.settle.animation, value: isSelected)
    }
}

private struct SettingsNavigationLabelStyle: LabelStyle {
    let isSelected: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon
                .hostFont(size: 15)
                .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                .frame(width: 17, height: 17)
            configuration.title
                .foregroundStyle(isSelected ? Color.white : HostStyle.Chrome.label)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}

/// The selected row already shows where the keyboard is; the boards draw
/// no focus ring on top of it.
private struct NoFocusRing: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) { content.focusEffectDisabled() } else { content }
    }
}

/// The palette buttons' hover for a control that is not a Button, such as
/// the App switcher's menu: the same well, and the icon rising a little.
private struct SettingsPaletteHover: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isHovered && isEnabled ? 1.06 : 1)
            .background(Circle().fill(HostStyle.Chrome.well(isHovered && isEnabled ? 0.07 : 0)).frame(width: 40, height: 40))
            .animation(HostMotion.raise.animation, value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// A round tool on the Menu stage's palette: 36 points, a quiet fill under
/// the pointer, faded to 32% while disabled.
private struct SettingsPaletteButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(HostStyle.Chrome.body)
            .background(Circle().fill(HostStyle.Chrome.well(configuration.isPressed ? 0.12 : isHovered && isEnabled ? 0.07 : 0)))
            .opacity(isEnabled ? 1 : 0.32)
            .onHover { isHovered = $0 }
    }
}

private struct MenuEditorModeRepresentable: NSViewRepresentable {
    let slots: [EditorMenuSlot]
    let selectedIndex: Int
    let appearance: MenuAppearanceConfiguration
    let mode: RadialMenuPresentationMode
    let allowsEditing: Bool
    /// Whether Slots may be added, moved and deleted: only in the default
    /// Menu.
    let allowsArrangement: Bool
    /// What the centre shows: the edited App, or Spinnet for the default
    /// Menu.
    let centre: MenuEditorCentre
    let previewScale: CGFloat
    let previewCanvasDiameter: CGFloat
    var drawsAtMenuSize = false
    /// The stage behind the Menu, which its keys are glass over.
    var backdrop: MenuEditorStageView.Backdrop?
    let onSelection: (Int) -> Void
    let onEdit: (Int) -> Void
    let onSlotDelete: (Int) -> Void
    let onSlotEmpty: (Int) -> Void
    let onSlotReset: (Int) -> Void
    let onPresetDrop: (String, Int) -> Bool
    let onPresetInsert: (String, Int) -> Bool
    let onSlotDrop: ([UUID], UUID) -> Bool
    var onSlotRemove: (Int) -> Bool = { _ in false }
    var onSlotDragPhase: (RadialMenuView.SlotDragPhase?) -> Void = { _ in }
    var presetPreview: (String) -> (title: String, icon: MenuItemIcon)? = { _ in nil }

    func makeNSView(context: Context) -> MenuEditorStageView {
        let view = RadialMenuView(
            slots: slots.map(\.presentation),
            mode: mode,
            allowsEditing: allowsEditing,
            previewScale: previewScale,
            previewCanvasDiameter: previewCanvasDiameter,
            drawsAtMenuSize: drawsAtMenuSize
        )
        applyCallbacks(to: view)
        view.updateEditorSlots(slots, appearance: appearance, allowsArrangement: allowsArrangement)
        view.showEditorCentre(centre)
        view.selectEditorItem(at: selectedIndex)
        let stage = MenuEditorStageView(menuView: view)
        stage.backdrop = backdrop
        return stage
    }

    func updateNSView(_ stage: MenuEditorStageView, context: Context) {
        if stage.backdrop != backdrop { stage.backdrop = backdrop }
        let nsView = stage.menuView
        applyCallbacks(to: nsView)
        nsView.updateEditorSlots(slots, appearance: appearance, allowsArrangement: allowsArrangement)
        nsView.showEditorCentre(centre)
        nsView.selectEditorItem(at: selectedIndex)
    }

    private func applyCallbacks(to view: RadialMenuView) {
        guard mode == .editor, allowsEditing else {
            view.onEditorSelection = nil
            view.onEditorEditRequested = nil
            view.onEditorSlotDeleteRequested = nil
            view.onEditorSlotEmptyRequested = nil
            view.onEditorSlotResetRequested = nil
            view.onPresetDrop = nil
            view.onPresetInsert = nil
            view.onSlotDrop = nil
            view.onEditorSlotRemove = nil
            view.onSlotDragPhase = nil
            view.presetPreview = nil
            return
        }
        view.onEditorSelection = onSelection
        view.onEditorEditRequested = onEdit
        view.onEditorSlotDeleteRequested = onSlotDelete
        view.onEditorSlotEmptyRequested = onSlotEmpty
        view.onEditorSlotResetRequested = onSlotReset
        view.onPresetDrop = onPresetDrop
        view.onPresetInsert = onPresetInsert
        view.onSlotDrop = onSlotDrop
        view.onEditorSlotRemove = onSlotRemove
        view.onSlotDragPhase = onSlotDragPhase
        view.presetPreview = presetPreview
    }
}

private struct SlotConfigurationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onSaved: (MenuItemSaveDraft) throws -> Void
    private let permissionModel: PrivacyPermissionsModel?

    @StateObject private var draft: MenuItemConfigurationDraft
    @State private var errorMessage: String?
    /// Secrets typed into credential fields, by credential reference. They go
    /// to the credential store on Save and never into an Action.
    @State private var credentialSecrets: [String: String] = [:]
    /// The hosts the user ticked Allow for. Keyed by host, so editing the
    /// endpoint to another host clears the tick instead of carrying it over.
    @State private var allowedEndpointHosts: Set<String> = []
    private let credentialStore: PluginCredentialStore?
    /// The Plugin's resolved Plugin Settings, shown beside each setting this
    /// Menu Item may override.
    private let pluginSettings: [String: JSONValue]
    /// The Plugin Settings sheet, opened over this one from its foot (#147);
    /// the draft stays as it is underneath.
    private let pluginSettingsSheet: ((PluginManifest, @escaping () -> Void) -> AnyView)?
    @State private var showsPluginSettings = false

    init(
        editor: HostConfigurationEditor,
        app: AppBundleIdentifier? = nil,
        slotIndex: Int,
        presetPluginID: PluginID? = nil,
        permissionModel: PrivacyPermissionsModel? = nil,
        onSaved: @escaping (MenuItemSaveDraft) throws -> Void,
        credentialStore: PluginCredentialStore? = nil,
        pluginSettings: (PluginManifest) -> [String: JSONValue] = { _ in [:] },
        pluginSettingsSheet: ((PluginManifest, @escaping () -> Void) -> AnyView)? = nil
    ) {
        self.onSaved = onSaved
        self.pluginSettingsSheet = pluginSettingsSheet
        self.permissionModel = permissionModel
        self.credentialStore = credentialStore
        let draft = MenuItemConfigurationDraft(editor: editor, app: app, slotIndex: slotIndex,
                                               presetPluginID: presetPluginID)
        _draft = StateObject(wrappedValue: draft)
        self.pluginSettings = draft.manifest.map(pluginSettings) ?? [:]
    }

    private var pluginManifest: PluginManifest? { draft.manifest }

    /// Consent needed for configured endpoints on hosts the Plugin did not declare.
    private var endpointConsent: HTTPSEndpointConsent? {
        guard let permissionModel, let pluginManifest else { return nil }
        let consent = permissionModel.endpointConsent(for: pluginManifest, inputs: draft.inputs)
        return consent.newHosts.isEmpty ? nil : consent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // The title holds the Menu Item's icon and name (#147);
                    // the name is edited in place, the icon from its picker.
                    HStack(alignment: .center, spacing: 14) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                            .frame(width: 52, height: 52)
                            .overlay {
                                MenuItemIconImage(icon: draft.ownIcon.map(MenuItemIcon.init(symbolName:)) ?? draft.defaultIcon, side: 30)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            TextField(draft.selectedCommands.first?.title ?? localized("Follow Primary Action"), text: $draft.alias)
                                .textFieldStyle(.plain)
                                .hostFont(HostStyle.TextStyle.sheetTitle)
                                .accessibilityLabel(localized("Menu Item Alias"))
                                .help(localized("Leave blank to follow the Primary Action automatically."))
                            Text(localized("Slot \(draft.slotIndex + 1) · \(pluginManifest?.name ?? localized("Plugin unavailable"))"))
                                .hostFont(HostStyle.TextStyle.secondary)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(localized("Configure Slot \(draft.slotIndex + 1)"))
                    Text(localized("Change the name in place; a blank name follows the Primary Action."))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    MenuItemIconPicker(icon: $draft.ownIcon, defaultIcon: draft.defaultIcon)

                    if let pluginManifest {
                        actionSelection(for: pluginManifest)
                        if !draft.configurableCommands.isEmpty {
                            Divider()
                            actionParameters()
                        }
                        if let endpointConsent {
                            EndpointConsentBox(consent: endpointConsent, allowed: Binding(
                                get: { Set(endpointConsent.newHosts).isSubset(of: allowedEndpointHosts) },
                                set: { allowed in
                                    if allowed { allowedEndpointHosts.formUnion(endpointConsent.newHosts) }
                                    else { allowedEndpointHosts.subtract(endpointConsent.newHosts) }
                                }
                            ))
                        }
                        if let permissionModel {
                            MenuItemAccessSummary(privacy: permissionModel, manifest: pluginManifest,
                                                  commandIDs: Set(draft.selectedCommands.map(\.id)),
                                                  inputs: draft.selectedInputs)
                        }
                    } else {
                        Label(
                            localized("The Plugin for this Slot is unavailable, so its Actions cannot be changed."),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(24)
            }

            Divider()

            HStack {
                if let pluginManifest, pluginSettingsSheet != nil {
                    Button(localized("Plugin Settings…")) { showsPluginSettings = true }
                        .controlSize(.large)
                        .help(localized("Plugin Settings: \(pluginManifest.name)"))
                }
                Spacer()
                Button(localized("Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
                Button(localized("Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(!draft.canSave)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 540, height: 600)
        .sheet(isPresented: $showsPluginSettings) {
            if let pluginManifest, let pluginSettingsSheet {
                pluginSettingsSheet(pluginManifest) { showsPluginSettings = false }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Slot Configuration"))
    }

    @ViewBuilder
    private func actionSelection(for plugin: PluginManifest) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(localized("Choose Actions"))
                    .font(.headline)
                Text(localized("Choose the Action used by the normal gesture, then select which other Plugin Actions appear in the runtime right-click menu."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(localized("Primary Action"))
                    .frame(width: 118, alignment: .leading)
                Picker(localized("Primary Action"), selection: $draft.primaryCommandID) {
                    ForEach(plugin.commands, id: \.id) { command in
                        Label {
                            Text(command.title)
                        } icon: {
                            MenuItemIconImage(icon: draft.icon(for: command.id), side: 16)
                        }
                        .tag(command.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(localized("Primary Action"))

            if let explanation = draft.command(draft.primaryCommandID)?.explanation {
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 130)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(localized("Alternate Actions"))
                    .font(.subheadline.weight(.semibold))

                if draft.alternateCommands.isEmpty {
                    Text(localized("This Plugin does not provide another Action."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(draft.alternateCommands, id: \.id) { command in
                        HStack(spacing: 8) {
                            Toggle(isOn: Binding(get: { draft.isAlternateEnabled(command.id) },
                                                 set: { draft.setAlternate(command.id, enabled: $0) })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label {
                                        Text(command.title)
                                    } icon: {
                                        MenuItemIconImage(icon: draft.icon(for: command.id), side: 16)
                                            .accessibilityHidden(true)
                                    }
                                    if let explanation = command.explanation {
                                        Text(explanation)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Text(command.isConfigurable ? localized("Supports parameters") : localized("No parameters"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .accessibilityLabel(localized("Alternate Action \(command.title)"))
                            Spacer(minLength: 4)
                            Button { draft.moveAlternate(command.id, by: -1) } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!draft.canMoveAlternate(command.id, by: -1))
                            .accessibilityLabel(localized("Move Alternate Action \(command.title) up"))
                            Button { draft.moveAlternate(command.id, by: 1) } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!draft.canMoveAlternate(command.id, by: 1))
                            .accessibilityLabel(localized("Move Alternate Action \(command.title) down"))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func actionParameters() -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(localized("Action Parameters"))
                    .font(.headline)
                Text(localized("Parameters are shown only for the selected Actions that declare configuration support."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if draft.configurableCommands.isEmpty {
                Text(localized("The selected Actions do not require configuration."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(draft.configurableCommands, id: \.id) { command in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(command.title)
                            .font(.subheadline.weight(.semibold))
                        if let explanation = command.explanation {
                            Text(explanation)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        commandConfigurationField(for: command)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func commandConfigurationField(for command: CommandDeclaration) -> some View {
        if let pluginManifest, pluginManifest.hasSettings {
            // Shared values live in Plugin Settings; this Menu Item shows its
            // own fields and the settings it may override.
            VStack(alignment: .leading, spacing: 8) {
                if !command.configurationFields.isEmpty {
                    configurationFieldSet(for: command)
                }
                // A setting Plugin Settings do not use has nothing to override.
                let overridable = pluginManifest.overridableSettingsFields.filter { $0.isUsed(by: pluginSettings) }
                ForEach(overridable, id: \.key) { field in
                    settingOverrideRow(field, for: command)
                }
                if command.configurationFields.isEmpty && overridable.isEmpty {
                    Text(localized("Uses the Plugin Settings.")).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if command.configurationFields.isEmpty {
            singleConfigurationField(for: command)
        } else {
            configurationFieldSet(for: command)
        }
    }

    /// One overridable Plugin Setting: the Plugin's value, or this Menu
    /// Item's own. Choosing the Plugin's value removes the override, so a
    /// later change in Plugin Settings reaches this Menu Item again.
    private func settingOverrideRow(_ field: CommandConfigurationField, for command: CommandDeclaration) -> some View {
        let key = field.key ?? ""
        let shared = Self.displayText(pluginSettings[key])
        let own = draft.fieldValue(key, for: command.id)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(field.displayTitle)
                .frame(width: 118, alignment: .leading)
            switch field.kind {
            case .choice:
                Picker(field.displayTitle, selection: Binding<String?>(
                    get: { if case .string(let value)? = own { return value } else { return nil } },
                    set: { value in draft.setFieldValue(value.map(JSONValue.string), key, for: command.id) }
                )) {
                    Text(localized("Plugin Setting (\(shared))")).tag(String?.none)
                    Divider()
                    ForEach(field.choices, id: \.self) { Text(field.displayTitle(forChoice: $0)).tag(String?.some($0)) }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            case .toggle:
                Picker(field.displayTitle, selection: Binding<Bool?>(
                    get: { if case .bool(let value)? = own { return value } else { return nil } },
                    set: { value in draft.setFieldValue(value.map(JSONValue.bool), key, for: command.id) }
                )) {
                    Text(localized("Plugin Setting (\(shared))")).tag(Bool?.none)
                    Text(localized("On")).tag(Bool?.some(true))
                    Text(localized("Off")).tag(Bool?.some(false))
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(localized("Use Plugin Setting (\(shared))"), isOn: Binding(
                        get: { own == nil },
                        set: { usePlugin in
                            draft.setFieldValue(usePlugin ? nil : pluginSettings[key] ?? .string(""), key, for: command.id)
                        }
                    ))
                    if own != nil {
                        ConfigurationTextField(text: fieldBinding(for: command.id, key: key), placeholder: field.placeholder ?? "")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(command.title) \(field.displayTitle)")
    }

    private static func displayText(_ value: JSONValue?) -> String {
        switch value {
        case .string(let text)?: return text.isEmpty ? localized("not set") : text
        case .bool(let on)?: return on ? localized("On") : localized("Off")
        default: return localized("not set")
        }
    }

    /// One row per keyed field. The values travel together as the Action's
    /// object input.
    private func configurationFieldSet(for command: CommandDeclaration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(command.configurationFields, id: \.key) { field in
                let binding = fieldBinding(for: command.id, key: field.key ?? "")
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(field.displayTitle)
                        .frame(width: 118, alignment: .leading)
                    switch field.kind {
                    case .folder, .file:
                        ResourcePathField(kind: field.kind, value: binding)
                    case .choice:
                        Picker(field.displayTitle, selection: binding) {
                            ForEach(field.choices, id: \.self) { choice in
                                Text(field.displayTitle(forChoice: choice)).tag(choice)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    case .toggle:
                        Toggle(localized("Enabled"), isOn: fieldBoolBinding(for: command.id, key: field.key ?? ""))
                            .toggleStyle(.switch)
                    case .multilineText:
                        ConfigurationTextEditor(text: binding, placeholder: field.placeholder ?? "")
                    case .credential:
                        credentialField(reference: binding.wrappedValue, placeholder: field.placeholder)
                    default:
                        ConfigurationTextField(text: binding, placeholder: field.placeholder ?? "")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(command.title) \(field.displayTitle)")
            }
        }
    }

    /// A credential field's value is its reference; the secret shown here is
    /// the stored one, and an edit goes to the credential store on Save,
    /// shared by every Action naming it.
    private func credentialField(reference: String, placeholder: String?) -> some View {
        CredentialField(secret: Binding(get: { storedSecret(reference) },
                                        set: { credentialSecrets[reference] = $0 }),
                        placeholder: placeholder)
    }

    /// What the user typed, or the secret already stored for this Plugin.
    private func storedSecret(_ reference: String) -> String {
        if let typed = credentialSecrets[reference] { return typed }
        guard let pluginID = draft.pluginID else { return "" }
        return ((try? credentialStore?.secret(for: pluginID, reference: reference)) ?? nil) ?? ""
    }

    private func fieldBinding(for commandID: CommandID, key: String) -> Binding<String> {
        Binding(
            get: {
                guard case .string(let value)? = draft.fieldValue(key, for: commandID) else { return "" }
                return value
            },
            set: { draft.setFieldValue(.string($0), key, for: commandID) }
        )
    }

    private func fieldBoolBinding(for commandID: CommandID, key: String) -> Binding<Bool> {
        Binding(
            get: { draft.fieldValue(key, for: commandID) == .bool(true) },
            set: { draft.setFieldValue(.bool($0), key, for: commandID) }
        )
    }

    private func inputBinding(for commandID: CommandID) -> Binding<String> {
        Binding(get: { draft.inputText(for: commandID) }, set: { draft.setInputText($0, for: commandID) })
    }

    @ViewBuilder
    private func singleConfigurationField(for command: CommandDeclaration) -> some View {
        let metadata = command.configurationField ?? command.hostCommand?.configurationField
        switch metadata?.kind ?? .text {
        case .application, .file, .folder:
            ResourcePathField(
                kind: metadata?.kind ?? .file,
                value: inputBinding(for: command.id)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .shortcut:
            ShortcutNameField(
                value: inputBinding(for: command.id)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .keyboardShortcut:
            KeyboardShortcutEditor(
                shortcut: Binding(get: { draft.keyboardShortcut(for: command.id) },
                                  set: { draft.setKeyboardShortcut($0, for: command.id) })
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .multilineText:
            ConfigurationTextEditor(
                text: inputBinding(for: command.id),
                placeholder: parameterPlaceholder(for: command)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .toggle:
            Toggle(localized("Enabled"), isOn: Binding(get: { draft.isOn(command.id) },
                                                       set: { draft.setOn($0, for: command.id) }))
                .toggleStyle(.switch)
                .accessibilityLabel(localized("\(command.title) configuration input"))
        case .choice:
            if let choices = metadata?.choices, !choices.isEmpty {
                Picker(
                    localized("\(command.title) configuration input"),
                    selection: inputBinding(for: command.id)
                ) {
                    ForEach(choices, id: \.self) { choice in
                        Text(choice).tag(choice)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ConfigurationTextField(
                    text: inputBinding(for: command.id),
                    placeholder: parameterPlaceholder(for: command)
                )
                .accessibilityLabel(localized("\(command.title) configuration input"))
            }
        case .text:
            if command.hostCommand == .invokeService {
                ServiceNameField(value: inputBinding(for: command.id))
                    .accessibilityLabel(localized("\(command.title) configuration input"))
            } else {
                ConfigurationTextField(
                    text: inputBinding(for: command.id),
                    placeholder: parameterPlaceholder(for: command)
                )
                .accessibilityLabel(localized("\(command.title) configuration input"))
            }
        case .url, .size, .position, .credential, .httpsEndpoint, .orderedChoices, .list:
            ConfigurationTextField(
                text: inputBinding(for: command.id),
                placeholder: parameterPlaceholder(for: command)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        }
    }

    private func save() {
        do {
            try onSaved(draft.makeSaveDraft(typedSecrets: credentialSecrets, consent: endpointConsent,
                                            allowedHosts: allowedEndpointHosts))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func parameterPlaceholder(for command: CommandDeclaration) -> String {
        command.configurationField?.placeholder
            ?? command.hostCommand?.configurationField?.placeholder
            ?? command.hostCommand?.inputPlaceholder
            ?? localized("Configuration value (JSON or text)")
    }
}

struct ConfigurationTextField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.roundedBorder)
    }
}

private struct ServiceNameField: View {
    @Binding var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            TextField(localized("Service name from the active app's Services menu"), text: $value)
                .textFieldStyle(.roundedBorder)
            Text(localized("Use the exact title shown in the target app's Services menu. Select text in that app first; submenu entries use slash separators."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct PermissionGuideBanner: View {
    let openSettings: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(localized("Spinnet Permissions"), systemImage: "hand.raised")
                .font(.headline)
            Text(localized("Accessibility is recommended for mouse triggers, selected text, Paste, and Cut. You can skip and use permission-free Commands. Input Monitoring is not requested. Screen Recording and app-specific Automation are deferred until an explicit feature action."))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(localized("Open Accessibility Settings"), action: openSettings)
                    .controlSize(.small)
                    .accessibilityLabel(localized("Open Accessibility Settings"))
                Button(localized("Skip for now"), action: dismiss)
                    .controlSize(.small)
                    .accessibilityLabel(localized("Skip for now"))
            }
        }
        .padding(14)
        .frame(width: 310, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Spinnet Permissions"))
    }
}

struct ConfigurationTextEditor: View {
    @Binding var text: String
    let placeholder: String
    /// In a Plugin View, Tab moves to the next field instead of typing a tab,
    /// and the field is as tall as its text.
    var tabMovesFocus = false
    /// In a Plugin View whose form submits on Return, what Return does.
    var onReturn: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                editor
                    .frame(minHeight: tabMovesFocus ? nil : 84)
                    .padding(4)
                    .background {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                            }
                    }
                // The focus-moving editor draws its own placeholder.
                if text.isEmpty, !tabMovesFocus {
                    Text(placeholder)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder private var editor: some View {
        if tabMovesFocus {
            FocusMovingTextView(text: $text, placeholder: placeholder, onReturn: onReturn)
        } else {
            TextEditor(text: $text)
                .font(.body)
        }
    }
}

struct ResourcePathField: View {
    let kind: CommandConfigurationFieldKind
    @Binding var value: String

    var body: some View {
        HStack(spacing: 8) {
            TextField(kind.localizedTitle, text: $value)
                .textFieldStyle(.roundedBorder)
                .padding(.leading, isMissing ? 20 : 0)
            Button(buttonTitle, action: chooseResource)
                .controlSize(.small)
                .accessibilityLabel("\(buttonTitle.replacingOccurrences(of: "…", with: "")) \(kind.localizedTitle)")
                .help(isMissing
                    ? localized("The previously selected \(kind.localizedTitle.lowercased(with: HostLocalization.locale)) is unavailable. Choose a replacement.")
                    : localized("Choose a \(kind.localizedTitle.lowercased(with: HostLocalization.locale))"))
        }
        .overlay(alignment: .leading) {
            if isMissing {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .padding(.leading, 8)
                    .accessibilityLabel(localized("Missing \(kind.localizedTitle)"))
                    .allowsHitTesting(false)
            }
        }
    }

    private var hasValue: Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isMissing: Bool {
        hasValue && !HostResourceAvailability.resourceExists(
            kind: kind,
            value: value
        )
    }

    private var buttonTitle: String {
        isMissing ? localized("Choose Again…") : localized("Choose…")
    }

    private func chooseResource() {
        let panel = HostDialogs.makeOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = kind != .folder
        panel.canChooseDirectories = kind == .folder
        panel.prompt = localized("Choose")
        if kind == .application {
            panel.allowedContentTypes = [.applicationBundle]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        value = url.path
    }
}

private struct ShortcutNameField: View {
    @Binding var value: String
    @State private var shortcutNames: [String] = []
    @State private var isLoading = false
    @State private var hasLoaded = false

    var body: some View {
        HStack(spacing: 8) {
            TextField(localized("Shortcut name"), text: $value)
                .textFieldStyle(.roundedBorder)
            Menu(localized("Choose…")) {
                if isLoading {
                    Text(localized("Loading Shortcuts…"))
                        .foregroundStyle(.secondary)
                } else if shortcutNames.isEmpty {
                    Text(localized("No Shortcuts found"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shortcutNames, id: \.self) { name in
                        Button(name) { value = name }
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(localized("Choose Shortcut"))
        }
        .onAppear { loadShortcutNamesInBackground() }
    }

    private func loadShortcutNamesInBackground() {
        guard !isLoading, !hasLoaded else { return }
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let names = Self.loadShortcutNames()
            DispatchQueue.main.async {
                shortcutNames = names
                isLoading = false
                hasLoaded = true
            }
        }
    }

    private static func loadShortcutNames() -> [String] {
        let process = Process()
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("spinnet-shortcuts-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else {
            return []
        }
        defer { try? FileManager.default.removeItem(at: outputURL) }
        let outputHandle: FileHandle
        do {
            outputHandle = try FileHandle(forWritingTo: outputURL)
        } catch {
            return []
        }
        defer { try? outputHandle.close() }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["list"]
        process.standardOutput = outputHandle
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return []
        }
        let deadline = Date(timeIntervalSinceNow: 2)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        if process.isRunning {
            process.terminate()
            let terminateDeadline = Date(timeIntervalSinceNow: 0.2)
            while process.isRunning, Date() < terminateDeadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            if process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [] }
        let data = (try? Data(contentsOf: outputURL)) ?? Data()
        return String(data: data, encoding: .utf8)?
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted() ?? []
    }
}

private struct AppearanceSettingsView: View {
    @Binding var alternateActionMode: AlternateActionMode
    @Binding var theme: String
    @Binding var menuSize: String
    @Binding var menuItemNames: String
    @Binding var font: String
    @Binding var fontWeight: String
    @Binding var fontSize: String
    @Binding var textScale: Double
    @Binding var reducesMotion: Bool
    let beginMenuSizeAdjustment: () -> Void
    let endMenuSizeAdjustment: () -> Void
    let canUndo: Bool
    let canRedo: Bool
    let undo: () -> Void
    let redo: () -> Void
    let reset: () -> Void

    private var namesHidden: Bool { menuItemNames == MenuAppearanceConfiguration.MenuItemNames.iconOnly.rawValue }
    /// Text Size, for the room the labels and controls beside them take.
    @Environment(\.hostTextScale) private var appliedTextScale

    /// The Appearance panel: a title, then labelled sections of controls,
    /// and a foot that says changes save, with Undo, Redo and Reset.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { HostScrolled {
                VStack(alignment: .leading, spacing: 0) {
                    Text(localized("Menu Appearance"))
                        .hostFont(size: 15, weight: .bold)
                        .tracking(-0.15)
                        .foregroundStyle(HostStyle.Chrome.label)
                        .accessibilityAddTraits(.isHeader)
                    Text(localized("Shared by Editor and Runtime modes."))
                        .hostFont(size: 12)
                        .foregroundStyle(HostStyle.Chrome.secondary)
                        .padding(.top, 2)
                        .padding(.bottom, 18)

                    section(localized("Menu Theme")) {
                        CapsuleSegments(selection: $theme, options: MenuAppearanceConfiguration.themeOptions, height: 28,
                                        title: { localized(key: $0) })
                            .accessibilityLabel(localized("Menu Theme"))
                    }
                    section(localized("Menu Size")) {
                        MenuSizeControl(menuSize: $menuSize, beginAdjustment: beginMenuSizeAdjustment,
                                        endAdjustment: endMenuSizeAdjustment, textScale: appliedTextScale)
                    }
                    // Icon Only hides the names on the Slots and on the
                    // Alternate Ring (#149); the raised Slot's hint and
                    // VoiceOver still name them.
                    section(localized("Menu Item Names")) {
                        CapsuleSegments(selection: $menuItemNames, options: MenuAppearanceConfiguration.menuItemNamesOptions,
                                        height: 28, title: { localized(key: $0) })
                            .accessibilityLabel(localized("Menu Item Names"))
                    }
                    section(localized("Menu Font")) {
                        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                            GridRow {
                                Text(localized("Typeface")).hostFont(size: 13).frame(width: 72 * appliedTextScale, alignment: .leading)
                                MenuFontPopUp(selection: $font, options: MenuAppearanceConfiguration.fontOptions, textScale: appliedTextScale)
                                    .padding(.leading, 6)
                                    .padding(.trailing, 2)
                                    .frame(maxWidth: .infinity, minHeight: 26 * appliedTextScale, maxHeight: 26 * appliedTextScale, alignment: .leading)
                                    .background(Capsule().fill(HostStyle.Chrome.well(0.07)))
                            }
                            GridRow {
                                Text(localized("Weight")).hostFont(size: 13).frame(width: 72 * appliedTextScale, alignment: .leading)
                                Menu {
                                    Picker(localized("Menu Font Weight"), selection: $fontWeight) {
                                        ForEach(MenuAppearanceConfiguration.fontWeightOptions, id: \.self) { value in
                                            Text(localized(key: value)).tag(value)
                                        }
                                    }
                                    .pickerStyle(.inline)
                                    .labelsHidden()
                                } label: {
                                    HStack {
                                        Text(localized(key: fontWeight)).hostFont(size: 13)
                                            .foregroundStyle(HostStyle.Chrome.label)
                                        Spacer(minLength: 4)
                                        Phosphor(.caretUpDown, size: 11)
                                            .foregroundStyle(HostStyle.Chrome.secondary)
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, 8)
                                    .frame(maxWidth: .infinity, minHeight: 26 * appliedTextScale, maxHeight: 26 * appliedTextScale)
                                    .background(Capsule().fill(HostStyle.Chrome.well(0.07)))
                                    .contentShape(Capsule())
                                }
                                // A button-style menu draws its label as the view lays it out.
                                .menuStyle(.button)
                                .buttonStyle(.plain)
                                .menuIndicator(.hidden)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel(localized("Menu Font Weight"))
                                .accessibilityValue(localized(key: fontWeight))
                            }
                            GridRow {
                                Text(localized("Size")).hostFont(size: 13).frame(width: 72 * appliedTextScale, alignment: .leading)
                                Menu {
                                    Picker(localized("Menu Font Size"), selection: $fontSize) {
                                        ForEach(MenuAppearanceConfiguration.fontSizeOptions, id: \.self) { points in
                                            Text(fontSizeTitle(points)).tag(String(points))
                                        }
                                    }
                                    .pickerStyle(.inline)
                                    .labelsHidden()
                                } label: {
                                    HStack {
                                        Text(fontSizeTitle(MenuAppearanceConfiguration.normalizedFontSize(fontSize)))
                                            .hostFont(size: 13)
                                            .foregroundStyle(HostStyle.Chrome.label)
                                        Spacer(minLength: 4)
                                        Phosphor(.caretUpDown, size: 11)
                                            .foregroundStyle(HostStyle.Chrome.secondary)
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, 8)
                                    .frame(maxWidth: .infinity, minHeight: 26 * appliedTextScale, maxHeight: 26 * appliedTextScale)
                                    .background(Capsule().fill(HostStyle.Chrome.well(0.07)))
                                    .contentShape(Capsule())
                                }
                                .menuStyle(.button)
                                .buttonStyle(.plain)
                                .menuIndicator(.hidden)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel(localized("Menu Font Size"))
                                .accessibilityValue(fontSizeTitle(MenuAppearanceConfiguration.normalizedFontSize(fontSize)))
                            }
                        }
                        .disabled(namesHidden)
                    }
                    .opacity(namesHidden ? 0.45 : 1)
                    // How the Menu behaves after how it looks.
                    section(localized("Alternate Actions")) {
                        CapsuleSegments(selection: $alternateActionMode, options: [.rightClick, .alternateRing], height: 28,
                                        title: { $0 == .rightClick ? localized("Right Click") : localized("Alternate Ring") })
                            .accessibilityLabel(localized("Alternate Actions"))
                    }

                    // The Settings window's own: how it reads, then motion.
                    Rectangle().fill(HostStyle.Chrome.line(0.10)).frame(height: 0.5)
                        .padding(.bottom, 14)
                    Text(localized("Settings Window"))
                        .hostFont(size: 13, weight: .semibold)
                        .foregroundStyle(HostStyle.Chrome.label)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 12)
                    section(localized("Text Size")) {
                        CapsuleSegments(selection: $textScale, options: HostTextScale.options, height: 28,
                                        title: { "\(Int(($0 * 100).rounded()))%" }) // Not localized: a percentage
                            .accessibilityLabel(localized("Text Size"))
                    }
                    section(localized("Motion")) {
                        HStack {
                            Text(localized("Reduce Motion")).hostFont(size: 13)
                            Spacer(minLength: 8)
                            Toggle(localized("Reduce Motion"), isOn: $reducesMotion)
                                .toggleStyle(.switch)
                                .labelsHidden()
                                .accessibilityLabel(localized("Reduce Motion"))
                        }
                    }
                }
                .padding(EdgeInsets(top: 20, leading: 16, bottom: 12, trailing: 16))
                .frame(maxWidth: .infinity, alignment: .leading)
            } }

            HStack(spacing: 6) {
                Phosphor(.checkCircle, size: 14).foregroundStyle(Color(hex: 0x1E9E4A))
                Text(localized("Changes save automatically"))
                    .hostFont(size: 11.5)
                    .foregroundStyle(HostStyle.Chrome.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                footButton(.arrowUUpLeft, label: localized("Undo Appearance change"), action: undo)
                    .disabled(!canUndo)
                    .keyboardShortcut("z", modifiers: .command)
                footButton(.arrowUUpRight, label: localized("Redo Appearance change"), action: redo)
                    .disabled(!canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                Button(localized("Reset…"), action: reset)
                    .buttonStyle(PanelPillButtonStyle(prominent: false))
                    .accessibilityLabel(localized("Reset Appearance"))
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .frame(height: 52)
            .overlay(alignment: .top) { Rectangle().fill(HostStyle.Chrome.line(0.10)).frame(height: 0.5) }
        }
    }

    /// "13 pt", and "13 pt (Default)" for the default size.
    private func fontSizeTitle(_ points: Int) -> String {
        points == MenuAppearanceConfiguration.defaultFontSize
            ? localized("\(points) pt (Default)") : localized("\(points) pt")
    }

    private func footButton(_ icon: PhosphorIcon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Phosphor(icon, size: 16)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(SettingsPaletteButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private func section<Content: View>(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).panelSectionLabel().padding(.bottom, 8)
            content()
            if let note {
                Text(note)
                    .hostFont(size: 11.5)
                    .foregroundStyle(HostStyle.Chrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 7)
            }
        }
        .padding(.bottom, 18)
    }
}

private struct MenuSizeControl: View {
    @Binding var menuSize: String
    let beginAdjustment: () -> Void
    let endAdjustment: () -> Void
    var textScale: CGFloat = 1
    @State private var inputValue = ""
    @State private var isEditingInput = false

    private var currentPercentage: Double {
        MenuAppearanceConfiguration.menuSizePercentage(from: menuSize)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    MenuSizeSliderRepresentable(
                        value: sizeBinding,
                        range: MenuAppearanceConfiguration.menuSizeMinimumPercentage...MenuAppearanceConfiguration.menuSizeMaximumPercentage,
                        accentColor: .controlAccentColor,
                        textScale: textScale,
                        onEditingChanged: { isEditing in
                            if isEditing {
                                beginAdjustment()
                            } else {
                                let snapped = MenuAppearanceConfiguration.snappedMenuSizePercentage(currentPercentage)
                                menuSize = MenuAppearanceConfiguration.menuSizeValue(forPercentage: snapped)
                                endAdjustment()
                            }
                        }
                    )
                    .frame(height: MenuSizeSliderView.labelHeight * textScale + MenuSizeSliderView.sliderHeight)
                    .accessibilityLabel(localized("Menu Size"))
                    .accessibilityValue(
                        localized("\(MenuAppearanceConfiguration.menuSizePercentageText(forPercentage: currentPercentage)) percent")
                    )
                }
                .frame(maxWidth: .infinity)

                HStack(spacing: 4) {
                    TextField("100", text: $inputValue, onEditingChanged: { isEditing in
                        isEditingInput = isEditing
                        if !isEditing {
                            commitInput()
                        }
                    }, onCommit: commitInput)
                    .textFieldStyle(.plain)
                    .hostFont(size: 13, monospacedDigit: true)
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 8)
                    .frame(width: 50, height: 26)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(HostStyle.Chrome.well(0.06)))
                    .accessibilityLabel(localized("Menu Size Percentage"))
                    Text("%")
                        .hostFont(size: 13)
                        .foregroundStyle(HostStyle.Chrome.secondary)
                }
            }
        }
        .frame(maxWidth: 520, alignment: .leading)
        .onAppear(perform: syncInput)
        .onChange(of: menuSize) { _ in
            if !isEditingInput {
                syncInput()
            }
        }
        .onDisappear(perform: endAdjustment)
    }

    private var sizeBinding: Binding<Double> {
        Binding(
            get: { currentPercentage },
            set: { percentage in
                menuSize = MenuAppearanceConfiguration.interactiveMenuSizeValue(forPercentage: percentage)
            }
        )
    }


    private func syncInput() {
        inputValue = MenuAppearanceConfiguration.exactMenuSizeValue(forPercentage: currentPercentage)
    }

    private func commitInput() {
        guard let percentage = Double(inputValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              percentage.isFinite else {
            syncInput()
            return
        }
        menuSize = MenuAppearanceConfiguration.exactMenuSizeValue(forPercentage: percentage)
        syncInput()
    }
}

private struct PrivacySettingsView: View {
    @ObservedObject var pluginData: PluginDataManagementModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @Binding var clipboardCollectionEnabled: Bool
    @Binding var clipboardCollectionPaused: Bool
    @Binding var clipboardRetention: ClipboardRetention
    let clipboardCollectionStatus: String
    let clearHistory: () -> Void
    let turnOffHistory: (Bool) -> Void
    let excludedApplications: [String]
    let addExcludedApplication: (String) -> Void
    let removeExcludedApplication: (String) -> Void
    @State private var excludedBundleID = ""
    @State private var confirmEnable = false
    @State private var confirmDisable = false
    let exclusionsFocus: UUID?
    let openURL: (URL) -> Bool
    var backgroundOperationsStatus: HostBackgroundOperationsStatus = .notEnabled
    var backgroundOperationsError: String?
    var backgroundOperationsEnabling = false
    var manageBackgroundOperations: () -> Void = {}

    @State private var showsBundleIDEntry = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView { HostScrolled {
            // Three separate layers of authority (#151), as the Privacy board
            // lays them out: what macOS lets Spinnet do, what Spinnet itself
            // collects, what each Plugin uses. Each layer is titled above its
            // card.
            VStack(alignment: .leading, spacing: 0) {
                Text(localized("Three separate layers of authority: what macOS lets Spinnet do, what Spinnet itself collects, and what each Plugin may use."))
                    .hostFont(size: 12.5)
                    .lineSpacing(2)
                    .foregroundStyle(HostStyle.Chrome.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)

                layerHeading(localized("macOS grants Spinnet"), title: localized("System Permissions"),
                             detail: localized("Authority macOS gives Spinnet itself. Plugins never ask macOS directly."))
                    .padding(.top, 20)
                VStack(spacing: 0) {
                    ForEach(PluginSystemPermission.allCases, id: \.self) { permission in
                        let granted = privacy.isGranted(permission)
                        let status = privacy.statusTitle(for: permission)
                        PermissionRow(
                            tile: Self.tile(for: permission), title: permission.localizedTitle,
                            status: granted ? localized("Granted") : localized("Not granted"),
                            tone: granted ? .good : .neutral,
                            detail: permission.localizedExplanation,
                            note: !granted && status != localized("\(permission.localizedTitle) required") ? status : nil,
                            actionTitle: privacy.actionTitle(for: permission),
                            action: { privacy.performAction(for: permission, openURL: openURL) },
                            restart: privacy.offersRestart(for: permission) ? privacy.restart : nil)
                        SettingsRowDivider()
                    }
                    HostBackgroundOperationsPermissionView(status: backgroundOperationsStatus,
                        error: backgroundOperationsError, working: backgroundOperationsEnabling, manage: manageBackgroundOperations)
                    SettingsRowDivider()
                    Text(localized("Input Monitoring is not requested. Screen Recording and app-specific Automation are requested only for an explicit feature action."))
                        .hostFont(size: 11.5)
                        .foregroundStyle(HostStyle.Chrome.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 10)
                        .padding(.bottom, 14)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
                .settingsCard()

                layerHeading(localized("Spinnet collects"), title: localized("Sensitive Data Collection"),
                             detail: localized("Host-owned data such as Clipboard History always needs its own opt-in."))
                    .padding(.top, 24)
                clipboardCard

                layerHeading(localized("Plugins use"), title: localized("Plugin Access & Data"),
                             detail: localized("Each Plugin gets only the Capabilities you grant it, Plugin-wide."))
                    .padding(.top, 24)
                PluginDataManagementView(model: pluginData, privacy: privacy)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 2)
                    .settingsCard()
            }
            .frame(width: 680, alignment: .leading)
            .padding(.top, 24)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        } }
        .onAppear { if exclusionsFocus != nil { proxy.scrollTo("clipboard-exclusions", anchor: .top) } }
        .onChange(of: exclusionsFocus) { _ in proxy.scrollTo("clipboard-exclusions", anchor: .top) }
        }
    }

    /// A layer's label, title and what it covers, above its card.
    private func layerHeading(_ label: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).panelSectionLabel().padding(.bottom, 2)
            Text(title).hostFont(size: 15, weight: .bold).tracking(-0.15)
                .foregroundStyle(HostStyle.Chrome.label)
                .accessibilityAddTraits(.isHeader)
            Text(detail).hostFont(size: 12).foregroundStyle(HostStyle.Chrome.secondary).padding(.top, 2)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    private static func tile(for permission: PluginSystemPermission) -> PermissionRow.Tile {
        switch permission {
        case .accessibility: return .init(icon: .handPalm, top: 0x5AA3FF, bottom: 0x1A62E0)
        case .screenRecording: return .init(icon: .scan, top: 0xFF8F8F, bottom: 0xE5484D)
        }
    }

    /// The collection state at a glance: a coloured dot and the status.
    private var collectionTint: Color {
        !clipboardCollectionEnabled ? HostStyle.Chrome.tertiary : clipboardCollectionPaused ? .orange : .green
    }

    private var clipboardCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localized("Collect Clipboard History")).hostFont(size: 13, weight: .semibold)
                        .foregroundStyle(HostStyle.Chrome.label)
                    HStack(spacing: 6) {
                        Circle().fill(collectionTint).frame(width: 7, height: 7)
                        Text(clipboardCollectionStatus).hostFont(size: 11.5)
                            .foregroundStyle(clipboardCollectionEnabled && !clipboardCollectionPaused
                                             ? HostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A) : HostStyle.Chrome.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle(localized("Collect Clipboard History"), isOn: Binding(get: { clipboardCollectionEnabled }, set: { value in
                    if value { confirmEnable = true } else { confirmDisable = true }
                }))
                    .labelsHidden()
                    .alert(localized("Collect Clipboard History?"), isPresented: $confirmEnable) {
                        Button(localized("Enable Collection")) { clipboardCollectionPaused = false; clipboardCollectionEnabled = true }
                        Button(localized("Cancel"), role: .cancel) {}
                    } message: {
                        Text(localized("Spinnet will retain text, URLs, images, rich text, file references, and embedded binary content on this Mac. Source application and copy time are recorded, but not window or document titles. Finder files are not cloned. Default retention is 24 hours. Passwords, Keychain Access, excluded applications, and concealed or transient items are skipped. Plugins need separate type-scoped access, including to entries retained before their grant."))
                    }
                    .alert(localized("Turn off Clipboard History?"), isPresented: $confirmDisable) {
                        Button(localized("Turn Off and Retain")) { turnOffHistory(false) }
                        Button(localized("Turn Off and Delete"), role: .destructive) { turnOffHistory(true) }
                        Button(localized("Cancel"), role: .cancel) {}
                    } message: {
                        Text(localized("Collection stops. Retained entries still expire on schedule and remain available to authorized Plugins. Plugin grants do not change."))
                    }
                    .toggleStyle(.switch)
                    .accessibilityLabel(localized("Collect Clipboard History"))
                    .accessibilityValue(clipboardCollectionEnabled ? localized("On") : localized("Off"))
            }
            .padding(.vertical, 12)
            SettingsRowDivider()
            HStack(spacing: 12) {
                Text(localized("Pause collection")).hostFont(size: 13).frame(maxWidth: .infinity, alignment: .leading)
                Toggle(localized("Pause collection"), isOn: $clipboardCollectionPaused)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityLabel(localized("Pause Clipboard History collection"))
                    .accessibilityValue(clipboardCollectionPaused ? localized("Paused") : localized("Running"))
            }
            .frame(height: 44)
            .disabled(!clipboardCollectionEnabled)
            SettingsRowDivider()
            HStack(spacing: 12) {
                Text(localized("Keep entries for")).hostFont(size: 13).frame(maxWidth: .infinity, alignment: .leading)
                SettingsCapsulePicker(label: localized("Clipboard retention"), selection: $clipboardRetention,
                                      options: ClipboardRetention.allCases, title: { localized(key: $0.rawValue) })
            }
            .frame(height: 44)
            .disabled(!clipboardCollectionEnabled)
            SettingsRowDivider()
            Text(localized("Stored only on this Mac. Spinnet does not sync history through iCloud or Plugins."))
                .hostFont(size: 11.5).foregroundStyle(HostStyle.Chrome.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10).padding(.bottom, 12)
            SettingsRowDivider()
            Text(localized("Excluded Applications")).hostFont(size: 13, weight: .semibold)
                .foregroundStyle(HostStyle.Chrome.label)
                .padding(.top, 12)
                .id("clipboard-exclusions")
            Text(localized("New copies made in these Apps are skipped. Passwords and Keychain Access are always excluded."))
                .hostFont(size: 11.5).foregroundStyle(HostStyle.Chrome.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            VStack(spacing: 0) {
                ForEach(excludedApplications, id: \.self) { bundleID in
                    let app = Self.installedApp(bundleID)
                    HStack(spacing: 10) {
                        Group {
                            if let icon = app?.icon {
                                Image(nsImage: icon).resizable()
                            } else {
                                Image(systemName: "app.dashed").foregroundStyle(HostStyle.Chrome.tertiary)
                            }
                        }
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                        Text(app?.name ?? bundleID).hostFont(size: 13).foregroundStyle(HostStyle.Chrome.label)
                            .help(bundleID)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if ClipboardHistoryStore.defaultExcludedApplications.contains(bundleID) {
                            Text(localized("Default")).hostFont(size: 11.5).foregroundStyle(HostStyle.Chrome.tertiary)
                        } else {
                            Button { removeExcludedApplication(bundleID) } label: {
                                Phosphor(.xCircle, size: 15)
                                    .foregroundStyle(HostStyle.Chrome.tertiary)
                                    .frame(width: 24, height: 24).contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(localized("Remove"))
                            .accessibilityLabel(localized("Remove exclusion for \(bundleID)"))
                        }
                    }
                    .frame(height: 34)
                }
            }
            .padding(.top, 6)
            HStack(spacing: 8) {
                Menu {
                    Button(localized("Choose Application…")) { chooseExcludedApplication() }
                    Button(localized("Enter Bundle Identifier…")) { showsBundleIDEntry = true }
                } label: {
                    HStack(spacing: 6) {
                        Phosphor(.plus, size: 13)
                        Text(localized("Add App…"))
                    }
                    .hostFont(size: 12, weight: .semibold)
                    .foregroundStyle(HostStyle.Chrome.label)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(Capsule().fill(HostStyle.Chrome.well(0.08)))
                    .contentShape(Capsule())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(localized("Exclude an App"))
                .popover(isPresented: $showsBundleIDEntry, arrowEdge: .bottom) {
                    HStack {
                        TextField(localized("Application bundle identifier"), text: $excludedBundleID)
                            .frame(width: 240)
                            .accessibilityLabel(localized("Excluded application bundle identifier"))
                            .onSubmit(addTypedExclusion)
                        Button(localized("Add"), action: addTypedExclusion)
                            .disabled(excludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(14)
                }
                Spacer(minLength: 0)
                ClipboardHistoryClearButton(action: clearHistory)
                    .buttonStyle(.plain)
                    .hostFont(size: 13, weight: .semibold)
                    .foregroundStyle(HostStyle.Chrome.refused)
            }
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 2)
        .settingsCard()
    }

    private func addTypedExclusion() {
        let typed = excludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        addExcludedApplication(typed)
        excludedBundleID = ""
        showsBundleIDEntry = false
    }

    /// An excluded App's name and icon, when it is installed.
    private static func installedApp(_ bundleID: String) -> (name: String, icon: NSImage)? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") // Not localized: a file extension
        return (name, NSWorkspace.shared.icon(forFile: url.path))
    }

    private func chooseExcludedApplication() {
        let panel = HostDialogs.makeOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = localized("Exclude Application")
        if panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier {
            addExcludedApplication(bundleID)
        }
    }

}

private struct AboutSettingsView: View {
    let metadata: ApplicationMetadata
    let activation: ActivationModel
    @ObservedObject var releases: SpinnetReleaseChecksModel
    let openURL: (URL) -> Bool
    var body: some View {
        ScrollView { HostScrolled {
            // One column (#152): which Spinnet this is, its own update
            // check, the Activation Code and the licence.
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 20) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 88, height: 88)
                        .background {
                            Circle()
                                .fill(RadialGradient(colors: [Color(red: 90 / 255, green: 150 / 255, blue: 244 / 255).opacity(0.55), .clear],
                                                     center: .center, startRadius: 0, endRadius: 43))
                                .frame(width: 124, height: 124)
                                .blur(radius: 8)
                        }
                        .accessibilityLabel(localized("\(metadata.name) application icon"))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(metadata.name).hostFont(size: 24, weight: .bold).tracking(-0.48)
                            .foregroundStyle(HostStyle.Chrome.strongLabel)
                            .accessibilityLabel(metadata.name)
                        Text(metadata.versionAndBuild).hostFont(size: 13).foregroundStyle(HostStyle.Chrome.secondary)
                            .padding(.top, 2)
                            .accessibilityLabel(metadata.versionAndBuild)
                        Text(metadata.description).hostFont(size: 13).foregroundStyle(HostStyle.Chrome.label)
                            .padding(.top, 6)
                            .fixedSize(horizontal: false, vertical: true).accessibilityLabel(metadata.description)
                        Button { _ = openURL(metadata.sourceURL) } label: {
                            HStack(spacing: 7) {
                                Phosphor(.githubLogo, size: 15)
                                Text(localized("Source on GitHub"))
                                Phosphor(.arrowSquareOut, size: 12)
                                    .foregroundStyle(HostStyle.Chrome.secondary)
                            }
                            .hostFont(size: 12.5, weight: .semibold)
                            .foregroundStyle(HostStyle.Chrome.label)
                            .padding(.horizontal, 13)
                            .frame(height: 28)
                            .background(Capsule().fill(HostStyle.Chrome.well(0.08)))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                        .accessibilityLabel(localized("Source on GitHub"))
                        .accessibilityHint(localized("Open Spinnet's source repository in the default browser."))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(22)
                .settingsCard(cornerRadius: 20)

                VStack(alignment: .leading, spacing: 6) {
                    SettingsSectionLabel(title: localized("Spinnet updates"))
                    SpinnetReleaseChecksSection(releases: releases)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 2)
                        .settingsCard()
                }

                VStack(alignment: .leading, spacing: 6) {
                    SettingsSectionLabel(title: localized("Activation"))
                    ActivationSection(activation: activation, openURL: openURL)
                }

                VStack(alignment: .leading, spacing: 6) {
                    SettingsSectionLabel(title: localized("Licence and credits"))
                    VStack(spacing: 0) {
                        aboutRow(title: localized("Licence"), value: metadata.licence)
                        SettingsRowDivider()
                        aboutRow(title: localized("Acknowledgements"), value: metadata.acknowledgements)
                        SettingsRowDivider()
                        aboutRow(title: localized("Copyright"), value: metadata.copyright)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 2)
                    .settingsCard()
                }
            }
            .frame(width: 640, alignment: .leading)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        } }
    }

    private func aboutRow(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).hostFont(size: 13, weight: .semibold).foregroundStyle(HostStyle.Chrome.label)
                .frame(width: 140, alignment: .leading)
            Text(value).hostFont(size: 13).foregroundStyle(HostStyle.Chrome.secondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityLabel(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 11)
    }
}

/// A page's title and what it is for. The shell shows the page's title
/// above its stage (#143), so a page header draws nothing; a section that
/// heads part of a page, such as Developer on General, passes its own title
/// font and is drawn as a section label with its description.
@ViewBuilder
func pageHeader(title: String, description: String, titleFont: Font? = nil) -> some View {
    if let titleFont {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(titleFont).accessibilityAddTraits(.isHeader)
            Text(description).hostFont(HostStyle.TextStyle.secondary).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).accessibilityLabel(description)
        }
    }
}

extension View {
    /// The glass card that groups a Settings page's rows (#143).
    func settingsCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(SettingsCardModifier(cornerRadius: cornerRadius))
    }
}

struct SettingsCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    @Environment(\.settingsStage) private var stage

    /// The boards' card: white at 74% over the stage blurred by 30 and
    /// saturated, a top highlight, a hairline ring and a soft shadow.
    func body(content: Content) -> some View {
        content.background {
            StageGlass(stageSize: stage.size, cornerRadius: cornerRadius, veil: 0.74, blur: 30, saturation: 1.7,
                       soft: stage.soft)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(HostStyle.increaseContrast ? Color.primary.opacity(0.4) : HostStyle.Chrome.line(0.06),
                                      lineWidth: 0.5)
                }
                .shadow(color: HostStyle.Chrome.shadow.opacity(0.14), radius: 16, y: 12)
        }
    }
}

/// The small-caps label above a group of cards on a Settings page.
struct SettingsSectionLabel: View {
    let title: String
    var body: some View {
        Text(title).panelSectionLabel()
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The wallpaper every Settings page sits on: a soft blue gradient with
/// blurred light, the Host canvas's desktop, in Light and Dark.
struct SettingsStage: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    var soft = false

    var body: some View {
        GeometryReader { proxy in
            // The Menu and Appearance stage flows; the content pages' stays.
            if !soft {
                FlowingStage(size: proxy.size, dark: colorScheme == .dark)
            } else if let image = SettingsStagePainter.image(size: proxy.size, scale: displayScale, dark: colorScheme == .dark,
                                                             soft: soft) {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Glass on the Settings stage, as the boards draw it with
/// `backdrop-filter: blur() saturate()` under a white veil: the stage
/// itself, blurred and saturated, cut to the shape, under the veil. Only
/// the stage lies behind these panels, so drawing it again is exact.
struct StageGlass: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    let stageSize: CGSize
    /// The coordinate space the glass is placed in, and where the stage's
    /// top-left corner is in it.
    var space: String = StageGlass.space
    var stageOrigin: CGPoint = .zero
    let cornerRadius: CGFloat
    let veil: Double
    var blur: CGFloat = 40
    var saturation: Double = 1.8
    var soft = false

    var body: some View {
        GeometryReader { proxy in
            let placed = proxy.frame(in: .named(space))
            let frame = placed.offsetBy(dx: -stageOrigin.x, dy: -stageOrigin.y)
            ZStack(alignment: .topLeading) {
                if HostStyle.reduceTransparency {
                    Color(nsColor: HostStyle.opaqueLight)
                } else {
                    if !soft {
                        FlowingStage(size: stageSize, dark: colorScheme == .dark, blur: blur, saturation: saturation)
                            .offset(x: -frame.minX, y: -frame.minY)
                    } else if let image = SettingsStagePainter.image(size: stageSize, scale: displayScale, dark: colorScheme == .dark,
                                                                     soft: soft, blur: blur, saturation: saturation) {
                        Image(decorative: image, scale: displayScale)
                            .resizable()
                            .frame(width: stageSize.width, height: stageSize.height)
                            .offset(x: -frame.minX, y: -frame.minY)
                    }
                    HostStyle.Chrome.glass(veil)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            // The stage image is as large as the stage; clipping hides the
            // rest but does not stop it taking clicks meant for the controls
            // laid out before this glass.
            .allowsHitTesting(false)
            .overlay {
                // The boards' inset top highlight.
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [HostStyle.Chrome.highlight, .clear],
                                                 startPoint: .top, endPoint: .init(x: 0.5, y: 0.05)), lineWidth: 1)
            }
        }
    }

    static let space = "settings-stage"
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

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// A short state beside a setting's title: green when it is in place,
/// orange when it needs the user, grey otherwise. Colour adds to the words.
struct SettingsStatusPill: View {
    enum Tone { case neutral, good, attention }
    let text: String
    var tone: Tone = .neutral

    /// The boards' state pill: 20 high, green for Granted, a quiet grey
    /// otherwise, orange when the user is needed.
    var body: some View {
        let foreground: Color = switch tone {
        case .good: HostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A)
        case .attention: HostStyle.dynamic(light: 0x9A4A00, dark: 0xFFB45C)
        case .neutral: HostStyle.Chrome.secondary
        }
        let fill: Color = switch tone {
        case .good: Color(red: 30 / 255, green: 158 / 255, blue: 74 / 255).opacity(0.13)
        case .attention: Color(red: 217 / 255, green: 106 / 255, blue: 0).opacity(0.13)
        case .neutral: HostStyle.Chrome.well(0.07)
        }
        Text(text)
            .hostFont(size: 11, weight: .semibold)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(fill))
    }
}
