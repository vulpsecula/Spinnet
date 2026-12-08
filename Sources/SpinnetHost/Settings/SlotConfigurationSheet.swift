import AppKit
import SpinnetWindowing
import Darwin
import SwiftUI
import SpinnetCore
import UniformTypeIdentifiers

struct SlotConfigurationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onSaved: (MenuItemSaveDraft) throws -> Void
    private let permissionModel: PrivacyPermissionsModel?

    @StateObject private var draft: MenuItemConfigurationDraft
    @State private var errorMessage: String?
    /// Secrets typed into credential fields, by credential reference. They go
    /// to the credential store on Save and never into an Action.
    @State private var credentialSecrets: [String: String] = [:]
    /// The hosts the user ticked Allow for. Keyed by host, so editing the
    /// endpoint to another host clears the tick instead of carrying it over.
    @State private var allowedEndpointHosts: Set<String> = []
    private let credentialStore: PluginCredentialStore?
    /// The Plugin's resolved Plugin Settings, shown beside each setting this
    /// Menu Item may override.
    private let pluginSettings: [String: JSONValue]
    /// The Plugin Settings sheet, opened over this one from its foot (#147);
    /// the draft stays as it is underneath.
    private let pluginSettingsSheet: ((PluginManifest, @escaping () -> Void) -> AnyView)?
    @State private var showsPluginSettings = false

    init(
        editor: HostConfigurationEditor,
        app: AppBundleIdentifier? = nil,
        slotIndex: Int,
        presetPluginID: PluginID? = nil,
        permissionModel: PrivacyPermissionsModel? = nil,
        onSaved: @escaping (MenuItemSaveDraft) throws -> Void,
        credentialStore: PluginCredentialStore? = nil,
        pluginSettings: (PluginManifest) -> [String: JSONValue] = { _ in [:] },
        pluginSettingsSheet: ((PluginManifest, @escaping () -> Void) -> AnyView)? = nil
    ) {
        self.onSaved = onSaved
        self.pluginSettingsSheet = pluginSettingsSheet
        self.permissionModel = permissionModel
        self.credentialStore = credentialStore
        let draft = MenuItemConfigurationDraft(editor: editor, app: app, slotIndex: slotIndex,
                                               presetPluginID: presetPluginID)
        _draft = StateObject(wrappedValue: draft)
        self.pluginSettings = draft.manifest.map(pluginSettings) ?? [:]
    }

    private var pluginManifest: PluginManifest? { draft.manifest }

    /// Consent needed for configured endpoints on hosts the Plugin did not declare.
    private var endpointConsent: HTTPSEndpointConsent? {
        guard let permissionModel, let pluginManifest else { return nil }
        let consent = permissionModel.endpointConsent(for: pluginManifest, inputs: draft.inputs)
        return consent.newHosts.isEmpty ? nil : consent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // The title holds the Menu Item's icon and name (#147);
                    // the name is edited in place, the icon from its picker.
                    HStack(alignment: .center, spacing: 14) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                            .frame(width: 52, height: 52)
                            .overlay {
                                MenuItemIconImage(icon: draft.ownIcon.map(MenuItemIcon.init(symbolName:)) ?? draft.defaultIcon, side: 30)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            TextField(draft.selectedCommands.first?.title ?? localized("Follow Primary Action"), text: $draft.alias)
                                .textFieldStyle(.plain)
                                .hostFont(HostStyle.TextStyle.sheetTitle)
                                .accessibilityLabel(localized("Menu Item Alias"))
                                .help(localized("Leave blank to follow the Primary Action automatically."))
                            Text(localized("Slot \(draft.slotIndex + 1) · \(pluginManifest?.name ?? localized("Plugin unavailable"))"))
                                .hostFont(HostStyle.TextStyle.secondary)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(localized("Configure Slot \(draft.slotIndex + 1)"))
                    Text(localized("Change the name in place; a blank name follows the Primary Action."))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    MenuItemIconPicker(icon: $draft.ownIcon, defaultIcon: draft.defaultIcon)

                    if let pluginManifest {
                        actionSelection(for: pluginManifest)
                        if !draft.configurableCommands.isEmpty {
                            Divider()
                            actionParameters()
                        }
                        if let endpointConsent {
                            EndpointConsentBox(consent: endpointConsent, allowed: Binding(
                                get: { Set(endpointConsent.newHosts).isSubset(of: allowedEndpointHosts) },
                                set: { allowed in
                                    if allowed { allowedEndpointHosts.formUnion(endpointConsent.newHosts) }
                                    else { allowedEndpointHosts.subtract(endpointConsent.newHosts) }
                                }
                            ))
                        }
                        if let permissionModel {
                            MenuItemAccessSummary(privacy: permissionModel, manifest: pluginManifest,
                                                  commandIDs: Set(draft.selectedCommands.map(\.id)),
                                                  inputs: draft.selectedInputs)
                        }
                    } else {
                        Label(
                            localized("The Plugin for this Slot is unavailable, so its Actions cannot be changed."),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(24)
            }

            Divider()

            HStack {
                if let pluginManifest, pluginSettingsSheet != nil {
                    Button(localized("Plugin Settings…")) { showsPluginSettings = true }
                        .controlSize(.large)
                        .help(localized("Plugin Settings: \(pluginManifest.name)"))
                }
                Spacer()
                Button(localized("Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
                Button(localized("Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(!draft.canSave)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 540, height: 600)
        .sheet(isPresented: $showsPluginSettings) {
            if let pluginManifest, let pluginSettingsSheet {
                pluginSettingsSheet(pluginManifest) { showsPluginSettings = false }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Slot Configuration"))
    }

    @ViewBuilder
    private func actionSelection(for plugin: PluginManifest) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(localized("Choose Actions"))
                    .font(.headline)
                Text(localized("Choose the Action used by the normal gesture, then select which other Plugin Actions appear in the runtime right-click menu."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(localized("Primary Action"))
                    .frame(width: 118, alignment: .leading)
                Picker(localized("Primary Action"), selection: $draft.primaryCommandID) {
                    ForEach(plugin.commands, id: \.id) { command in
                        Label {
                            Text(command.title)
                        } icon: {
                            MenuItemIconImage(icon: draft.icon(for: command.id), side: 16)
                        }
                        .tag(command.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(localized("Primary Action"))

            if let explanation = draft.command(draft.primaryCommandID)?.explanation {
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 130)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(localized("Alternate Actions"))
                    .font(.subheadline.weight(.semibold))

                if draft.alternateCommands.isEmpty {
                    Text(localized("This Plugin does not provide another Action."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(draft.alternateCommands, id: \.id) { command in
                        HStack(spacing: 8) {
                            Toggle(isOn: Binding(get: { draft.isAlternateEnabled(command.id) },
                                                 set: { draft.setAlternate(command.id, enabled: $0) })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Label {
                                        Text(command.title)
                                    } icon: {
                                        MenuItemIconImage(icon: draft.icon(for: command.id), side: 16)
                                            .accessibilityHidden(true)
                                    }
                                    if let explanation = command.explanation {
                                        Text(explanation)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Text(command.isConfigurable ? localized("Supports parameters") : localized("No parameters"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .accessibilityLabel(localized("Alternate Action \(command.title)"))
                            Spacer(minLength: 4)
                            Button { draft.moveAlternate(command.id, by: -1) } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!draft.canMoveAlternate(command.id, by: -1))
                            .accessibilityLabel(localized("Move Alternate Action \(command.title) up"))
                            Button { draft.moveAlternate(command.id, by: 1) } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!draft.canMoveAlternate(command.id, by: 1))
                            .accessibilityLabel(localized("Move Alternate Action \(command.title) down"))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func actionParameters() -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(localized("Action Parameters"))
                    .font(.headline)
                Text(localized("Parameters are shown only for the selected Actions that declare configuration support."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if draft.configurableCommands.isEmpty {
                Text(localized("The selected Actions do not require configuration."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(draft.configurableCommands, id: \.id) { command in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(command.title)
                            .font(.subheadline.weight(.semibold))
                        if let explanation = command.explanation {
                            Text(explanation)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        commandConfigurationField(for: command)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func commandConfigurationField(for command: CommandDeclaration) -> some View {
        if let pluginManifest, pluginManifest.hasSettings {
            // Shared values live in Plugin Settings; this Menu Item shows its
            // own fields and the settings it may override.
            VStack(alignment: .leading, spacing: 8) {
                if !command.configurationFields.isEmpty {
                    configurationFieldSet(for: command)
                }
                // A setting Plugin Settings do not use has nothing to override.
                let overridable = pluginManifest.overridableSettingsFields.filter { $0.isUsed(by: pluginSettings) }
                ForEach(overridable, id: \.key) { field in
                    settingOverrideRow(field, for: command)
                }
                if command.configurationFields.isEmpty && overridable.isEmpty {
                    Text(localized("Uses the Plugin Settings.")).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if command.configurationFields.isEmpty {
            singleConfigurationField(for: command)
        } else {
            configurationFieldSet(for: command)
        }
    }

    /// One overridable Plugin Setting: the Plugin's value, or this Menu
    /// Item's own. Choosing the Plugin's value removes the override, so a
    /// later change in Plugin Settings reaches this Menu Item again.
    private func settingOverrideRow(_ field: CommandConfigurationField, for command: CommandDeclaration) -> some View {
        let key = field.key ?? ""
        let shared = Self.displayText(pluginSettings[key])
        let own = draft.fieldValue(key, for: command.id)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(field.displayTitle)
                .frame(width: 118, alignment: .leading)
            switch field.kind {
            case .choice:
                Picker(field.displayTitle, selection: Binding<String?>(
                    get: { if case .string(let value)? = own { return value } else { return nil } },
                    set: { value in draft.setFieldValue(value.map(JSONValue.string), key, for: command.id) }
                )) {
                    Text(localized("Plugin Setting (\(shared))")).tag(String?.none)
                    Divider()
                    ForEach(field.choices, id: \.self) { Text(field.displayTitle(forChoice: $0)).tag(String?.some($0)) }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            case .toggle:
                Picker(field.displayTitle, selection: Binding<Bool?>(
                    get: { if case .bool(let value)? = own { return value } else { return nil } },
                    set: { value in draft.setFieldValue(value.map(JSONValue.bool), key, for: command.id) }
                )) {
                    Text(localized("Plugin Setting (\(shared))")).tag(Bool?.none)
                    Text(localized("On")).tag(Bool?.some(true))
                    Text(localized("Off")).tag(Bool?.some(false))
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(localized("Use Plugin Setting (\(shared))"), isOn: Binding(
                        get: { own == nil },
                        set: { usePlugin in
                            draft.setFieldValue(usePlugin ? nil : pluginSettings[key] ?? .string(""), key, for: command.id)
                        }
                    ))
                    if own != nil {
                        ConfigurationTextField(text: fieldBinding(for: command.id, key: key), placeholder: field.placeholder ?? "")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(command.title) \(field.displayTitle)")
    }

    private static func displayText(_ value: JSONValue?) -> String {
        switch value {
        case .string(let text)?: return text.isEmpty ? localized("not set") : text
        case .bool(let on)?: return on ? localized("On") : localized("Off")
        default: return localized("not set")
        }
    }

    /// One row per keyed field. The values travel together as the Action's
    /// object input.
    private func configurationFieldSet(for command: CommandDeclaration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(command.configurationFields, id: \.key) { field in
                let binding = fieldBinding(for: command.id, key: field.key ?? "")
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(field.displayTitle)
                        .frame(width: 118, alignment: .leading)
                    switch field.kind {
                    case .folder, .file:
                        ResourcePathField(kind: field.kind, value: binding)
                    case .choice:
                        Picker(field.displayTitle, selection: binding) {
                            ForEach(field.choices, id: \.self) { choice in
                                Text(field.displayTitle(forChoice: choice)).tag(choice)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    case .toggle:
                        Toggle(localized("Enabled"), isOn: fieldBoolBinding(for: command.id, key: field.key ?? ""))
                            .toggleStyle(.switch)
                    case .multilineText:
                        ConfigurationTextEditor(text: binding, placeholder: field.placeholder ?? "")
                    case .credential:
                        credentialField(reference: binding.wrappedValue, placeholder: field.placeholder)
                    default:
                        ConfigurationTextField(text: binding, placeholder: field.placeholder ?? "")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(command.title) \(field.displayTitle)")
            }
        }
    }

    /// A credential field's value is its reference; the secret shown here is
    /// the stored one, and an edit goes to the credential store on Save,
    /// shared by every Action naming it.
    private func credentialField(reference: String, placeholder: String?) -> some View {
        CredentialField(secret: Binding(get: { storedSecret(reference) },
                                        set: { credentialSecrets[reference] = $0 }),
                        placeholder: placeholder)
    }

    /// What the user typed, or the secret already stored for this Plugin.
    private func storedSecret(_ reference: String) -> String {
        if let typed = credentialSecrets[reference] { return typed }
        guard let pluginID = draft.pluginID else { return "" }
        return ((try? credentialStore?.secret(for: pluginID, reference: reference)) ?? nil) ?? ""
    }

    private func fieldBinding(for commandID: CommandID, key: String) -> Binding<String> {
        Binding(
            get: {
                guard case .string(let value)? = draft.fieldValue(key, for: commandID) else { return "" }
                return value
            },
            set: { draft.setFieldValue(.string($0), key, for: commandID) }
        )
    }

    private func fieldBoolBinding(for commandID: CommandID, key: String) -> Binding<Bool> {
        Binding(
            get: { draft.fieldValue(key, for: commandID) == .bool(true) },
            set: { draft.setFieldValue(.bool($0), key, for: commandID) }
        )
    }

    private func inputBinding(for commandID: CommandID) -> Binding<String> {
        Binding(get: { draft.inputText(for: commandID) }, set: { draft.setInputText($0, for: commandID) })
    }

    @ViewBuilder
    private func singleConfigurationField(for command: CommandDeclaration) -> some View {
        let metadata = command.configurationField ?? command.hostCommand?.configurationField
        switch metadata?.kind ?? .text {
        case .application, .file, .folder:
            ResourcePathField(
                kind: metadata?.kind ?? .file,
                value: inputBinding(for: command.id)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .shortcut:
            ShortcutNameField(
                value: inputBinding(for: command.id)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .keyboardShortcut:
            KeyboardShortcutEditor(
                shortcut: Binding(get: { draft.keyboardShortcut(for: command.id) },
                                  set: { draft.setKeyboardShortcut($0, for: command.id) })
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .multilineText:
            ConfigurationTextEditor(
                text: inputBinding(for: command.id),
                placeholder: parameterPlaceholder(for: command)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        case .toggle:
            Toggle(localized("Enabled"), isOn: Binding(get: { draft.isOn(command.id) },
                                                       set: { draft.setOn($0, for: command.id) }))
                .toggleStyle(.switch)
                .accessibilityLabel(localized("\(command.title) configuration input"))
        case .choice:
            if let choices = metadata?.choices, !choices.isEmpty {
                Picker(
                    localized("\(command.title) configuration input"),
                    selection: inputBinding(for: command.id)
                ) {
                    ForEach(choices, id: \.self) { choice in
                        Text(choice).tag(choice)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ConfigurationTextField(
                    text: inputBinding(for: command.id),
                    placeholder: parameterPlaceholder(for: command)
                )
                .accessibilityLabel(localized("\(command.title) configuration input"))
            }
        case .text:
            if command.hostCommand == .invokeService {
                ServiceNameField(value: inputBinding(for: command.id))
                    .accessibilityLabel(localized("\(command.title) configuration input"))
            } else {
                ConfigurationTextField(
                    text: inputBinding(for: command.id),
                    placeholder: parameterPlaceholder(for: command)
                )
                .accessibilityLabel(localized("\(command.title) configuration input"))
            }
        case .url, .size, .position, .credential, .httpsEndpoint, .orderedChoices, .list:
            ConfigurationTextField(
                text: inputBinding(for: command.id),
                placeholder: parameterPlaceholder(for: command)
            )
            .accessibilityLabel(localized("\(command.title) configuration input"))
        }
    }

    private func save() {
        do {
            try onSaved(draft.makeSaveDraft(typedSecrets: credentialSecrets, consent: endpointConsent,
                                            allowedHosts: allowedEndpointHosts))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func parameterPlaceholder(for command: CommandDeclaration) -> String {
        command.configurationField?.placeholder
            ?? command.hostCommand?.configurationField?.placeholder
            ?? command.hostCommand?.inputPlaceholder
            ?? localized("Configuration value (JSON or text)")
    }
}

struct ConfigurationTextField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.roundedBorder)
    }
}

private struct ServiceNameField: View {
    @Binding var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            TextField(localized("Service name from the active app's Services menu"), text: $value)
                .textFieldStyle(.roundedBorder)
            Text(localized("Use the exact title shown in the target app's Services menu. Select text in that app first; submenu entries use slash separators."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct PermissionGuideBanner: View {
    let openSettings: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(localized("Spinnet Permissions"), systemImage: "hand.raised")
                .font(.headline)
            Text(localized("Accessibility is recommended for mouse triggers, selected text, Paste, and Cut. You can skip and use permission-free Commands. Input Monitoring is not requested. Screen Recording and app-specific Automation are deferred until an explicit feature action."))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(localized("Open Accessibility Settings"), action: openSettings)
                    .controlSize(.small)
                    .accessibilityLabel(localized("Open Accessibility Settings"))
                Button(localized("Skip for now"), action: dismiss)
                    .controlSize(.small)
                    .accessibilityLabel(localized("Skip for now"))
            }
        }
        .padding(14)
        .frame(width: 310, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localized("Spinnet Permissions"))
    }
}

struct ConfigurationTextEditor: View {
    @Binding var text: String
    let placeholder: String
    /// In a Plugin View, Tab moves to the next field instead of typing a tab,
    /// and the field is as tall as its text.
    var tabMovesFocus = false
    /// In a Plugin View whose form submits on Return, what Return does.
    var onReturn: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                editor
                    .frame(minHeight: tabMovesFocus ? nil : 84)
                    .padding(4)
                    .background {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                            }
                    }
                // The focus-moving editor draws its own placeholder.
                if text.isEmpty, !tabMovesFocus {
                    Text(placeholder)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder private var editor: some View {
        if tabMovesFocus {
            FocusMovingTextView(text: $text, placeholder: placeholder, onReturn: onReturn)
        } else {
            TextEditor(text: $text)
                .font(.body)
        }
    }
}

struct ResourcePathField: View {
    let kind: CommandConfigurationFieldKind
    @Binding var value: String

    var body: some View {
        HStack(spacing: 8) {
            TextField(kind.localizedTitle, text: $value)
                .textFieldStyle(.roundedBorder)
                .padding(.leading, isMissing ? 20 : 0)
            Button(buttonTitle, action: chooseResource)
                .controlSize(.small)
                .accessibilityLabel("\(buttonTitle.replacingOccurrences(of: "…", with: "")) \(kind.localizedTitle)")
                .help(isMissing
                    ? localized("The previously selected \(kind.localizedTitle.lowercased(with: HostLocalization.locale)) is unavailable. Choose a replacement.")
                    : localized("Choose a \(kind.localizedTitle.lowercased(with: HostLocalization.locale))"))
        }
        .overlay(alignment: .leading) {
            if isMissing {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .padding(.leading, 8)
                    .accessibilityLabel(localized("Missing \(kind.localizedTitle)"))
                    .allowsHitTesting(false)
            }
        }
    }

    private var hasValue: Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isMissing: Bool {
        hasValue && !HostResourceAvailability.resourceExists(
            kind: kind,
            value: value
        )
    }

    private var buttonTitle: String {
        isMissing ? localized("Choose Again…") : localized("Choose…")
    }

    private func chooseResource() {
        let panel = HostDialogs.makeOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = kind != .folder
        panel.canChooseDirectories = kind == .folder
        panel.prompt = localized("Choose")
        if kind == .application {
            panel.allowedContentTypes = [.applicationBundle]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        value = url.path
    }
}

private struct ShortcutNameField: View {
    @Binding var value: String
    @State private var shortcutNames: [String] = []
    @State private var isLoading = false
    @State private var hasLoaded = false

    var body: some View {
        HStack(spacing: 8) {
            TextField(localized("Shortcut name"), text: $value)
                .textFieldStyle(.roundedBorder)
            Menu(localized("Choose…")) {
                if isLoading {
                    Text(localized("Loading Shortcuts…"))
                        .foregroundStyle(.secondary)
                } else if shortcutNames.isEmpty {
                    Text(localized("No Shortcuts found"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shortcutNames, id: \.self) { name in
                        Button(name) { value = name }
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(localized("Choose Shortcut"))
        }
        .onAppear { loadShortcutNamesInBackground() }
    }

    private func loadShortcutNamesInBackground() {
        guard !isLoading, !hasLoaded else { return }
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let names = Self.loadShortcutNames()
            DispatchQueue.main.async {
                shortcutNames = names
                isLoading = false
                hasLoaded = true
            }
        }
    }

    private static func loadShortcutNames() -> [String] {
        let process = Process()
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("spinnet-shortcuts-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else {
            return []
        }
        defer { try? FileManager.default.removeItem(at: outputURL) }
        let outputHandle: FileHandle
        do {
            outputHandle = try FileHandle(forWritingTo: outputURL)
        } catch {
            return []
        }
        defer { try? outputHandle.close() }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["list"]
        process.standardOutput = outputHandle
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return []
        }
        let deadline = Date(timeIntervalSinceNow: 2)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        if process.isRunning {
            process.terminate()
            let terminateDeadline = Date(timeIntervalSinceNow: 0.2)
            while process.isRunning, Date() < terminateDeadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            if process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [] }
        let data = (try? Data(contentsOf: outputURL)) ?? Data()
        return String(data: data, encoding: .utf8)?
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted() ?? []
    }
}

extension SlotConfigurationSheet {
    @MainActor static func makeSettingsSheet(model: SettingsWindowModel) -> NSViewController {
        makeSettingsSheetHost(appearance: model.appearance) {
            HostedSlotConfiguration(model: model, menuEditor: model.menuEditor, privacy: model.privacy,
                                    screenshots: model.screenshots)
        }
    }
}

private struct HostedSlotConfiguration: View {
    @ObservedObject var model: SettingsWindowModel
    @ObservedObject var menuEditor: MenuEditorModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @ObservedObject var screenshots: ScreenshotSettingsModel

    var body: some View {
        if let index = menuEditor.editingMenuIndex {
            SlotConfigurationSheet(
                editor: model.editor,
                app: menuEditor.editedAppID,
                slotIndex: index,
                presetPluginID: menuEditor.pendingPresetSetup?.pluginID,
                permissionModel: privacy,
                onSaved: model.saveMenuItem,
                credentialStore: model.credentialStore,
                pluginSettings: { [store = model.pluginSettingsStore] manifest in
                    manifest.resolvedSettings(stored: store?.values(for: manifest.id) ?? [:])
                },
                pluginSettingsSheet: { [model, privacy, screenshots] manifest, done in
                    AnyView(PluginConsentSheet(
                        privacy: privacy, manifest: manifest,
                        onDone: { model.closePluginSettings(); done() },
                        onCancel: { model.closePluginSettings(); done() },
                        connections: model.connectionSettingsModel(for: manifest),
                        screenshotSettings: manifest.commands.contains { $0.hostCommand?.captureSource != nil } ? screenshots : nil,
                        pluginSettings: model.pluginSettingsModel(for: manifest),
                        pluginStorage: model.pluginStorageModel(for: manifest)))
                }
            )
        }
    }
}
