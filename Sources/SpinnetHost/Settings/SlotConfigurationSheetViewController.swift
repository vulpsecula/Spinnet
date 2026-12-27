import AppKit
import SpinnetCore

final class SlotConfigurationSheetViewController: HostViewController {
    private struct SheetTarget: Equatable {
        let slotIndex: Int
        let app: AppBundleIdentifier?
        let presetPluginID: PluginID?
        let addsSlot: Bool
    }

    private let model: SettingsWindowModel?
    private var target: SheetTarget?
    private var contentView: SlotConfigurationSheetContentView?
    private var pluginSettingsPresenter: HostSheetPresenter?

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
            onOpenPluginSettings: onOpenPluginSettings
        )
        contentView = content
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override func loadView() {
        let root = SlotSheetContainerView()
        root.frame.size = HostStyle.Settings.configurationSheetSize
        view = root
        applyModelState()
        if let contentView, contentView.superview == nil { embed(contentView) }
    }

    private func fit(_ content: SlotConfigurationSheetContentView, opening: Bool = false) {
        let size = content.fittingSheetSize
        guard opening || size.height > preferredContentSize.height else { return }
        preferredContentSize = size
        if view.window == nil { view.setFrameSize(size) }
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
            presetPluginID: model.menuEditor.pendingPresetSetup?.pluginID,
            addsSlot: model.menuEditor.pendingPresetSetup?.addedSlot != nil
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
                addsSlot: nextTarget.addsSlot,
                permissionModel: model.privacy,
                onSaved: model.saveMenuItem,
                onDismiss: { [weak self] in self?.dismissSlotSheet() },
                credentialStore: model.credentialStore,
                pluginSettings: { [store = model.pluginSettingsStore] manifest in
                    manifest.resolvedSettings(stored: store?.values(for: manifest.id) ?? [:])
                },
                onOpenPluginSettings: { [weak self] in self?.openPluginSettings(for: $0) },
                hasPluginSettings: model.hasPluginSettings
            )
            contentView = content
            if isViewLoaded { embed(content) }
        }
    }

    private func embed(_ child: SlotConfigurationSheetContentView) {
        view.addSubview(child)
        fit(child, opening: true)
        child.frame = view.bounds
        child.autoresizingMask = [.width, .height]
        child.onContentChange = { [weak self, weak child] in
            if let self, let child { self.fit(child) }
        }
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
            PluginSettingsSheetViewController(model: model, manifest: manifest) {
                model.closePluginSettings()
                self?.closePluginSettings()
            }
        }
    }

    private func closePluginSettings() {
        guard let presenter = pluginSettingsPresenter else { return }
        presenter.update(isPresented: false, over: self) {
            preconditionFailure("Closing Plugin Settings sheet") // Not localized: an internal invariant
        }
    }

    private final class SlotSheetContainerView: HostView {}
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
    var onContentChange: (() -> Void)?
    private let permissionModel: PrivacyPermissionsModel?
    private let credentials: CredentialSecretsBox
    private var allowedEndpointHosts: Set<String> = []
    private var errorMessage: String?

    private let scroll = HostScrollView()
    private let document = PluginSheetStack(spacing: HostStyle.Settings.configurationStackGap, fillsWidth: true)
    private let footerRow: PluginSheetRow
    private let pluginSettingsButton: PluginSheetButton?
    private let cancelButton: PluginSheetButton
    private let saveButton: PluginSheetButton

    private let header: SlotConfigurationHeaderView
    private let iconPicker: MenuItemIconPickerView
    private let actionSelection: SlotActionSelectionView?
    private let actionParameters: SlotActionParametersView?
    private var endpointConsentView: EndpointConsentBoxView?
    private let unavailableWarning: PluginSheetSymbolLabel?

    init(
        editor: HostConfigurationEditor,
        app: AppBundleIdentifier? = nil,
        slotIndex: Int,
        presetPluginID: PluginID? = nil,
        addsSlot: Bool = false,
        permissionModel: PrivacyPermissionsModel? = nil,
        onSaved: @escaping (MenuItemSaveDraft) throws -> Void,
        onDismiss: @escaping () -> Void = {},
        credentialStore: PluginCredentialStore? = nil,
        pluginSettings: (PluginManifest) -> [String: JSONValue] = { _ in [:] },
        onOpenPluginSettings: ((PluginManifest) -> Void)? = nil,
        hasPluginSettings: (PluginManifest) -> Bool = \.hasSettings
    ) {
        self.onSaved = onSaved
        self.onDismiss = onDismiss
        self.permissionModel = permissionModel
        let draft = MenuItemConfigurationDraft(editor: editor, app: app, slotIndex: slotIndex,
                                               presetPluginID: presetPluginID, addsSlot: addsSlot)
        self.draft = draft
        let credentials = CredentialSecretsBox(store: credentialStore, pluginID: draft.pluginID)
        self.credentials = credentials
        let resolvedSettings = draft.manifest.map(pluginSettings) ?? [:]

        iconPicker = MenuItemIconPickerView(icon: draft.ownIcon, defaultIcon: draft.defaultIcon) {
            draft.ownIcon = $0
        }
        header = SlotConfigurationHeaderView(draft: draft, iconPicker: iconPicker)

        if let manifest = draft.manifest {
            actionSelection = SlotActionSelectionView(draft: draft, plugin: manifest)
            actionParameters = SlotActionParametersView(
                draft: draft,
                plugin: manifest,
                pluginSettings: resolvedSettings,
                storedSecret: { credentials.secret(for: $0) },
                onSecretChange: { credentials.typed[$0] = $1 }
            )
            unavailableWarning = nil
        } else {
            actionSelection = nil
            actionParameters = nil
            unavailableWarning = PluginSheetSymbolLabel(
                localized("The Plugin for this Slot is unavailable, so its Actions cannot be changed."),
                symbol: "exclamationmark.triangle.fill",
                typography: .subheadline,
                color: .systemOrange
            )
        }

        if let manifest = draft.manifest, let onOpenPluginSettings, hasPluginSettings(manifest) {
            let button = SlotSheetButton(localized("Plugin Settings")) { onOpenPluginSettings(manifest) }
            button.spokenHelp = localized("Plugin Settings: \(manifest.name)")
            button.toolTip = button.spokenHelp
            pluginSettingsButton = button
        } else {
            pluginSettingsButton = nil
        }

        cancelButton = SlotSheetButton(localized("Cancel"), shortcut: .cancel, action: {})
        saveButton = SlotSaveButton(localized("Save"), shortcut: .defaultAction, action: {})

        var footerItems: [NSView] = []
        if let pluginSettingsButton { footerItems.append(pluginSettingsButton) }
        footerItems += [PluginSheetRow.spacer(), cancelButton, saveButton]
        footerRow = PluginSheetRow(footerItems, spacing: 8)

        super.init()

        cancelButton.run = { [weak self] in self?.onDismiss() }
        saveButton.run = { [weak self] in self?.save() }

        frame.size = HostStyle.Settings.configurationSheetSize
        scroll.drawsBackground = false
        scroll.installHostScroller()
        scroll.fadesEdges = true
        document.sidePadding = (HostStyle.Settings.Space.s5, HostStyle.Settings.Space.s5)
        scroll.documentView = document

        for child in [header, scroll, footerRow] { addSubview(child) }

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(localized("Slot Configuration"))

        observe(draft)
        if let permissionModel { observe(permissionModel) }
        applyModelState()
    }

    required init?(coder: NSCoder) { fatalError("Not supported") }

    override var intrinsicContentSize: NSSize { HostStyle.Settings.configurationSheetSize }

    func updatePluginSettings(_ settings: [String: JSONValue]) {
        actionParameters?.update(pluginSettings: settings)
        needsLayout = true
        onContentChange?()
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

        var items: [NSView] = []
        if let actionParameters {
            if let actionSelection { items.append(actionSelection) }
            if !actionParameters.isEmpty { items.append(actionParameters) }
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
        } else if let unavailableWarning {
            items.append(unavailableWarning)
        }

        if let errorMessage {
            items.append(PluginSheetSymbolLabel(errorMessage, symbol: "exclamationmark.triangle.fill",
                                                typography: .caption, color: .systemRed))
        }

        document.replaceItems(items)
        scroll.isHidden = items.isEmpty
        needsLayout = true
        onContentChange?()
    }

    var fittingSheetSize: NSSize {
        let largest = HostStyle.Settings.configurationSheetSize
        let heights = rowHeights(forWidth: largest.width)
        let content = scroll.isHidden ? 0 : document.size(forWidth: largest.width).height + HostStyle.Settings.configurationStackGap
        return NSSize(width: largest.width, height: min(largest.height, ceil(heights.top + content + heights.bottom)))
    }

    /// What the title above the scrolling content and the buttons below it
    /// take, each with its gap to that content.
    private func rowHeights(forWidth width: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        let inset = HostStyle.Settings.Space.s5
        let inner = max(1, width - 2 * inset)
        return (headerTop + header.size(forWidth: inner).height + HostStyle.Settings.configurationStackGap,
                footerRow.size(forWidth: inner).height + inset)
    }

    private var headerTop: CGFloat { HostStyle.Settings.Space.s5 + HostStyle.Settings.Space.s1 }

    override func layout() {
        super.layout()
        let width = bounds.width
        let inset = HostStyle.Settings.Space.s5
        let inner = max(1, width - 2 * inset)
        let gap = HostStyle.Settings.configurationStackGap
        let heights = rowHeights(forWidth: width)
        let top = pixelRounded(heights.top)
        let footerY = pixelRounded(bounds.height - heights.bottom)
        header.frame = NSRect(x: inset, y: headerTop, width: inner, height: heights.top - headerTop - gap)
        scroll.frame = NSRect(x: 0, y: top, width: width, height: max(0, footerY - gap - top))
        document.setFrameSize(NSSize(width: width, height: document.size(forWidth: width).height))
        footerRow.frame = NSRect(x: inset, y: footerY, width: inner, height: heights.bottom - inset)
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
        NSAccessibility.unignoredChildren(from: [header, scroll, footerRow].filter { !$0.isHidden })
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        switch attribute {
        case .role: return NSAccessibility.Role.group.rawValue
        case .children: return accessibilityChildren()
        default: return super.accessibilityAttributeValue(attribute)
        }
    }

    private class SlotSheetButton: PluginSheetButton {
        init(_ title: String, shortcut: Shortcut? = nil, action: @escaping () -> Void) {
            super.init(title, size: .large, shortcut: shortcut, action: action)
            focusRingType = .none
            font = HostStyle.Settings.Font.bodyStrong.nsFont(scale: hostEnvironment.textScale)
            if #available(macOS 26.0, *) {
                bezelStyle = .glass
                borderShape = .roundedRectangle
                tintProminence = shortcut == .defaultAction ? .primary : .automatic
            }
        }

        required init?(coder: NSCoder) { fatalError("Not supported") }

        override var intrinsicContentSize: NSSize {
            NSSize(width: super.intrinsicContentSize.width, height: HostStyle.Settings.Control.sm)
        }
    }

    private final class SlotSaveButton: SlotSheetButton {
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

}
