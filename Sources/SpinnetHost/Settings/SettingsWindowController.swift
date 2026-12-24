import AppKit
import Combine
import SpinnetWindowing
import SpinnetCore

final class SettingsWindowController: NSWindowController {
    private(set) var model: SettingsWindowModel
    private var settingsRoot: SettingsRootViewController!
    private var workspaceObservers: [NSObjectProtocol] = []
    private var windowButtons: InsetWindowButtons?

    var onConfigurationChanged: ((HostConfiguration) -> Void)?
    var onConfigurationSaved: ((HostConfiguration) -> Void)?
    var persistConfiguration: ((HostConfiguration) throws -> Void)? {
        get { model.menuEditor.persistConfiguration }
        set { model.menuEditor.persistConfiguration = newValue }
    }
    var persistEndpointGrants: ([PluginCapabilityGrant]) throws -> Void {
        get { model.privacy.persistEndpointGrants }
        set { model.privacy.persistEndpointGrants = newValue }
    }
    var onEndpointConsentSaved: (() -> Void)? {
        get { model.privacy.onEndpointConsentSaved }
        set { model.privacy.onEndpointConsentSaved = newValue }
    }
    var onAppearanceChanged: ((MenuAppearanceConfiguration) -> Void)?
    var onTriggerChanged: ((MenuTriggerConfiguration) -> Void)?
    var onEnabledChanged: ((Bool) -> Void)?
    var onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    var onCapabilityGrantChanged: (([PluginCapabilityGrant]) -> Void)?
    var reviewPluginInstallation: ((URL) throws -> PluginInstallationReview)? {
        get { model.menuEditor.reviewPluginInstallation }
        set { model.menuEditor.reviewPluginInstallation = newValue }
    }
    var installPlugin: ((URL) throws -> PluginManifest)? {
        get { model.menuEditor.installPlugin }
        set { model.menuEditor.installPlugin = newValue }
    }
    var installPluginWithSource: ((URL, PluginInstallationSource) throws -> PluginManifest)? {
        get { model.menuEditor.installPluginWithSource }
        set { model.menuEditor.installPluginWithSource = newValue }
    }
    var applyPluginUpdate: ((PluginUpdateOffer) throws -> PluginManifest)? {
        get { model.menuEditor.applyPluginUpdate }
        set { model.menuEditor.applyPluginUpdate = newValue }
    }
    var onPluginInstalled: ((PluginManifest, ((Error) -> Void)?) -> Void)? {
        get { model.menuEditor.onPluginInstalled }
        set { model.menuEditor.onPluginInstalled = newValue }
    }
    var checkPluginUpdate: ((PluginID) throws -> PluginUpdateCheck)? {
        get { model.pluginUpdates.checkPluginUpdate }
        set { model.pluginUpdates.checkPluginUpdate = newValue }
    }
    var checkPluginUpdates: (([PluginID], @escaping () -> Bool) -> PluginUpdateRun)? {
        get { model.pluginUpdates.checkPluginUpdates }
        set { model.pluginUpdates.checkPluginUpdates = newValue }
    }
    /// Finds an Official Plugin's newest acceptable version for the Welcome Guide.
    var lookUpOfficialPluginRelease: ((OfficialPlugin) throws -> PluginReleaseLookup)? {
        get { model.officialPlugins.lookUpRelease }
        set { model.officialPlugins.lookUpRelease = newValue }
    }
    var listPluginRepository: ((PluginUpdateSource, HostFetchedSections.Cancellation) throws -> PluginRepositoryListing)? {
        get { model.pluginRepositories.listReleases }
        set { model.pluginRepositories.listReleases = newValue }
    }
    var lookUpRepositoryPluginRelease: ((PublishedPlugin, PluginUpdateSource, HostFetchedSections.Cancellation) throws -> PluginReleaseLookup)? {
        get { model.pluginRepositories.lookUpRelease }
        set { model.pluginRepositories.lookUpRelease = newValue }
    }
    var readPublishedPluginIcon: ((PublishedPlugin, PluginUpdateSource, HostFetchedSections.Cancellation) throws -> PublishedPluginIcon?)? {
        get { model.pluginRepositories.readIcon }
        set { model.pluginRepositories.readIcon = newValue }
    }
    /// Schedules General's daily check of every Plugin; asks nothing until due.
    /// From then on Settings summarizes applied updates whenever it is open.
    func startAutomaticPluginUpdateChecks() {
        updateSummaryObservation = model.pluginUpdates.$unshownUpdates
            .filter { !$0.isEmpty }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.presentUpdateSummary() }
        model.pluginUpdates.startAutomaticChecks()
    }
    private var updateSummaryObservation: AnyCancellable?
    private var updateSummaryAlert: NSAlert?
    private var updateReviewObservations: Set<AnyCancellable> = []
    private var shownUpdateReview: UUID?
    private lazy var updateReviewPresenter = HostSheetPresenter(onUserDismiss: { [weak self] in
        guard let self, let id = shownUpdateReview else { return }
        model.pluginUpdates.declineConfirmation(id)
    }, onDidDismiss: { [weak self] in
        guard let self else { return }
        shownUpdateReview = nil
        endUpdateReview()
        DispatchQueue.main.async { [weak self] in self?.presentUpdateReview() }
    })

    private func observeUpdateReviews(in window: NSWindow) {
        let notifications = NotificationCenter.default
        notifications.publisher(for: NSWindow.didBecomeKeyNotification, object: window)
            .merge(with: notifications.publisher(for: NSWindow.didEndSheetNotification, object: window))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.presentUpdateReview() }
            .store(in: &updateReviewObservations)
        model.pluginUpdates.$pendingConfirmation
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.presentUpdateReview() }
            .store(in: &updateReviewObservations)
    }

    private func presentUpdateReview() {
        let pending = model.pluginUpdates.pendingConfirmation
        if let shownUpdateReview, pending?.id != shownUpdateReview || model.isQuitting {
            endUpdateReview()
        }
        guard !model.isQuitting, let window, window.isVisible, window.isKeyWindow,
              window.attachedSheet == nil, !updateReviewPresenter.isPresented,
              let confirmation = pending, let parent = window.contentViewController else { return }
        shownUpdateReview = confirmation.id
        updateReviewPresenter.update(isPresented: true, over: parent) {
            PluginUpdateReviewSheetViewController(confirmation: confirmation, onDecline: { [weak self] in
                self?.model.pluginUpdates.declineConfirmation(confirmation.id)
                self?.endUpdateReview()
            }, onUpdate: { [weak self] in
                self?.model.pluginUpdates.confirmUpdate(confirmation.id)
                self?.endUpdateReview()
            })
        }
    }

    private func endUpdateReview() {
        guard let parent = window?.contentViewController else { return }
        updateReviewPresenter.update(isPresented: false, over: parent) { parent }
    }

    /// Shows the update summary as a sheet on open Settings. Updates applied
    /// while Settings is closed wait until the user opens it; nothing comes
    /// forward on its own.
    private func presentUpdateSummary() {
        guard !model.isQuitting, updateSummaryObservation != nil, updateSummaryAlert == nil,
              let window, window.isVisible, let summary = model.pluginUpdates.updateSummary else { return }
        model.pluginUpdates.updateSummaryShown()
        let alert = HostDialogs.makeAlert()
        alert.messageText = summary.title
        alert.informativeText = summary.message
        alert.addButton(withTitle: localized("OK"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = localized("Don’t show update summaries")
        updateSummaryAlert = alert
        HostScreenPresence.beginSheet(alert, for: window) { [weak self, weak alert] response in
            guard let self, let alert, updateSummaryAlert === alert else { return }
            updateSummaryAlert = nil
            if response != .abort, alert.suppressionButton?.state == .on {
                model.pluginUpdates.showsUpdateSummary = false
            }
            presentUpdateSummary()
        }
    }
    /// About's Spinnet updates, also shown in the Status Item.
    var spinnetUpdates: SpinnetUpdatesModel { model.spinnetUpdates }
    var removePlugin: ((PluginID) throws -> Void)? {
        get { model.menuEditor.removePlugin }
        set { model.menuEditor.removePlugin = newValue }
    }
    var removePluginKeepingData: ((PluginID, Bool) throws -> Void)? {
        get { model.menuEditor.removePluginKeepingData }
        set { model.menuEditor.removePluginKeepingData = newValue }
    }
    var pluginInstallationSource: (PluginID) -> PluginInstallationSource {
        get { model.pluginInstallationSource }
        set { model.pluginInstallationSource = newValue }
    }
    var retainedPluginData: () throws -> [RetainedPluginData] {
        get { model.pluginData.retainedPluginData }
        set { model.pluginData.retainedPluginData = newValue }
    }
    var clearPluginData: ((PluginID) throws -> Void)? {
        get { model.pluginData.clearPluginData }
        set { model.pluginData.clearPluginData = newValue }
    }

    var connectionSettings: ((PluginID) -> ExternalAppConnectionsModel)? {
        get { model.privacy.connectionSettings }
        set { model.privacy.connectionSettings = newValue }
    }

    var automationDenied: (String) -> Bool {
        get { model.automationDenied }
        set { model.automationDenied = newValue }
    }

    var onPluginSettingsChanged: (() -> Void)? {
        get { model.onPluginSettingsChanged }
        set { model.onPluginSettingsChanged = newValue }
    }

    var onScreenshotSettingsChanged: (() -> Void)? {
        get { model.onScreenshotSettingsChanged }
        set { model.onScreenshotSettingsChanged = newValue }
    }

    var onClipboardHistoryChanged: (() -> Void)? {
        get { model.clipboardHistory.onChange }
        set { model.clipboardHistory.onChange = newValue }
    }
    var onClipboardSettingsWillChange: (() throws -> Void)? {
        get { model.clipboardHistory.onWillChange }
        set { model.clipboardHistory.onWillChange = newValue }
    }
    func showPluginSettings(_ pluginID: PluginID) {
        model.selectPage(.menu)
        model.privacy.showPluginSettings(pluginID)
        present()
    }

    var clipboardExclusionsFocus: UUID? { model.clipboardHistory.exclusionsFocus }
    func showClipboardIgnoredApplications() {
        model.clipboardHistory.exclusionsFocus = UUID()
        model.selectPage(.privacyAndPermissions)
        present()
    }
    func clearClipboardHistory(completion: @escaping (String?) -> Void) {
        model.clipboardHistory.clear(completion: completion)
    }

    func deleteClipboardHistory(copyIDs: Set<UUID>, completion: @escaping (String?) -> Void) {
        model.clipboardHistory.delete(copyIDs: copyIDs, completion: completion)
    }

    func saveClipboardHistoryText(_ text: String, editing copyID: UUID, asNew: Bool, completion: @escaping (String?) -> Void) {
        model.clipboardHistory.saveText(text, editing: copyID, asNew: asNew, completion: completion)
    }

    var currentPage: SettingsPage {
        model.page
    }

    #if DEBUG
    /// Setting this adds the Developer section to the General page.
    var developerTools: DeveloperTools? {
        get { model.developerTools }
        set { model.developerTools = newValue }
    }
    #endif

    var launchAtLogin: LaunchAtLoginModel { model.launchAtLogin }
    var interfaceLanguage: InterfaceLanguageModel { model.interfaceLanguage }
    /// The saved Show Status Item preference.
    var showsStatusItem: Bool {
        get { model.showsStatusItem }
        set { model.showsStatusItem = newValue }
    }
    var onShowsStatusItemChanged: ((Bool) -> Void)? {
        get { model.onShowsStatusItemChanged }
        set { model.onShowsStatusItemChanged = newValue }
    }

    var onEndedTaskRetentionChanged: ((EndedTaskRetention) -> Void)? {
        get { model.onEndedTaskRetentionChanged }
        set { model.onEndedTaskRetentionChanged = newValue }
    }

    var permissionGuidePresented: Bool { model.privacy.permissionGuidePresented }
    var welcomeGuidePresented: Bool { model.welcomeGuide.isPresented }
    /// Restores what a relaunch left open, or opens the Welcome Guide when
    /// it is owed. True when Settings should show.
    func openAtLaunch() -> Bool { model.openAtLaunch() }
    var clipboardCollectionEnabled: Bool {
        get { model.clipboardHistory.collectionEnabled }
        set { model.clipboardHistory.collectionEnabled = newValue }
    }
    var clipboardCollectionPaused: Bool {
        get { model.clipboardHistory.collectionPaused }
        set { model.clipboardHistory.collectionPaused = newValue }
    }
    var clipboardRetention: ClipboardRetention {
        get { model.clipboardHistory.retention }
        set { model.clipboardHistory.retention = newValue }
    }
    var pendingPresetSetup: PendingPresetSetup? { model.menuEditor.pendingPresetSetup }
    var editingMenuIndex: Int? { model.menuEditor.editingMenuIndex }
    var selectedMenuIndex: Int { model.menuEditor.selectedMenuIndex }
    var placementMessage: String? { model.menuEditor.placementMessage }

    init(
        editor: HostConfigurationEditor,
        metadata: ApplicationMetadata = .current,
        capabilityGrantStore: PluginCapabilityGrantStore = PluginCapabilityGrantStore(),
        defaults: UserDefaults = .standard,
        clipboardHistoryStore: ClipboardHistoryStore? = nil,
        loginItem: LoginItemService = AppBundleLoginItemService(),
        interfaceLanguage: InterfaceLanguageModel? = nil,
        openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        credentialStore: PluginCredentialStore? = nil,
        pluginSettingsStore: PluginSettingsStore? = nil,
        pluginStorage: PluginStorage? = nil,
        activation: ActivationModel? = nil
    ) {
        model = SettingsWindowModel(
            editor: editor,
            metadata: metadata,
            capabilityGrantStore: capabilityGrantStore,
            defaults: defaults,
            clipboardHistoryStore: clipboardHistoryStore,
            loginItem: loginItem,
            interfaceLanguage: interfaceLanguage,
            activation: activation
        )
        model.credentialStore = credentialStore
        model.pluginSettingsStore = pluginSettingsStore
        model.pluginStorage = pluginStorage

        // 1280 × 800 with no title bar: the window buttons sit on the
        // native sidebar, centred in the 52-point header beside the page
        // title. The Menu page needs the width for the Menu and the Library.
        let window = SettingsHostWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_280, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = HostStyle.Chrome.window
        super.init(window: window)
        let header = HostStyle.Settings.headerHeight
        windowButtons = InsetWindowButtons(window: window, firstCenter: CGPoint(x: HostStyle.Settings.Space.s5 + 7, y: header / 2))

        settingsRoot = SettingsRootViewController(model: model, openURL: openURL)
        window.title = localized("Spinnet Settings")
        window.isReleasedWhenClosed = false
        // Mark Settings as an auxiliary window for Stage Manager.
        window.collectionBehavior.insert(.auxiliary)
        window.minSize = NSSize(width: 1_280, height: 720)
        window.setAccessibilityLabel(localized("Spinnet Settings"))
        window.setAccessibilityHelp(
            localized("Use the Settings navigation to switch between General, Menu, Appearance, Privacy & Permissions, and About.")
        )
        settingsRoot.view.frame = window.contentView?.bounds ?? .zero
        window.contentViewController = settingsRoot
        window.dismissOpenMenuPanel = { [weak settingsRoot] in settingsRoot?.dismissOpenMenuPanel() ?? false }
        window.setContentSize(NSSize(width: 1_280, height: 800))
        window.initialFirstResponder = settingsRoot.selectedNavigationButton
        model.menuEditor.onConfigurationChanged = { [weak self] configuration in
            self?.onConfigurationChanged?(configuration)
        }
        model.menuEditor.onConfigurationSaved = { [weak self] configuration in
            guard let self else { return }
            if let saved = self.onConfigurationSaved { saved(configuration) }
            else { self.onConfigurationChanged?(configuration) }
        }
        model.appearance.onChange = { [weak self] appearance in
            self?.onAppearanceChanged?(appearance)
        }
        model.trigger.onChange = { [weak self] configuration in
            self?.onTriggerChanged?(configuration)
        }
        model.trigger.onEnabledChange = { [weak self] isEnabled in
            self?.onEnabledChanged?(isEnabled)
        }
        model.onMouseCaptureChanged = { [weak self] isCapturing, capture in
            self?.onMouseCaptureChanged?(isCapturing, capture)
        }
        model.privacy.onGrantsChanged = { [weak self] grants in
            self?.onCapabilityGrantChanged?(grants)
        }
        let workspaceNotifications = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification
        ] {
            workspaceObservers.append(
                workspaceNotifications.addObserver(forName: name, object: nil, queue: .main) { [weak model] _ in
                    model?.trigger.refreshConflicts()
                    model?.menuEditor.refreshMenuSlots()
                }
            )
        }
        observeUpdateReviews(in: window)
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController is not decoded from a nib")
    }

    deinit {
        let workspaceNotifications = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(workspaceNotifications.removeObserver)
    }

    func present() {
        refreshForApplicationActivation()
        model.trigger.refreshConflicts()
        model.menuEditor.refreshMenuSlots()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        settingsRoot.applyModelState()
        settingsRoot.focusNavigation()
        HostScreenPresence.activateSpinnet()
        presentUpdateSummary()
    }

    func refreshMenuSlots() { model.menuEditor.refreshMenuSlots() }

    /// Takes down every sheet and alert so AppKit lets Spinnet quit. Open
    /// Settings that Spinnet is about to reopen shows again after the relaunch.
    func prepareToQuit(relaunching: Bool) {
        model.prepareToQuit(reopeningSettings: relaunching && window?.isVisible == true)
        endUpdateReview()
        if let alert = updateSummaryAlert {
            updateSummaryAlert = nil
            window?.endSheet(alert.window, returnCode: .abort)
        }
        settingsRoot.applyModelState()
    }
    /// Brings them back when the quit was cancelled.
    func cancelQuit() {
        model.cancelQuit()
        settingsRoot.applyModelState()
        presentUpdateReview()
    }

    var activation: ActivationModel { model.activation }

    /// Opens About with its Activation Code field focused.
    func presentActivation() {
        select(page: .about)
        present()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: ActivationModel.focusCodeField, object: nil)
        }
    }

    func refreshSystemPermissionStatus() {
        model.privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
        model.privacy.refreshBackgroundOperationsStatusAsynchronously()
    }

    /// Permission changes take effect immediately; service status reads must
    /// not hold up the window activation and input event loop.
    func refreshForApplicationActivation() {
        refreshSystemPermissionStatus()
        model.launchAtLogin.refreshAsynchronously()
    }

    /// The observable Settings window seam used by host-level UI tests.
    var presentationSnapshot: SettingsWindowSnapshot {
        var visibleRegions: [SettingsRegion] = [.navigation]
        if currentPage.showsEditorMode {
            visibleRegions.append(.editorMode)
        }
        visibleRegions.append(.pageContent)

        return SettingsWindowSnapshot(
            page: currentPage,
            navigationPages: SettingsPage.allCases,
            visibleRegions: visibleRegions,
            focusOrder: SettingsPage.allCases.map { .navigation($0) } + [.pageContent],
            initialFocus: .navigation(currentPage),
            editorModeIsNonExecuting: true,
            accessibleNames: model.accessibleNames
        )
    }

    func select(page: SettingsPage) {
        model.selectPage(page)
        settingsRoot.applyModelState()
        settingsRoot.focusNavigation()
    }

    var capabilityGrants: [PluginCapabilityGrant] {
        model.privacy.capabilityGrants
    }

    func setCapabilityDecision(
        _ decision: PluginCapabilityGrantDecision,
        for pluginID: PluginID,
        pluginVersion: String,
        capability: PluginCapability
    ) {
        model.privacy.setCapabilityDecision(
            decision,
            for: pluginID,
            pluginVersion: pluginVersion,
            capability: capability
        )
    }
}

private final class SettingsHostWindow: HostWindow {
    var dismissOpenMenuPanel: (() -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.charactersIgnoringModifiers == "\u{1B}", !event.isARepeat,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty, attachedSheet == nil,
           (firstResponder as? NSTextInputClient)?.hasMarkedText() != true,
           (firstResponder as? ShortcutPartCaptureView)?.isRecording != true,
           dismissOpenMenuPanel?() == true {
            return
        }
        super.sendEvent(event)
    }
}
