import AppKit
import SpinnetCore

/// One sheet for a Plugin, in two parts: its settings and its access. Every
/// change applies at once and ⌘Z takes it back, so there is only Done.
final class PluginSettingsSheetViewController: HostViewController {
    enum Part: Int { case settings, access }

    /// What the sheet shows besides access, and what its foot does.
    struct Contents {
        var icon: MenuItemIcon?
        /// "Slots 3 and 6".
        var usedSlots: String?
        /// The update that brought this version and left new access undecided.
        var update: PluginUpdatesModel.Record?
        var settings: PluginSettingsModel?
        var screenshots: ScreenshotSettingsModel?
        /// Checks the Plugin's Apps anew each time its access to them changed.
        var connections: () -> ExternalAppConnectionsModel? = { nil }
        var data: PluginDataManagementModel?
    }

    let manifest: PluginManifest
    private let privacy: PrivacyPermissionsModel
    private let contents: Contents
    private let onDone: () -> Void
    private let history: SettingsUndoHistory
    private var part: Part
    private var connections: ExternalAppConnectionsModel?
    private var connectionRows: [String: PluginConnectionRowView] = [:]

    private(set) var settingsPage: PluginSettingsPageView?
    private(set) var accessList: PluginAccessListView?
    private(set) lazy var done = HostCapsuleButton(title: localized("Done"), role: .accent) { [weak self] in self?.finish() }
    private lazy var clear = PrivacyFooterLink(localized("Clear Data"), accessibilityLabel: localized("Clear \(manifest.name) data"),
                                               destructive: true) { [weak self] in self?.clearData() }
    private let clearSize = HostLabel(style: HostStyle.Settings.Font.bodySm, color: HostStyle.Chrome.secondary)
    private lazy var foot = SettingsSheetFootView(links: [clear, clearSize], buttons: [done])

    init(manifest: PluginManifest, privacy: PrivacyPermissionsModel, contents: Contents = Contents(), opensAccess: Bool = false,
         onDone: @escaping () -> Void) {
        self.manifest = manifest
        self.privacy = privacy
        self.contents = contents
        self.onDone = onDone
        history = contents.settings?.history ?? SettingsUndoHistory()
        part = opensAccess ? .access : .settings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    /// The sheet over the Settings window, or over the sheet of a Menu Item.
    convenience init(model: SettingsWindowModel, manifest: PluginManifest, opensAccess: Bool = false,
                     onDone: @escaping () -> Void) {
        let plugins = model.editor.installedPlugins
        let pending = model.privacy.pendingCapabilityRequests(for: manifest)
        let contents = Contents(
            icon: MenuItemIcon(manifest: manifest, packageRoot: plugins.packageRoot(manifest.id)),
            usedSlots: model.menuEditor.usedSlots(of: manifest.id),
            update: pending.isEmpty ? nil : model.pluginUpdates.history.last {
                $0.pluginID == manifest.id && $0.toVersion == manifest.version && $0.leftNewAccessUndecided
            },
            settings: model.pluginSettingsModel(for: manifest),
            screenshots: manifest.commands.contains { $0.hostCommand?.captureSource != nil } ? model.screenshots : nil,
            connections: { [weak model] in model?.renewConnectionSettings(for: manifest) },
            data: model.pluginData
        )
        self.init(manifest: manifest, privacy: model.privacy, contents: contents,
                  opensAccess: opensAccess || !pending.isEmpty, onDone: onDone)
        view.updateHostEnvironment { $0.textScale = CGFloat(model.appearance.textScale) }
        observe(model.appearance)
        textScale = { [weak model] in model.map { CGFloat($0.appearance.textScale) } }
    }

    private var textScale: () -> CGFloat? = { nil }

    // MARK: Building

    override func loadView() {
        renewConnections()
        let access = currentAccess
        let hasSettings = contents.settings != nil || contents.screenshots != nil
        let hasAccess = !access.isEmpty || connections != nil
        let isCompact = !hasSettings && PluginAccessListView.fitsCompactSheet(access)
        let content = PrivacyVerticalLayout()
        if hasSettings {
            let page = PluginSettingsPageView(model: contents.settings, screenshots: contents.screenshots, parent: self)
            settingsPage = page
            content.append(page)
        }
        if hasAccess {
            let list = PluginAccessListView(pluginName: manifest.name, access: access, state: accessState, isCompact: isCompact,
                                            trailingRows: { [weak self] in self?.rowsForConnections(leading: $0) ?? [] }) { [weak self] in
                self?.decide($0, granted: $1)
            }
            accessList = list
            content.append(list)
        }
        if !hasSettings && !hasAccess {
            content.append(PluginAccessListView.card([SettingsControlRow(title: localized("Asks for no access"))]))
        }
        var parts: CapsuleSegmentedControl?
        if hasSettings && hasAccess {
            parts = CapsuleSegmentedControl(titles: [localized("Settings"), localized("Access")], selectedIndex: part.rawValue) { [weak self] in
                self?.show(Part(rawValue: $0) ?? .settings)
            }
        } else {
            part = hasSettings ? .settings : .access
        }
        self.parts = parts
        let header = SettingsSheetHeaderView(badge: SettingsSheetHeaderView.badge(contents.icon), title: manifest.name,
                                             subtitle: subtitle, accessory: parts)
        done.shortcut = .defaultAction
        let sheet = SettingsSheetView(width: isCompact ? SettingsSheetView.width : HostStyle.Settings.pluginSheetWidth,
                                      header: header, content: content, foot: foot)
        // Both parts keep the height of the taller one, so the control that
        // changes them stays under the pointer.
        sheet.contentFloor = { [weak self] width in
            max(self?.settingsPage?.contentHeight(forWidth: width) ?? 0, self?.accessList?.contentHeight(forWidth: width) ?? 0)
        }
        sheet.onKeyEquivalent = { [weak self] in self?.handleUndo($0) ?? false }
        sheet.setAccessibilityElement(true)
        sheet.setAccessibilityRole(.group)
        sheet.setAccessibilityLabel(localized("Plugin Settings for \(manifest.name)"))
        view = sheet
        observe(privacy)
        if let data = contents.data {
            observe(data)
            data.measure(manifest)
        }
        if let settings = contents.settings { observe(settings) }
        show(part)
        applyModelState()
    }

    private weak var parts: CapsuleSegmentedControl?

    /// "2.2.0, used in Slots 3 and 6".
    private var subtitle: String {
        if let update = contents.update {
            return Calendar.current.isDateInToday(update.date) ? localized("\(manifest.version), updated today")
                : localized("\(manifest.version), updated \(update.date.formatted(date: .abbreviated, time: .omitted))")
        }
        return contents.usedSlots.map { localized("\(manifest.version), used in \($0)") } ?? manifest.version
    }

    private func show(_ part: Part) {
        self.part = part
        parts?.selectedIndex = part.rawValue
        settingsPage?.isHidden = part != .settings
        accessList?.isHidden = part != .access
        (view as? SettingsSheetView)?.invalidatePrivacyLayout()
        (view as? SettingsSheetView)?.scrollToTop()
    }

    override func applyModelState() {
        if let scale = textScale(), view.hostEnvironment.textScale != scale { view.updateHostEnvironment { $0.textScale = scale } }
        accessList?.update(access: currentAccess, state: accessState)
        for row in connections?.rows ?? [] { connectionRows[row.id]?.update(row.status) }
        let kept = contents.data?.entries.first { $0.id == manifest.id }?.kept ?? PluginKeptData()
        clear.isHidden = kept.isEmpty
        clearSize.isHidden = kept.bytes == 0
        clearSize.text = kept.bytes == 0 ? "" : PluginKeptData.size(kept.bytes)
        foot.invalidatePrivacyLayout()
    }

    // MARK: Access

    private var currentAccess: [PluginAccess] {
        PluginAccess.all(of: manifest, consentedHosts: privacy.consentedHTTPSHosts(for: manifest))
    }

    private var accessState: PluginAccessListView.State {
        let grants = privacy.capabilityGrants(for: manifest)
        let undecided = contents.update == nil ? [] : grants.filter { $0.decision == .notDetermined }
        return .init(on: Set(grants.filter { $0.decision == .granted }.map(\.capability)),
                     fresh: Dictionary(uniqueKeysWithValues: undecided.map { ($0.capability, manifest.version) }))
    }

    private func decide(_ capability: PluginCapability, granted: Bool) {
        let before = privacy.capabilityGrants(for: manifest).first { $0.capability == capability }?.decision ?? .notDetermined
        let after: PluginCapabilityGrantDecision = granted ? .granted : .denied
        history.seal()
        history.record(undo: { [weak self] in self?.set(before, for: capability) }, redo: { [weak self] in self?.set(after, for: capability) })
        set(after, for: capability)
    }

    private func set(_ decision: PluginCapabilityGrantDecision, for capability: PluginCapability) {
        privacy.setCapabilityDecision(decision, for: manifest.id, pluginVersion: manifest.version, capability: capability)
        if capability == .controlExternalApp { renewConnections() }
        applyModelState()
    }

    // MARK: Connections

    private func renewConnections() {
        guard !manifest.externalAppConnections.isEmpty, let model = contents.connections() else { return }
        connections = model
        observe(model)
        if isViewLoaded { model.refresh() }
    }

    private func rowsForConnections(leading: CGFloat) -> [NSView] {
        (connections?.rows ?? []).map { row in
            let view = PluginConnectionRowView(name: row.check.app.displayName, leading: leading) { [weak self] in self?.connections?.connect(row.id) }
            view.update(row.status)
            connectionRows[row.id] = view
            return view
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        connections?.refresh()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshConnections), name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        NotificationCenter.default.removeObserver(self, name: NSApplication.didBecomeActiveNotification, object: nil)
        connections?.close()
    }

    @objc private func refreshConnections() { connections?.refresh() }

    // MARK: Foot and keys

    private func clearData() {
        view.window?.makeFirstResponder(nil)
        contents.data?.clear(manifest.id)
    }

    /// Everything shown is in use before the sheet closes. One that is not
    /// keeps it open, with the keyboard in its field.
    private func finish() {
        if view.window?.firstResponder is NSTextView { view.window?.makeFirstResponder(nil) }
        if let unresolved = contents.settings?.finish() {
            show(.settings)
            settingsPage?.layoutSubtreeIfNeeded()
            settingsPage?.focus(unresolved)
            return
        }
        onDone()
    }

    private func handleUndo(_ event: NSEvent) -> Bool {
        if history.handle(event, in: view.window) { return true }
        guard SettingsUndoHistory.isUndo(event), let undo = contents.data?.undo, undo.isOffering else { return false }
        undo.undo()
        return true
    }
}
