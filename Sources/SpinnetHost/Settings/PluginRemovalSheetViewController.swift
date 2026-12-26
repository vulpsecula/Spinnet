import AppKit
import SpinnetCore

/// Asks about the data a Plugin keeps before it is removed. A Plugin that
/// keeps nothing never gets here.
final class PluginRemovalSheetViewController: HostViewController {
    private(set) lazy var keepsData = GeneralSettingsToggle(label: localized("Keep its data")) { [weak self] _ in self?.updateButton() }
    private(set) lazy var remove = HostCapsuleButton(title: "", role: .accent) { [weak self] in
        guard let self else { return }
        self.onRemove(self.keepsData.isOn)
    }
    private let removalTitle: String
    private let consequence: String?
    private let kept: PluginKeptData
    private let icon: MenuItemIcon?
    private let onRemove: (Bool) -> Void
    private let onCancel: () -> Void

    init(title: String, consequence: String?, kept: PluginKeptData, icon: MenuItemIcon?,
         onRemove: @escaping (Bool) -> Void, onCancel: @escaping () -> Void) {
        removalTitle = title
        self.consequence = consequence
        self.kept = kept
        self.icon = icon
        self.onRemove = onRemove
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    convenience init(model: SettingsWindowModel, removal: PendingPluginRemoval) {
        let installer = model.pluginInstaller
        let plugins = model.editor.installedPlugins
        let icon = plugins.manifest(removal.pluginID)
            .map { MenuItemIcon(manifest: $0, packageRoot: plugins.packageRoot(removal.pluginID)) }
        self.init(title: localized("Remove \(removal.name)?"), consequence: installer.removalConsequence, kept: removal.kept, icon: icon,
                  onRemove: { [weak installer] in installer?.confirmRemoval(keepingData: $0) },
                  onCancel: { [weak installer] in installer?.cancelRemoval() })
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        keepsData.isOn = true
        let row = SettingsControlRow(title: localized("Keep its data"), detail: kept.summary, controls: [keepsData])
        let rows = PrivacyVerticalLayout()
        rows.append(row)
        let content = PrivacyVerticalLayout()
        content.append(PrivacyCardLayout(content: rows))
        let cancel = HostCapsuleButton(title: localized("Cancel"), action: onCancel)
        cancel.shortcut = .cancelAction
        view = SettingsSheetView(header: SettingsSheetHeaderView(badge: SettingsSheetHeaderView.badge(icon),
                                                                 title: removalTitle, subtitle: consequence),
                                 content: content, foot: SettingsSheetFootView(buttons: [cancel, remove]))
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel(removalTitle)
        updateButton()
    }

    /// Return removes only while nothing is lost.
    private func updateButton() {
        let keeps = keepsData.isOn
        remove.title = keeps ? localized("Remove") : localized("Remove and Delete Data")
        remove.role = keeps ? .accent : .destructive
        remove.shortcut = keeps ? .defaultAction : nil
        remove.superview?.needsLayout = true
    }
}
