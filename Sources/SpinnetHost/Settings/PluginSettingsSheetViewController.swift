import AppKit
import SpinnetCore

final class PluginSettingsSheetViewController: HostViewController {
    private let model: SettingsWindowModel?
    private let privacy: PrivacyPermissionsModel
    private let onDone: () -> Void
    private let onCancel: () -> Void
    private var manifest: PluginManifest?
    private var settings: PluginSettingsModel?
    private var settingsView: PluginSheetContentView?
    private var permissionsPage: PluginPermissionsPageView?
    private var cancelButton: PluginSheetButton?
    private weak var storageSection: PluginStorageSectionView?
    private weak var connectionsSection: ExternalAppConnectionsSectionView?
    private let size = NSSize(width: 600, height: 640)

    init(model: SettingsWindowModel) {
        self.model = model
        privacy = model.privacy
        onDone = model.finishPluginSettings
        onCancel = model.closePluginSettings
        super.init(nibName: nil, bundle: nil)
        observe(model)
        observe(model.privacy)
        observe(model.appearance)
    }

    init(privacy: PrivacyPermissionsModel, manifest: PluginManifest, onDone: @escaping () -> Void,
         onCancel: @escaping () -> Void, connections: ExternalAppConnectionsModel? = nil, requiresConnection: Bool = false,
         screenshotSettings: ScreenshotSettingsModel? = nil, settings: PluginSettingsModel? = nil,
         storage: PluginStorageModel? = nil) {
        model = nil
        self.privacy = privacy
        self.onDone = onDone
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
        installContent(manifest: manifest, connections: connections, requiresConnection: requiresConnection,
                       screenshots: screenshotSettings, settings: settings, storage: storage)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let root = HostView()
        root.frame.size = size
        view = root
        preferredContentSize = size
        applyModelState()
        if let settingsView, settingsView.superview == nil { embed(settingsView) }
    }

    override func applyModelState() {
        guard let model else { return }
        let scale = CGFloat(model.appearance.textScale)
        if view.hostEnvironment.textScale != scale { view.updateHostEnvironment { $0.textScale = scale } }
        guard let manifest = privacy.pluginSettingsManifest else {
            closePermissions()
            settingsView?.removeFromSuperview()
            settingsView = nil
            settings = nil
            self.manifest = nil
            return
        }
        if self.manifest != manifest {
            installContent(manifest: manifest, connections: model.connectionSettingsModel(for: manifest),
                           requiresConnection: model.connectionSetupRequired,
                           screenshots: manifest.commands.contains { $0.hostCommand?.captureSource != nil } ? model.screenshots : nil,
                           settings: model.pluginSettingsModel(for: manifest),
                           storage: model.pluginStorageModel(for: manifest))
        }
        cancelButton?.isHidden = settings == nil && !model.connectionSetupRequired
        settingsView?.needsLayout = true
    }

    private func installContent(manifest: PluginManifest, connections: ExternalAppConnectionsModel?, requiresConnection: Bool,
                                screenshots: ScreenshotSettingsModel?, settings: PluginSettingsModel?, storage: PluginStorageModel?) {
        closePermissions()
        settingsView?.removeFromSuperview()
        self.manifest = manifest
        self.settings = settings

        var sections: [NSView] = []
        if let screenshots { sections.append(ScreenshotSettingsSectionView(model: screenshots)) }
        if let settings { sections.append(PluginSettingsFormView(model: settings, parent: self)) }
        if let connections {
            let section = ExternalAppConnectionsSectionView(model: connections)
            sections.append(section)
            connectionsSection = section
        }
        sections.append(PluginPermissionsLinkView(pluginName: manifest.name) { [weak self] in self?.openPermissions() })
        if let storage {
            let section = PluginStorageSectionView(model: storage, pluginName: manifest.name)
            sections.append(section)
            storageSection = section
        }
        let cancel = PluginSheetButton(localized("Cancel"), shortcut: .cancel, action: onCancel)
        cancel.isHidden = settings == nil && !requiresConnection
        cancelButton = cancel
        let complete = PluginSheetButton(settings == nil ? localized("Done") : localized("Save"), shortcut: .defaultAction) { [weak self] in
            guard let self, self.settings?.save() != false else { return }
            self.onDone()
        }
        let content = PluginSheetContentView(height: 640, header: [pluginSheetLabel(localized("Plugin Settings"), .title)],
                                             document: PluginSheetStack(sections, spacing: 16), footer: [
                                                PluginSheetRow([cancel, PluginSheetRow.spacer(), complete])
                                             ])
        settingsView = content
        if isViewLoaded { embed(content) }
    }

    private func embed(_ child: NSView) {
        child.frame = view.bounds
        child.autoresizingMask = [.width, .height]
        view.addSubview(child)
    }

    private func openPermissions() {
        guard permissionsPage == nil, let manifest else { return }
        let page = PluginPermissionsPageView(privacy: privacy, manifest: manifest) { [weak self] in self?.closePermissions() }
        view.window?.makeFirstResponder(nil)
        settingsView?.isHidden = true
        permissionsPage = page
        embed(page)
    }

    private func closePermissions() {
        guard let permissionsPage else { return }
        permissionsPage.removeFromSuperview()
        self.permissionsPage = nil
        settingsView?.isHidden = false
        connectionsSection?.refresh()
        storageSection?.refresh()
    }
}
