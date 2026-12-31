import AppKit
import SpinnetCore

/// The one owner of what is attached to the Settings window, one sheet or alert
/// at a time.
@MainActor
final class SettingsPresentations {
    private enum Sheet: Equatable {
        case agreement(PluginManifest), pluginSettings(PluginManifest), installation(PendingPluginInstallation)
        case removal(PendingPluginRemoval), addRepository, repositoryReview(PendingPluginInstallation)
        case updateReview(PluginUpdatesModel.Confirmation), collection, clearing(Int), welcomeGuide, slot
        case configurationImport(PendingConfigurationImport)
    }

    private let model: SettingsWindowModel
    private let openURL: (URL) -> Bool
    private let openAccessibilitySettings: () -> Void
    private var activeSheet: Sheet?
    private var presenter: HostSheetPresenter?
    private var endingPresenter: HostSheetPresenter?
    private let alertPresenter = HostAlertPresenter()
    private var presentingAlert = false
    private var sheetObservation: NSObjectProtocol?

    init(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool,
         openAccessibilitySettings: @escaping () -> Void) {
        self.model = model
        self.openURL = openURL
        self.openAccessibilitySettings = openAccessibilitySettings
    }

    deinit {
        if let sheetObservation { NotificationCenter.default.removeObserver(sheetObservation) }
    }

    func update(over parent: SettingsRootViewController) {
        guard let window = parent.view.window else { return }
        if sheetObservation == nil {
            sheetObservation = NotificationCenter.default.addObserver(forName: NSWindow.didEndSheetNotification,
                                                                      object: window, queue: .main) { [weak parent] _ in
                MainActor.assumeIsolated { parent?.setNeedsModelUpdate() }
            }
        }
        if let activeSheet, model.isQuitting || !wants(activeSheet) {
            if presenter?.isPresented == true { endingPresenter = presenter }
            self.activeSheet = nil
            presenter = nil
            endingPresenter?.update(isPresented: false, over: parent) {
                preconditionFailure("Closing a Settings sheet") // Not localized: an internal invariant
            }
        }

        let alert = model.isQuitting ? nil : nextAlert
        if presentingAlert || alert == nil {
            alertPresenter.update(alert, over: window, action: { [weak self] in self?.performAlertAction($0) })
            presentingAlert = alert != nil
        }
        guard !model.isQuitting, activeSheet == nil, endingPresenter == nil, window.attachedSheet == nil else { return }
        if let alert {
            guard window.isVisible else { return }
            alertPresenter.update(alert, over: window, action: { [weak self] in self?.performAlertAction($0) })
            presentingAlert = true
        } else if let sheet = nextSheet(isVisible: window.isVisible) {
            present(sheet, over: parent)
        }
    }

    private func nextSheet(isVisible: Bool) -> Sheet? {
        if let manifest = model.privacy.pluginAwaitingAgreement { return .agreement(manifest) }
        if let manifest = model.privacy.pluginSettingsManifest { return .pluginSettings(manifest) }
        if let installation = model.pluginInstaller.pendingInstallation { return .installation(installation) }
        if let removal = model.pluginInstaller.pendingRemoval { return .removal(removal) }
        if model.pluginRepositories.asksForRepository { return .addRepository }
        if isVisible, let review = model.pluginRepositories.pendingReview { return .repositoryReview(review) }
        if isVisible, let confirmation = model.pluginUpdates.pendingConfirmation { return .updateReview(confirmation) }
        if let pending = model.configurationTransfer.pendingImport { return .configurationImport(pending) }
        if model.clipboardHistory.asksBeforeCollecting { return .collection }
        if let count = model.clipboardHistory.clearingCount { return .clearing(count) }
        if model.welcomeGuide.isPresented { return .welcomeGuide }
        if model.menuEditor.editingMenuIndex != nil { return .slot }
        return nil
    }

    private func wants(_ sheet: Sheet) -> Bool {
        switch sheet {
        case .agreement(let manifest): model.privacy.pluginAwaitingAgreement == manifest
        case .pluginSettings(let manifest): model.privacy.pluginSettingsManifest == manifest
        case .installation(let installation): model.pluginInstaller.pendingInstallation == installation
        case .removal(let removal): model.pluginInstaller.pendingRemoval == removal
        case .addRepository: model.pluginRepositories.asksForRepository
        case .repositoryReview(let review): model.pluginRepositories.pendingReview == review
        case .updateReview(let confirmation): model.pluginUpdates.pendingConfirmation?.id == confirmation.id
        case .collection: model.clipboardHistory.asksBeforeCollecting
        case .clearing(let count): model.clipboardHistory.clearingCount == count
        // On a new Mac the guide is open when a configuration file is.
        case .welcomeGuide: model.welcomeGuide.isPresented && model.configurationTransfer.pendingImport == nil
        case .configurationImport(let pending): model.configurationTransfer.pendingImport == pending
        case .slot: model.menuEditor.editingMenuIndex != nil
        }
    }

    private func present(_ sheet: Sheet, over parent: SettingsRootViewController) {
        let presenter = HostSheetPresenter(onUserDismiss: { [weak self] in self?.userDismissed(sheet) },
                                          onDidDismiss: { [weak self, weak parent] in
            self?.endingPresenter = nil
            self?.activeSheet = nil
            self?.presenter = nil
            parent?.setNeedsModelUpdate()
        })
        self.presenter = presenter
        activeSheet = sheet
        presenter.update(isPresented: true, over: parent) {
            switch sheet {
            case .agreement(let manifest):
                PluginReviewSheetViewController(allowing: model.privacy.missingAccess(of: manifest), of: manifest,
                                                addedHosts: model.privacy.addedHTTPSHosts(for: manifest),
                                                icon: MenuItemIcon(manifest: manifest, packageRoot: model.editor.installedPlugins.packageRoot(manifest.id)),
                                                appearance: model.appearance,
                                                onCancel: model.privacy.cancelAgreement, onAllow: model.privacy.agree)
            case .pluginSettings(let manifest):
                PluginSettingsSheetViewController(model: model, manifest: manifest) { [model] in model.closePluginSettings() }
            case .installation(let installation):
                PluginReviewSheetViewController(installations: [installation], appearance: model.appearance,
                                                onCancel: model.pluginInstaller.cancelPendingInstallation,
                                                onInstall: model.pluginInstaller.confirmPendingInstallation)
            case .removal(let removal): PluginRemovalSheetViewController(model: model, removal: removal)
            case .addRepository:
                AddRepositorySheetViewController(repositories: model.pluginRepositories) { [model] in
                    model.pluginRepositories.asksForRepository = false
                }
            case .repositoryReview(let review):
                PluginReviewSheetViewController(installations: [review], appearance: model.appearance,
                                                onCancel: model.pluginRepositories.cancelReview,
                                                onInstall: model.pluginRepositories.confirmReview)
            case .updateReview(let confirmation):
                PluginReviewSheetViewController(confirmation: confirmation, appearance: model.appearance,
                                                onDecline: { [model] in model.pluginUpdates.declineConfirmation(confirmation.id) },
                                                onUpdate: { [model] in model.pluginUpdates.confirmUpdate(confirmation.id) })
            case .collection: ClipboardCollectionSheetViewController(model: model.clipboardHistory)
            case .clearing(let count):
                ClipboardHistoryClearSheetViewController(count: count) { [model] answer in
                    if answer == .confirmed { model.clipboardHistory.confirmClearing() }
                    else { model.clipboardHistory.cancelClearing() }
                }
            case .welcomeGuide: WelcomeGuideSheetViewController(model: model, openURL: openURL,
                                                              openAccessibilitySettings: openAccessibilitySettings)
            case .slot: SlotConfigurationSheetViewController(model: model)
            case .configurationImport(let pending):
                ConfigurationImportSheetViewController(pending, appearance: model.appearance,
                                                       onCancel: model.configurationTransfer.cancelImport,
                                                       onImport: model.configurationTransfer.confirmImport)
            }
        }
    }

    private func userDismissed(_ sheet: Sheet) {
        guard !model.isQuitting, wants(sheet) else { return }
        let editor = model.menuEditor
        switch sheet {
        case .agreement: model.privacy.cancelAgreement()
        case .pluginSettings: model.closePluginSettings()
        case .installation: model.pluginInstaller.cancelPendingInstallation()
        case .removal: model.pluginInstaller.cancelRemoval()
        case .addRepository: model.pluginRepositories.asksForRepository = false
        case .repositoryReview: model.pluginRepositories.cancelReview()
        case .updateReview(let confirmation): model.pluginUpdates.declineConfirmation(confirmation.id)
        case .collection: model.clipboardHistory.cancelCollecting()
        case .clearing: model.clipboardHistory.cancelClearing()
        case .welcomeGuide: model.welcomeGuide.skip()
        case .configurationImport: model.configurationTransfer.cancelImport()
        case .slot:
            if editor.pendingPresetSetup != nil { editor.cancelPresetSetup() }
            else { editor.editingMenuIndex = nil }
        }
    }

    var nextAlert: HostAlertContent? {
        if let result = model.pluginInstaller.installationResult {
            return HostAlertContent(title: result.title, message: result.message, buttons: [
                .init(title: localized("OK"), role: .cancel, id: "installation")
            ])
        }
        return nil
    }

    func performAlertAction(_ id: String) {
        switch id {
        case "installation": model.pluginInstaller.installationResult = nil
        default: preconditionFailure("Unknown Settings alert action") // Not localized: an internal invariant
        }
    }
}
