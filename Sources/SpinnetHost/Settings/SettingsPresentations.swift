import AppKit
import SpinnetCore

/// Reconciles the Settings models with the window's modal sheets and alerts.
@MainActor
final class SettingsPresentations {
    private enum Sheet: Equatable {
        case agreement(PluginManifest), pluginSettings(PluginManifest), installation(PendingPluginInstallation)
        case removal(PendingPluginRemoval), collection, welcomeGuide, slot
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
        } else if let sheet = nextSheet {
            present(sheet, over: parent)
        }
    }

    private var nextSheet: Sheet? {
        if let manifest = model.privacy.pluginAwaitingAgreement { return .agreement(manifest) }
        if let manifest = model.privacy.pluginSettingsManifest { return .pluginSettings(manifest) }
        if let installation = model.menuEditor.pendingInstallation { return .installation(installation) }
        if let removal = model.menuEditor.pluginPendingRemoval { return .removal(removal) }
        if model.clipboardHistory.asksBeforeCollecting { return .collection }
        if model.welcomeGuide.isPresented { return .welcomeGuide }
        if model.menuEditor.editingMenuIndex != nil { return .slot }
        return nil
    }

    private func wants(_ sheet: Sheet) -> Bool {
        switch sheet {
        case .agreement(let manifest): model.privacy.pluginAwaitingAgreement == manifest
        case .pluginSettings(let manifest): model.privacy.pluginSettingsManifest == manifest
        case .installation(let installation): model.menuEditor.pendingInstallation == installation
        case .removal(let removal): model.menuEditor.pluginPendingRemoval == removal
        case .collection: model.clipboardHistory.asksBeforeCollecting
        case .welcomeGuide: model.welcomeGuide.isPresented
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
                                                onCancel: model.menuEditor.cancelPendingInstallation,
                                                onInstall: model.menuEditor.confirmPendingInstallation)
            case .removal(let removal): PluginRemovalSheetViewController(model: model, removal: removal)
            case .collection: ClipboardCollectionSheetViewController(model: model.clipboardHistory)
            case .welcomeGuide: WelcomeGuideSheetViewController(model: model, openURL: openURL,
                                                              openAccessibilitySettings: openAccessibilitySettings)
            case .slot: SlotConfigurationSheetViewController(model: model)
            }
        }
    }

    private func userDismissed(_ sheet: Sheet) {
        guard !model.isQuitting, wants(sheet) else { return }
        let editor = model.menuEditor
        switch sheet {
        case .agreement: model.privacy.cancelAgreement()
        case .pluginSettings: model.closePluginSettings()
        case .installation: editor.cancelPendingInstallation()
        case .removal: editor.cancelPluginRemoval()
        case .collection: model.clipboardHistory.cancelCollecting()
        case .welcomeGuide: model.welcomeGuide.skip()
        case .slot:
            if editor.pendingPresetSetup != nil { editor.cancelPresetSetup() }
            else { editor.editingMenuIndex = nil }
        }
    }

    var nextAlert: HostAlertContent? {
        let editor = model.menuEditor
        if let result = editor.installationResult {
            return HostAlertContent(title: result.title, message: result.message, buttons: [
                .init(title: localized("OK"), role: .cancel, id: "installation")
            ])
        }
        if editor.slotPendingDeletion != nil {
            return HostAlertContent(title: editor.deletionTitle, message: editor.deletionMessage, buttons: [
                .init(title: localized("Cancel"), role: .cancel, id: "cancel-deletion"),
                .init(title: localized("Delete Slot"), role: .destructive, id: "delete")
            ])
        }
        if let replacement = editor.presetPendingReplacement {
            return HostAlertContent(title: localized("Replace Menu Item in Slot \(replacement.slotIndex + 1)?"),
                                    message: editor.replacementMessage, buttons: [
                .init(title: localized("Cancel"), role: .cancel, id: "cancel-replacement"),
                .init(title: localized("Replace"), role: .destructive, isDefault: true, id: "replace")
            ])
        }
        if model.confirmsAppearanceReset {
            return HostAlertContent(title: localized("Reset Appearance?"), message: "", buttons: [
                .init(title: localized("Cancel"), role: .cancel, id: "cancel-appearance-reset"),
                .init(title: localized("Reset"), isDefault: true, id: "reset-appearance")
            ])
        }
        // The Configuration Sheet of the added Menu Item comes first.
        if editor.editingMenuIndex == nil, let reminder = model.accessReminder { return reminder.alert }
        return nil
    }

    func performAlertAction(_ id: String) {
        let editor = model.menuEditor
        switch id {
        case "installation": editor.installationResult = nil
        case "cancel-deletion": editor.cancelSlotDeletion()
        case "delete": editor.confirmSlotDeletion()
        case "cancel-replacement": editor.cancelPresetReplacement()
        case "replace": editor.confirmPresetReplacement()
        case "cancel-appearance-reset": model.confirmsAppearanceReset = false
        case "reset-appearance":
            model.confirmsAppearanceReset = false
            model.appearance.reset()
        case "dismiss-access": model.dismissAccessReminder()
        case "resolve-access": model.resolveAccessReminder(openURL: openURL)
        default: preconditionFailure("Unknown Settings alert action") // Not localized: an internal invariant
        }
    }
}
