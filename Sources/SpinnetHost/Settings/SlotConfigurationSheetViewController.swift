import AppKit
import SpinnetCore

final class SlotConfigurationSheetViewController: HostViewController {
    private struct SheetTarget: Equatable {
        let slotIndex: Int
        let app: AppBundleIdentifier?
        let presetPluginID: PluginID?
    }

    private let model: SettingsWindowModel?
    private var target: SheetTarget?
    private var contentView: SlotConfigurationSheetContentView?
    private var pluginSettingsPresenter: HostSheetPresenter?
    private let sheetSize = NSSize(width: 540, height: 600)

    init(model: SettingsWindowModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        observe(model)
        observe(model.menuEditor)
        observe(model.privacy)
        observe(model.screenshots)
        observe(model.appearance)
    }

    init(
        editor: HostConfigurationEditor,
        app: AppBundleIdentifier? = nil,
        slotIndex: Int,
        presetPluginID: PluginID? = nil,
        permissionModel: PrivacyPermissionsModel? = nil,
        onSaved: @escaping (MenuItemSaveDraft) throws -> Void,
        onCancel: @escaping () -> Void = {},
        credentialStore: PluginCredentialStore? = nil,
        pluginSettings: (PluginManifest) -> [String: JSONValue] = { _ in [:] },
        onOpenPluginSettings: ((PluginManifest) -> Void)? = nil
    ) {
        model = nil
        super.init(nibName: nil, bundle: nil)
        let content = SlotConfigurationSheetContentView(
            editor: editor,
            app: app,
            slotIndex: slotIndex,
            presetPluginID: presetPluginID,
            permissionModel: permissionModel,
            onSaved: onSaved,
            onDismiss: onCancel,
            credentialStore: credentialStore,
            pluginSettings: pluginSettings,
            onOpenPluginSettings: onOpenPluginSettings,
            parent: self
        )
        contentView = content
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let root = SlotSheetContainerView()
        root.frame.size = sheetSize
        view = root
        preferredContentSize = sheetSize
        applyModelState()
        if let contentView, contentView.superview == nil { embed(contentView) }
    }

    override func applyModelState() {
        guard let model else { return }
        let scale = CGFloat(model.appearance.textScale)
        if view.hostEnvironment.textScale != scale {
            view.updateHostEnvironment { $0.textScale = scale }
        }
        guard let index = model.menuEditor.editingMenuIndex else {
            closePluginSettings()
            contentView?.removeFromSuperview()
            contentView = nil
            target = nil
            return
        }
        let nextTarget = SheetTarget(
            slotIndex: index,
            app: model.menuEditor.editedAppID,
            presetPluginID: model.menuEditor.pendingPresetSetup?.pluginID
        )
        if target != nextTarget || contentView == nil {
            closePluginSettings()
            contentView?.removeFromSuperview()
            target = nextTarget
            let content = SlotConfigurationSheetContentView(
                editor: model.editor,
                app: nextTarget.app,
                slotIndex: nextTarget.slotIndex,
                presetPluginID: nextTarget.presetPluginID,
                permissionModel: model.privacy,
                onSaved: model.saveMenuItem,
                onDismiss: { [weak self] in self?.dismissSlotSheet() },
                credentialStore: model.credentialStore,
                pluginSettings: { [store = model.pluginSettingsStore] manifest in
                    manifest.resolvedSettings(stored: store?.values(for: manifest.id) ?? [:])
                },
                onOpenPluginSettings: { [weak self] manifest in
                    self?.openPluginSettings(for: manifest)
                },
                parent: self
            )
            contentView = content
            if isViewLoaded { embed(content) }
        }
    }

    private func embed(_ child: NSView) {
        child.frame = view.bounds
        child.autoresizingMask = [.width, .height]
        view.addSubview(child)
    }

    private func dismissSlotSheet() {
        guard let model else { return }
        let editor = model.menuEditor
        if editor.pendingPresetSetup != nil {
            editor.cancelPresetSetup()
        } else {
            editor.editingMenuIndex = nil
        }
    }

    private func openPluginSettings(for manifest: PluginManifest) {
        guard let model, view.window != nil, pluginSettingsPresenter == nil else { return }
        let presenter = HostSheetPresenter(
            onUserDismiss: { [model] in model.closePluginSettings() },
            onDidDismiss: { [weak self, model] in
                self?.pluginSettingsPresenter = nil
                if let store = model.pluginSettingsStore, let content = self?.contentView,
                   content.draft.manifest?.id == manifest.id {
                    content.updatePluginSettings(manifest.resolvedSettings(stored: store.values(for: manifest.id)))
                }
            }
        )
        pluginSettingsPresenter = presenter
        presenter.update(isPresented: true, over: self) { [weak self, model] in
            let controller = PluginSettingsSheetViewController(
                privacy: model.privacy,
                manifest: manifest,
                onDone: { [weak self, model] in
                    model.closePluginSettings()
                    self?.closePluginSettings()
                },
                onCancel: { [weak self, model] in
                    model.closePluginSettings()
                    self?.closePluginSettings()
                },
                connections: model.connectionSettingsModel(for: manifest),
                screenshotSettings: manifest.commands.contains { $0.hostCommand?.captureSource != nil }
                    ? model.screenshots : nil,
                settings: model.pluginSettingsModel(for: manifest),
                storage: model.pluginStorageModel(for: manifest)
            )
            let scale = self?.view.hostEnvironment.textScale ?? CGFloat(model.appearance.textScale)
            controller.view.updateHostEnvironment { $0.textScale = scale }
            return controller
        }
    }

    private func closePluginSettings() {
        guard let presenter = pluginSettingsPresenter else { return }
        presenter.update(isPresented: false, over: self) {
            preconditionFailure("Closing Plugin Settings sheet") // Not localized: an internal invariant
        }
    }

    private final class SlotSheetContainerView: HostView {
        override var intrinsicContentSize: NSSize { NSSize(width: 540, height: 600) }
    }
}

final class SlotConfigurationSheetContentView: HostView {
    private final class CredentialSecretsBox {
        var typed: [String: String] = [:]
        let store: PluginCredentialStore?
        let pluginID: PluginID?

        init(store: PluginCredentialStore?, pluginID: PluginID?) {
            self.store = store
            self.pluginID = pluginID
        }

        func secret(for reference: String) -> String {
            if let value = typed[reference] { return value }
            guard let pluginID else { return "" }
            return ((try? store?.secret(for: pluginID, reference: reference)) ?? nil) ?? ""
        }
    }

    let draft: MenuItemConfigurationDraft
    private let onSaved: (MenuItemSaveDraft) throws -> Void
    private let onDismiss: () -> Void
    private let permissionModel: PrivacyPermissionsModel?
    private let credentials: CredentialSecretsBox
    private var allowedEndpointHosts: Set<String> = []
    private var errorMessage: String?

    private let scroll = NSScrollView()
    private let document = PluginSheetStack(spacing: 20, padding: 24, fillsWidth: true)
    private let footerDivider = SheetDividerView()
    private let footerRow: PluginSheetRow
    private let pluginSettingsButton: PluginSheetButton?
    private let cancelButton: PluginSheetButton
    private let saveButton: PluginSheetButton

    private let header: SlotConfigurationHeaderView
    private let aliasHint = PluginSheetParagraph(
        localized("Change the name in place; a blank name follows the Primary Action."),
        typography: .caption
    )
    private let iconPicker: MenuItemIconPickerView
    private let actionSelection: SlotActionSelectionView?
    private let parametersDivider = SheetDividerView()
    private let actionParameters: SlotActionParametersView?
    private var endpointConsentView: EndpointConsentBoxView?
    private let accessSummary: MenuItemAccessSummaryView?
    private let unavailableWarning: PluginSheetSymbolLabel?

    init(
        editor: HostConfigurationEditor,
        app: AppBundleIdentifier? = nil,
        slotIndex: Int,
        presetPluginID: PluginID? = nil,
        permissionModel: PrivacyPermissionsModel? = nil,
        onSaved: @escaping (MenuItemSaveDraft) throws -> Void,
        onDismiss: @escaping () -> Void = {},
        credentialStore: PluginCredentialStore? = nil,
        pluginSettings: (PluginManifest) -> [String: JSONValue] = { _ in [:] },
        onOpenPluginSettings: ((PluginManifest) -> Void)? = nil,
        parent: NSViewController? = nil
    ) {
        self.onSaved = onSaved
        self.onDismiss = onDismiss
        self.permissionModel = permissionModel
        let draft = MenuItemConfigurationDraft(editor: editor, app: app, slotIndex: slotIndex,
                                               presetPluginID: presetPluginID)
        self.draft = draft
        let credentials = CredentialSecretsBox(store: credentialStore, pluginID: draft.pluginID)
        self.credentials = credentials
        let resolvedSettings = draft.manifest.map(pluginSettings) ?? [:]

        header = SlotConfigurationHeaderView(draft: draft)
        iconPicker = MenuItemIconPickerView(icon: draft.ownIcon, defaultIcon: draft.defaultIcon) {
            draft.ownIcon = $0
        }

        if let manifest = draft.manifest {
            actionSelection = SlotActionSelectionView(draft: draft, plugin: manifest)
            actionParameters = SlotActionParametersView(
                draft: draft,
                plugin: manifest,
                pluginSettings: resolvedSettings,
                storedSecret: { credentials.secret(for: $0) },
                onSecretChange: { credentials.typed[$0] = $1 }
            )
            accessSummary = permissionModel.map {
                MenuItemAccessSummaryView(
                    privacy: $0,
                    manifest: manifest,
                    commandIDs: Set(draft.selectedCommands.map(\.id)),
                    inputs: draft.selectedInputs,
                    parent: parent
                )
            }
            unavailableWarning = nil
        } else {
            actionSelection = nil
            actionParameters = nil
            accessSummary = nil
            unavailableWarning = PluginSheetSymbolLabel(
                localized("The Plugin for this Slot is unavailable, so its Actions cannot be changed."),
                symbol: "exclamationmark.triangle.fill",
                typography: .subheadline,
                color: .systemOrange
            )
        }

        if let manifest = draft.manifest, let onOpenPluginSettings {
            let button = PluginSheetButton(localized("Plugin Settings…"), size: .large) {
                onOpenPluginSettings(manifest)
            }
            button.spokenHelp = localized("Plugin Settings: \(manifest.name)")
            button.toolTip = button.spokenHelp
            pluginSettingsButton = button
        } else {
            pluginSettingsButton = nil
        }

        cancelButton = PluginSheetButton(localized("Cancel"), size: .large, shortcut: .cancel, action: {})
        saveButton = SlotSaveButton(localized("Save"), size: .large, shortcut: .defaultAction, action: {})

        var footerItems: [NSView] = []
        if let pluginSettingsButton { footerItems.append(pluginSettingsButton) }
        footerItems += [PluginSheetRow.spacer(), cancelButton, saveButton]
        footerRow = PluginSheetRow(footerItems, spacing: 8)

        super.init()

        cancelButton.run = { [weak self] in self?.onDismiss() }
        saveButton.run = { [weak self] in self?.save() }

        frame.size = NSSize(width: 540, height: 600)
        scroll.drawsBackground = false
        scroll.verticalScroller = HostScroller()
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = document

        for child in [scroll, footerDivider, footerRow] { addSubview(child) }

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Slot Configuration"))

        observe(draft)
        if let permissionModel { observe(permissionModel) }
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: 540, height: 600) }

    func updatePluginSettings(_ settings: [String: JSONValue]) {
        actionParameters?.update(pluginSettings: settings)
        needsLayout = true
    }

    private var endpointConsent: HTTPSEndpointConsent? {
        guard let permissionModel, let manifest = draft.manifest else { return nil }
        let consent = permissionModel.endpointConsent(for: manifest, inputs: draft.inputs)
        return consent.newHosts.isEmpty ? nil : consent
    }

    override func applyModelState() {
        header.update(draft)
        iconPicker.update(icon: draft.ownIcon, defaultIcon: draft.defaultIcon)
        actionSelection?.update()
        actionParameters?.update()
        saveButton.isEnabled = draft.canSave

        var items: [NSView] = [header, aliasHint, iconPicker]
        if let actionSelection {
            items.append(actionSelection)
            if !draft.configurableCommands.isEmpty, let actionParameters {
                items.append(parametersDivider)
                items.append(actionParameters)
            }
            if let consent = endpointConsent {
                let allowed = Set(consent.newHosts).isSubset(of: allowedEndpointHosts)
                let box = endpointConsentView ?? EndpointConsentBoxView(consent: consent, allowed: allowed) { [weak self] allow in
                    guard let self, let current = self.endpointConsent else { return }
                    if allow { self.allowedEndpointHosts.formUnion(current.newHosts) }
                    else { self.allowedEndpointHosts.subtract(current.newHosts) }
                }
                endpointConsentView = box
                box.update(consent: consent, allowed: allowed)
                items.append(box)
            } else {
                endpointConsentView = nil
            }
            if let accessSummary {
                accessSummary.update(commandIDs: Set(draft.selectedCommands.map(\.id)), inputs: draft.selectedInputs)
                items.append(accessSummary)
            }
        } else if let unavailableWarning {
            items.append(unavailableWarning)
        }

        if let errorMessage {
            items.append(PluginSheetSymbolLabel(errorMessage, symbol: "exclamationmark.triangle.fill",
                                                typography: .caption, color: .systemRed))
        }

        document.replaceItems(items)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let footerWidth = max(1, width - 48)
        let footerHeight = footerRow.size(forWidth: footerWidth).height
        let footerAreaHeight = footerHeight + 32
        let dividerHeight: CGFloat = 1
        let scrollHeight = max(0, bounds.height - footerAreaHeight - dividerHeight)

        scroll.frame = NSRect(x: 0, y: 0, width: width, height: scrollHeight)
        document.setFrameSize(NSSize(width: width, height: document.size(forWidth: width).height))
        footerDivider.frame = NSRect(x: 0, y: scrollHeight, width: width, height: dividerHeight)
        footerRow.frame = NSRect(x: 24, y: scrollHeight + dividerHeight + 16, width: footerWidth, height: footerHeight)
    }

    private func save() {
        guard draft.canSave else { return }
        do {
            try onSaved(draft.makeSaveDraft(typedSecrets: credentials.typed, consent: endpointConsent,
                                            allowedHosts: allowedEndpointHosts))
            errorMessage = nil
            onDismiss()
        } catch {
            errorMessage = error.localizedDescription
            applyModelState()
        }
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: [scroll, footerRow])
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.group.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    private final class SlotSaveButton: PluginSheetButton {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.defaultButtonCell = cell as? NSButtonCell
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard event.charactersIgnoringModifiers == "\r",
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty else {
                return super.performKeyEquivalent(with: event)
            }
            guard isEnabled, !isHiddenOrHasHiddenAncestor,
                  (window?.firstResponder as? NSTextInputClient)?.hasMarkedText() != true else { return false }
            // AppKit can clear the cell's key equivalent while opening the
            // sheet. Keep Return routed to Save while retaining its native bezel.
            if !event.isARepeat { performClick(nil) }
            return true
        }
    }

    private final class SheetDividerView: HostView, PluginSheetMeasuring {
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

        func size(forWidth width: CGFloat) -> NSSize {
            NSSize(width: width.isFinite ? width : 0, height: 1)
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.separatorColor.setFill()
            bounds.fill()
        }

        override func updateLayerColors() { needsDisplay = true }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
