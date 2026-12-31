import AppKit
import Combine
import SpinnetWindowing
import SpinnetCore

final class SettingsWindowController: NSWindowController {
    private(set) var model: SettingsWindowModel
    private let openURL: (URL) -> Bool
    private var settingsRoot: SettingsRootViewController?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var windowButtons: InsetWindowButtons?

    var onConfigurationChanged: ((HostConfiguration) -> Void)?
    var onConfigurationSaved: ((HostConfiguration) -> Void)?
    var persistConfiguration: ((HostConfiguration) throws -> Void)? {
        get { model.menuEditor.persistConfiguration }
        set { model.menuEditor.persistConfiguration = newValue }
    }
    var persistPluginConsents: ([PluginConsent]) throws -> Void {
        get { model.privacy.persistPluginConsents }
        set { model.privacy.persistPluginConsents = newValue }
    }
    var onEndpointConsentSaved: (() -> Void)? {
        get { model.privacy.onEndpointConsentSaved }
        set { model.privacy.onEndpointConsentSaved = newValue }
    }
    var onAppearanceChanged: ((MenuAppearanceConfiguration) -> Void)?
    var onTriggerChanged: ((MenuTriggerConfiguration) -> Void)?
    var onEnabledChanged: ((Bool) -> Void)?
    var onMouseCaptureChanged: ((Bool, MouseButtonCaptureSession) -> Void)?
    func startAutomaticPluginUpdateChecks() {
        model.pluginUpdates.startAutomaticChecks()
    }
    var spinnetUpdates: SpinnetUpdatesModel { model.spinnetUpdates }
    var undo: HostUndoPresenter { model.undo }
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
    func hasPluginSettings(_ manifest: PluginManifest) -> Bool { model.hasPluginSettings(manifest) }
    func showPluginSettings(_ pluginID: PluginID) {
        model.selectPage(.menu)
        model.showPluginSettings(pluginID)
        present()
    }

    func showMenuSlot(at index: Int, for app: AppBundleIdentifier?) {
        model.selectPage(.menu)
        model.menuEditor.showSlot(at: index, for: app)
        present()
    }

    var clipboardExclusionsFocus: UUID? { model.clipboardHistory.exclusionsFocus }
    func showClipboardIgnoredApplications() {
        model.clipboardHistory.exclusionsFocus = UUID()
        model.selectPage(.privacyAndPermissions)
        present()
    }
    func turnOnClipboardCollection() {
        model.clipboardHistory.setCollecting(true)
        guard model.clipboardHistory.asksBeforeCollecting else { return }
        select(page: .privacyAndPermissions)
        present()
    }
    func clearClipboardHistory(completion: @escaping (String?) -> Void) {
        model.clipboardHistory.clear(completion: completion)
    }

    func deleteClipboardHistory(copyIDs: Set<UUID>, completion: @escaping (String?) -> Void) {
        model.clipboardHistory.delete(copyIDs: copyIDs, completion: completion)
    }

    func setClipboardHistoryPinned(_ pinned: Bool, copyIDs: Set<UUID>, completion: @escaping (String?) -> Void) {
        model.clipboardHistory.setPinned(pinned, copyIDs: copyIDs, completion: completion)
    }

    func saveClipboardHistoryText(_ text: String, editing copyID: UUID, asNew: Bool, completion: @escaping (String?) -> Void) {
        model.clipboardHistory.saveText(text, editing: copyID, asNew: asNew, completion: completion)
    }

    var currentPage: SettingsPage {
        model.page
    }

    #if DEBUG
    var developerTools: DeveloperTools? {
        get { model.developerTools }
        set { model.developerTools = newValue }
    }
    #endif

    var launchAtLogin: LaunchAtLoginModel { model.launchAtLogin }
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

    var welcomeGuidePresented: Bool { model.welcomeGuide.isPresented }
    func openAtLaunch() -> Bool { model.openAtLaunch() }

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

        self.openURL = openURL
        super.init(window: nil)
        shouldCascadeWindows = false
        model.openURL = openURL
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
    }

    // NSWindowController calls `loadWindow` for the first use of `window` only
    // when there is a nib name.
    override var windowNibName: NSNib.Name? { "Settings" } // Not localized: never read as a file

    /// Settings may never be opened, and its window is much of what Spinnet
    /// would hold in memory, so it is made when first needed.
    override func loadWindow() {
        let window = SettingsHostWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_280, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = HostStyle.Chrome.window
        let header = HostStyle.Settings.headerHeight
        windowButtons = InsetWindowButtons(window: window, firstCenter: CGPoint(x: HostStyle.Settings.Space.s5 + 7, y: header / 2))

        let settingsRoot = SettingsRootViewController(model: model, openURL: openURL)
        self.settingsRoot = settingsRoot
        window.title = localized("Spinnet Settings")
        window.isReleasedWhenClosed = false
        window.autorecalculatesKeyViewLoop = true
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
        window.center()
        self.window = window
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
        settingsRoot?.applyModelState()
        settingsRoot?.focusNavigation()
        HostScreenPresence.activateSpinnet()
    }

    func importConfiguration(_ file: URL) {
        select(page: .general)
        present()
        model.configurationTransfer.read(file)
    }

    func refreshMenuSlots() { model.menuEditor.refreshMenuSlots() }

    func prepareToQuit(relaunching: Bool) {
        model.prepareToQuit(reopeningSettings: relaunching && isWindowLoaded && window?.isVisible == true)
        settingsRoot?.applyModelState()
    }
    func cancelQuit() {
        model.cancelQuit()
        settingsRoot?.applyModelState()
    }

    var activation: ActivationModel { model.activation }

    func presentActivation() {
        select(page: .about)
        present()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: ActivationModel.focusCodeField, object: nil)
        }
    }

    func refreshSystemPermissionStatus() {
        model.privacy.refreshSystemPermissionStatus()
    }

    /// Permission changes take effect immediately; service status reads must
    /// not hold up the window activation and input event loop.
    func refreshForApplicationActivation() {
        refreshSystemPermissionStatus()
        model.launchAtLogin.refreshAsynchronously()
    }

    func select(page: SettingsPage) {
        model.selectPage(page)
        settingsRoot?.applyModelState()
        settingsRoot?.focusNavigation()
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
