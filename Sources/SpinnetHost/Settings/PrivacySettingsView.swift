import AppKit
import SpinnetWindowing
import SwiftUI
import SpinnetCore
import UniformTypeIdentifiers

struct PrivacySettingsView: View {
    @ObservedObject var pluginData: PluginDataManagementModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @Binding var clipboardCollectionEnabled: Bool
    @Binding var clipboardCollectionPaused: Bool
    @Binding var clipboardRetention: ClipboardRetention
    let clipboardCollectionStatus: String
    let clearHistory: () -> Void
    let turnOffHistory: (Bool) -> Void
    let excludedApplications: [String]
    let addExcludedApplication: (String) -> Void
    let removeExcludedApplication: (String) -> Void
    @State private var excludedBundleID = ""
    @State private var confirmEnable = false
    @State private var confirmDisable = false
    let exclusionsFocus: UUID?
    let openURL: (URL) -> Bool
    var backgroundOperationsStatus: HostBackgroundOperationsStatus = .notEnabled
    var backgroundOperationsError: String?
    var backgroundOperationsEnabling = false
    var manageBackgroundOperations: () -> Void = {}

    @State private var showsBundleIDEntry = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView { HostScrolled {
            // Three separate layers of authority (#151), as the Privacy board
            // lays them out: what macOS lets Spinnet do, what Spinnet itself
            // collects, what each Plugin uses. Each layer is titled above its
            // card.
            VStack(alignment: .leading, spacing: 0) {
                Text(localized("Three separate layers of authority: what macOS lets Spinnet do, what Spinnet itself collects, and what each Plugin may use."))
                    .hostFont(size: 12.5)
                    .lineSpacing(2)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)

                layerHeading(localized("macOS grants Spinnet"), title: localized("System Permissions"),
                             detail: localized("Authority macOS gives Spinnet itself. Plugins never ask macOS directly."))
                    .padding(.top, 20)
                VStack(spacing: 0) {
                    ForEach(PluginSystemPermission.allCases, id: \.self) { permission in
                        let granted = privacy.isGranted(permission)
                        let status = privacy.statusTitle(for: permission)
                        PermissionRow(
                            tile: Self.tile(for: permission), title: permission.localizedTitle,
                            status: granted ? localized("Granted") : localized("Not granted"),
                            tone: granted ? .good : .neutral,
                            detail: permission.localizedExplanation,
                            note: !granted && status != localized("\(permission.localizedTitle) required") ? status : nil,
                            actionTitle: privacy.actionTitle(for: permission),
                            action: { privacy.performAction(for: permission, openURL: openURL) },
                            restart: privacy.offersRestart(for: permission) ? privacy.restart : nil)
                        SettingsRowDivider()
                    }
                    HostBackgroundOperationsPermissionView(status: backgroundOperationsStatus,
                        error: backgroundOperationsError, working: backgroundOperationsEnabling, manage: manageBackgroundOperations)
                    SettingsRowDivider()
                    Text(localized("Input Monitoring is not requested. Screen Recording and app-specific Automation are requested only for an explicit feature action."))
                        .hostFont(size: 11.5)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 10)
                        .padding(.bottom, 14)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
                .settingsCard()

                layerHeading(localized("Spinnet collects"), title: localized("Sensitive Data Collection"),
                             detail: localized("Host-owned data such as Clipboard History always needs its own opt-in."))
                    .padding(.top, 24)
                clipboardCard

                layerHeading(localized("Plugins use"), title: localized("Plugin Access & Data"),
                             detail: localized("Each Plugin gets only the Capabilities you grant it, Plugin-wide."))
                    .padding(.top, 24)
                PluginDataManagementView(model: pluginData, privacy: privacy)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 2)
                    .settingsCard()
            }
            .frame(width: 680, alignment: .leading)
            .padding(.top, 24)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        } }
        .onAppear { if exclusionsFocus != nil { proxy.scrollTo("clipboard-exclusions", anchor: .top) } }
        .onChange(of: exclusionsFocus) { _ in proxy.scrollTo("clipboard-exclusions", anchor: .top) }
        }
    }

    /// A layer's label, title and what it covers, above its card.
    private func layerHeading(_ label: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).panelSectionLabel().padding(.bottom, 2)
            Text(title).hostFont(size: 15, weight: .bold).tracking(-0.15)
                .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                .accessibilityAddTraits(.isHeader)
            Text(detail).hostFont(size: 12).foregroundStyle(SwiftUIHostStyle.Chrome.secondary).padding(.top, 2)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    private static func tile(for permission: PluginSystemPermission) -> PermissionRow.Tile {
        switch permission {
        case .accessibility: return .init(icon: .handPalm, top: 0x5AA3FF, bottom: 0x1A62E0)
        case .screenRecording: return .init(icon: .scan, top: 0xFF8F8F, bottom: 0xE5484D)
        }
    }

    /// The collection state at a glance: a coloured dot and the status.
    private var collectionTint: Color {
        !clipboardCollectionEnabled ? SwiftUIHostStyle.Chrome.tertiary : clipboardCollectionPaused ? .orange : .green
    }

    private var clipboardCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localized("Collect Clipboard History")).hostFont(size: 13, weight: .semibold)
                        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    HStack(spacing: 6) {
                        Circle().fill(collectionTint).frame(width: 7, height: 7)
                        Text(clipboardCollectionStatus).hostFont(size: 11.5)
                            .foregroundStyle(clipboardCollectionEnabled && !clipboardCollectionPaused
                                             ? SwiftUIHostStyle.dynamic(light: 0x12733A, dark: 0x5FD38A) : SwiftUIHostStyle.Chrome.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle(localized("Collect Clipboard History"), isOn: Binding(get: { clipboardCollectionEnabled }, set: { value in
                    if value { confirmEnable = true } else { confirmDisable = true }
                }))
                    .labelsHidden()
                    .alert(localized("Collect Clipboard History?"), isPresented: $confirmEnable) {
                        Button(localized("Enable Collection")) { clipboardCollectionPaused = false; clipboardCollectionEnabled = true }
                        Button(localized("Cancel"), role: .cancel) {}
                    } message: {
                        Text(localized("Spinnet will retain text, URLs, images, rich text, file references, and embedded binary content on this Mac. Source application and copy time are recorded, but not window or document titles. Finder files are not cloned. Default retention is 24 hours. Passwords, Keychain Access, excluded applications, and concealed or transient items are skipped. Plugins need separate type-scoped access, including to entries retained before their grant."))
                    }
                    .alert(localized("Turn off Clipboard History?"), isPresented: $confirmDisable) {
                        Button(localized("Turn Off and Retain")) { turnOffHistory(false) }
                        Button(localized("Turn Off and Delete"), role: .destructive) { turnOffHistory(true) }
                        Button(localized("Cancel"), role: .cancel) {}
                    } message: {
                        Text(localized("Collection stops. Retained entries still expire on schedule and remain available to authorized Plugins. Plugin grants do not change."))
                    }
                    .toggleStyle(.switch)
                    .accessibilityLabel(localized("Collect Clipboard History"))
                    .accessibilityValue(clipboardCollectionEnabled ? localized("On") : localized("Off"))
            }
            .padding(.vertical, 12)
            SettingsRowDivider()
            HStack(spacing: 12) {
                Text(localized("Pause collection")).hostFont(size: 13).frame(maxWidth: .infinity, alignment: .leading)
                Toggle(localized("Pause collection"), isOn: $clipboardCollectionPaused)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityLabel(localized("Pause Clipboard History collection"))
                    .accessibilityValue(clipboardCollectionPaused ? localized("Paused") : localized("Running"))
            }
            .frame(height: 44)
            .disabled(!clipboardCollectionEnabled)
            SettingsRowDivider()
            HStack(spacing: 12) {
                Text(localized("Keep entries for")).hostFont(size: 13).frame(maxWidth: .infinity, alignment: .leading)
                SettingsCapsulePicker(label: localized("Clipboard retention"), selection: $clipboardRetention,
                                      options: ClipboardRetention.allCases, title: { localized(key: $0.rawValue) })
            }
            .frame(height: 44)
            .disabled(!clipboardCollectionEnabled)
            SettingsRowDivider()
            Text(localized("Stored only on this Mac. Spinnet does not sync history through iCloud or Plugins."))
                .hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10).padding(.bottom, 12)
            SettingsRowDivider()
            Text(localized("Excluded Applications")).hostFont(size: 13, weight: .semibold)
                .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                .padding(.top, 12)
                .id("clipboard-exclusions")
            Text(localized("New copies made in these Apps are skipped. Passwords and Keychain Access are always excluded."))
                .hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            VStack(spacing: 0) {
                ForEach(excludedApplications, id: \.self) { bundleID in
                    let app = Self.installedApp(bundleID)
                    HStack(spacing: 10) {
                        Group {
                            if let icon = app?.icon {
                                Image(nsImage: icon).resizable()
                            } else {
                                Image(systemName: "app.dashed").foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                            }
                        }
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                        Text(app?.name ?? bundleID).hostFont(size: 13).foregroundStyle(SwiftUIHostStyle.Chrome.label)
                            .help(bundleID)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if ClipboardHistoryStore.defaultExcludedApplications.contains(bundleID) {
                            Text(localized("Default")).hostFont(size: 11.5).foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                        } else {
                            Button { removeExcludedApplication(bundleID) } label: {
                                Phosphor(.xCircle, size: 15)
                                    .foregroundStyle(SwiftUIHostStyle.Chrome.tertiary)
                                    .frame(width: 24, height: 24).contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(localized("Remove"))
                            .accessibilityLabel(localized("Remove exclusion for \(bundleID)"))
                        }
                    }
                    .frame(height: 34)
                }
            }
            .padding(.top, 6)
            HStack(spacing: 8) {
                Menu {
                    Button(localized("Choose Application…")) { chooseExcludedApplication() }
                    Button(localized("Enter Bundle Identifier…")) { showsBundleIDEntry = true }
                } label: {
                    HStack(spacing: 6) {
                        Phosphor(.plus, size: 13)
                        Text(localized("Add App…"))
                    }
                    .hostFont(size: 12, weight: .semibold)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.label)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(Capsule().fill(SwiftUIHostStyle.Chrome.well(0.08)))
                    .contentShape(Capsule())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(localized("Exclude an App"))
                .popover(isPresented: $showsBundleIDEntry, arrowEdge: .bottom) {
                    HStack {
                        TextField(localized("Application bundle identifier"), text: $excludedBundleID)
                            .frame(width: 240)
                            .accessibilityLabel(localized("Excluded application bundle identifier"))
                            .onSubmit(addTypedExclusion)
                        Button(localized("Add"), action: addTypedExclusion)
                            .disabled(excludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(14)
                }
                Spacer(minLength: 0)
                ClipboardHistoryClearButton(action: clearHistory)
                    .buttonStyle(.plain)
                    .hostFont(size: 13, weight: .semibold)
                    .foregroundStyle(SwiftUIHostStyle.Chrome.refused)
            }
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 2)
        .settingsCard()
    }

    private func addTypedExclusion() {
        let typed = excludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        addExcludedApplication(typed)
        excludedBundleID = ""
        showsBundleIDEntry = false
    }

    /// An excluded App's name and icon, when it is installed.
    private static func installedApp(_ bundleID: String) -> (name: String, icon: NSImage)? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") // Not localized: a file extension
        return (name, NSWorkspace.shared.icon(forFile: url.path))
    }

    private func chooseExcludedApplication() {
        let panel = HostDialogs.makeOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = localized("Exclude Application")
        if panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier {
            addExcludedApplication(bundleID)
        }
    }

}

extension PrivacySettingsView {
    /// Privacy & Permissions on the AppKit Settings stage.
    @MainActor static func makeSettingsPage(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) -> NSView {
        makeSettingsPageHost(appearance: model.appearance, soft: true, page: .privacyAndPermissions) {
            HostedPrivacySettings(model: model, privacy: model.privacy, clipboardHistory: model.clipboardHistory,
                                  openURL: openURL)
        }
    }
}

private struct HostedPrivacySettings: View {
    @ObservedObject var model: SettingsWindowModel
    @ObservedObject var privacy: PrivacyPermissionsModel
    @ObservedObject var clipboardHistory: ClipboardHistorySettingsModel
    let openURL: (URL) -> Bool

    var body: some View {
        PrivacySettingsView(
            pluginData: model.pluginData,
            privacy: privacy,
            clipboardCollectionEnabled: $clipboardHistory.collectionEnabled,
            clipboardCollectionPaused: $clipboardHistory.collectionPaused,
            clipboardRetention: $clipboardHistory.retention,
            clipboardCollectionStatus: clipboardHistory.status,
            clearHistory: { clipboardHistory.clear() },
            turnOffHistory: clipboardHistory.turnOff,
            excludedApplications: clipboardHistory.excludedApplications,
            addExcludedApplication: clipboardHistory.addExcludedApplication,
            removeExcludedApplication: clipboardHistory.removeExcludedApplication,
            exclusionsFocus: clipboardHistory.exclusionsFocus,
            openURL: openURL,
            backgroundOperationsStatus: privacy.backgroundOperationsStatus,
            backgroundOperationsError: privacy.backgroundOperationsError,
            backgroundOperationsEnabling: privacy.backgroundOperationsEnabling,
            manageBackgroundOperations: privacy.manageBackgroundOperations
        )
        .onAppear {
            privacy.refreshSystemPermissionStatus(includingBackgroundOperations: false)
            privacy.refreshBackgroundOperationsStatusAsynchronously()
        }
    }
}
