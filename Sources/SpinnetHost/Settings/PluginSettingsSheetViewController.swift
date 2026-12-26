import AppKit
import SpinnetCore

extension PluginManifest {
    var capturesScreen: Bool { commands.contains { $0.hostServiceID == "screen.capture" } }
}

final class PluginSettingsSheetViewController: HostViewController {
    struct Contents {
        var icon: MenuItemIcon?
        var usedSlots: String?
        var settings: PluginSettingsModel?
        var screenshots: ScreenshotSettingsModel?
        var connections: ExternalAppConnectionsModel?
        var data: PluginDataManagementModel?
    }

    let manifest: PluginManifest
    private let contents: Contents
    private let onDone: () -> Void
    private var connectionRows: [String: PluginConnectionRowView] = [:]

    private(set) var settingsPage: PluginSettingsPageView?
    private(set) lazy var done = HostCapsuleButton(title: localized("Done"), role: .accent) { [weak self] in self?.finish() }
    private lazy var clear = PrivacyFooterLink(localized("Clear Data"), accessibilityLabel: localized("Clear \(manifest.name) data"),
                                               destructive: true) { [weak self] in self?.clearData() }
    private let clearSize = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private lazy var foot = SettingsSheetFootView(links: [clear, clearSize], buttons: [done])

    init(manifest: PluginManifest, contents: Contents = Contents(), onDone: @escaping () -> Void) {
        self.manifest = manifest
        self.contents = contents
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    convenience init(model: SettingsWindowModel, manifest: PluginManifest, onDone: @escaping () -> Void) {
        let contents = Contents(
            icon: MenuItemIcon(manifest: manifest, packageRoot: model.editor.installedPlugins.packageRoot(manifest.id)),
            usedSlots: model.menuEditor.usedSlots(of: manifest.id),
            settings: model.pluginSettingsModel(for: manifest),
            screenshots: manifest.capturesScreen ? model.screenshots : nil,
            connections: model.renewConnectionSettings(for: manifest),
            data: model.pluginData
        )
        self.init(manifest: manifest, contents: contents, onDone: onDone)
        view.updateHostEnvironment { $0.textScale = CGFloat(model.appearance.textScale) }
        observe(model.appearance)
        textScale = { [weak model] in model.map { CGFloat($0.appearance.textScale) } }
    }

    private var textScale: () -> CGFloat? = { nil }

    override func loadView() {
        let content = PrivacyVerticalLayout()
        let connections = (contents.connections?.rows ?? []).map(connectionRow)
        if !connections.isEmpty { content.append(PluginAccessListView.card(connections)) }
        if contents.settings != nil || contents.screenshots != nil {
            let page = PluginSettingsPageView(model: contents.settings, screenshots: contents.screenshots, parent: self)
            settingsPage = page
            content.append(page, top: connections.isEmpty ? 0 : HostStyle.Settings.Space.s5)
        }
        let header = SettingsSheetHeaderView(badge: SettingsSheetHeaderView.badge(contents.icon), title: manifest.name,
                                             subtitle: contents.usedSlots.map { localized("\(manifest.version), used in \($0)") } ?? manifest.version)
        done.shortcut = .defaultAction
        let sheet = SettingsSheetView(width: settingsPage == nil ? SettingsSheetView.width : HostStyle.Settings.pluginSheetWidth,
                                      header: header, content: content, foot: foot)
        sheet.onKeyEquivalent = { [weak self] in self?.handleUndo($0) ?? false }
        sheet.setAccessibilityElement(true)
        sheet.setAccessibilityRole(.group)
        sheet.setAccessibilityLabel(localized("Plugin Settings for \(manifest.name)"))
        view = sheet
        if let model = contents.connections { observe(model) }
        if let data = contents.data {
            observe(data)
            data.measure(manifest)
        }
        if let settings = contents.settings { observe(settings) }
        applyModelState()
    }

    override func applyModelState() {
        if let scale = textScale(), view.hostEnvironment.textScale != scale { view.updateHostEnvironment { $0.textScale = scale } }
        for row in contents.connections?.rows ?? [] { connectionRows[row.id]?.update(row.status) }
        let kept = contents.data?.entries.first { $0.id == manifest.id }?.kept ?? PluginKeptData()
        clear.isHidden = kept.hasNothingToClear
        clearSize.isHidden = kept.bytes == 0
        clearSize.text = kept.bytes == 0 ? "" : PluginKeptData.size(kept.bytes)
        foot.invalidatePrivacyLayout()
    }

    private func connectionRow(_ row: ExternalAppConnectionsModel.Row) -> PluginConnectionRowView {
        let view = PluginConnectionRowView(name: row.check.app.displayName) { [weak self] in self?.contents.connections?.connect(row.id) }
        view.update(row.status)
        connectionRows[row.id] = view
        return view
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        contents.connections?.refresh()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshConnections), name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        NotificationCenter.default.removeObserver(self, name: NSApplication.didBecomeActiveNotification, object: nil)
        contents.connections?.close()
    }

    @objc private func refreshConnections() { contents.connections?.refresh() }

    private func clearData() {
        view.window?.makeFirstResponder(nil)
        contents.data?.clear(manifest.id)
    }

    private func finish() {
        if view.window?.firstResponder is NSTextView { view.window?.makeFirstResponder(nil) }
        if let unresolved = contents.settings?.finish() {
            settingsPage?.layoutSubtreeIfNeeded()
            settingsPage?.focus(unresolved)
            return
        }
        onDone()
    }

    private func handleUndo(_ event: NSEvent) -> Bool {
        if contents.settings?.history.handle(event, in: view.window) == true { return true }
        guard SettingsUndoHistory.isUndo(event), let undo = contents.data?.undo, undo.isOffering else { return false }
        undo.undo()
        return true
    }
}
