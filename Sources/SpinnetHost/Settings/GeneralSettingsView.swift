import AppKit
import SwiftUI
import SpinnetCore

/// The General page: app-wide preferences, and in a DEBUG Host the
/// Developer section last.
struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsWindowModel
    @ObservedObject var launchAtLogin: LaunchAtLoginModel
    @ObservedObject var pluginUpdates: PluginUpdatesModel
    @ObservedObject var interfaceLanguage: InterfaceLanguageModel

    var body: some View {
        ScrollView { HostScrolled {
            // One column (#150), as the General board draws it: the master
            // switch first, then how Spinnet starts and shows itself, then a
            // note on where the rest went. The opening delays live in the
            // Open Menu panel, Plugin updates with Installed, Spinnet's own
            // updates in About.
            VStack(alignment: .leading, spacing: 0) {
                EnableSpinnetCard(trigger: model.trigger)
                    .padding(.bottom, 18)

                section(localized("Startup")) {
                    launchAtLoginRow
                }
                section(localized("Menu bar")) {
                    VStack(spacing: 0) {
                        SettingsCardRow(title: localized("Show Status Item"),
                                        detail: localized("When off, it still appears for ongoing Tasks and Effects, and while ended Tasks are kept.")) {
                            Toggle(localized("Show Status Item"), isOn: $model.showsStatusItem)
                                .toggleStyle(.switch).labelsHidden()
                                .accessibilityLabel(localized("Show Status Item"))
                        }
                        MenuBarPreview(showsStatusItem: model.showsStatusItem)
                            .padding(.bottom, 14)
                    }
                    SettingsRowDivider()
                    SettingsCardRow(title: localized("Remove Ended Tasks"),
                                    detail: localized("Clear ended Tasks from the Status Item after this time. History is also limited to make room for new Host Activities.")) {
                        SettingsCapsulePicker(label: localized("Remove Ended Tasks"), selection: $model.endedTaskRetention,
                                              options: [.immediately, .oneHour, .oneDay, .sevenDays, .never],
                                              title: Self.retentionTitle)
                    }
                }
                section(localized("Language and help")) {
                    InterfaceLanguageRow(language: interfaceLanguage)
                    SettingsRowDivider()
                    SettingsCardRow(title: localized("Welcome Guide"),
                                    detail: localized("Walk through System Permissions, how to open the Menu and which Official Plugins to install.")) {
                        Button(localized("Open…"), action: model.openWelcomeGuide)
                            .buttonStyle(PanelPillButtonStyle(prominent: false))
                            .accessibilityLabel(localized("Open Welcome Guide"))
                    }
                }

                HStack(alignment: .top, spacing: 10) {
                    Phosphor(.info, size: 15).padding(.top, 1)
                    Text(localized("Plugin updates live with Installed on the Menu page. How the Menu opens, and how long to hold the trigger, sit at the foot of the sidebar. Spinnet's own updates are in About."))
                        .font(.system(size: 12))
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(HostStyle.Chrome.body)
                .padding(.horizontal, 4)
                .padding(.top, -4)

                #if DEBUG
                if let tools = model.developerTools {
                    DeveloperSettingsSection(tools: tools, activation: model.activation)
                        .padding(.top, 18)
                }
                #endif
            }
            .frame(width: 640, alignment: .leading)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        } }
        .onAppear { launchAtLogin.refreshAsynchronously() }
    }

    private static func retentionTitle(_ value: EndedTaskRetention) -> String {
        switch value {
        case .immediately: return localized("Immediately")
        case .oneHour: return localized("After 1 hour")
        case .oneDay: return localized("After 1 day")
        case .sevenDays: return localized("After 7 days")
        case .never: return localized("Never")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsSectionLabel(title: title)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
                .settingsCard()
        }
        .padding(.bottom, 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var launchAtLoginRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsCardRow(title: localized("Launch at Login"),
                            detail: launchAtLogin.note ?? localized("Open Spinnet when you log in, so the Menu is ready.")) {
                Toggle(localized("Launch at Login"),
                       isOn: Binding(get: { launchAtLogin.isOn }, set: { launchAtLogin.setEnabled($0) }))
                    .toggleStyle(.switch).labelsHidden()
                    .accessibilityLabel(localized("Launch at Login"))
            }
            if launchAtLogin.needsApproval {
                Button(localized("Open Login Items Settings…"), action: launchAtLogin.openLoginItemsSettings)
                    .buttonStyle(PanelPillButtonStyle(prominent: false))
                    .accessibilityLabel(localized("Open Login Items Settings"))
                    .accessibilityHint(localized("Allow Spinnet in System Settings → General → Login Items."))
                    .padding(.bottom, 12)
            }
            if let failure = launchAtLogin.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(failure)
                    .padding(.bottom, 12)
            }
        }
    }
}

/// The menu bar as the Show Status Item row draws it: the Status Item on a
/// highlight beside the system's own items, gone while it is hidden.
private struct MenuBarPreview: View {
    let showsStatusItem: Bool

    var body: some View {
        HStack(spacing: 14) {
            Spacer(minLength: 0)
            if showsStatusItem, let template = Self.statusItemImage {
                Image(nsImage: template)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor.opacity(0.14)))
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            Phosphor(.wifiHigh, size: 15)
            Phosphor(.batteryFull, size: 17)
            Phosphor(.magnifyingGlass, size: 14)
            Text(Self.clock).font(.system(size: 12, weight: .medium).monospacedDigit()) // Not localized: a sample clock
        }
        .foregroundStyle(HostStyle.Chrome.label)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(HostStyle.dynamic(light: 0xECF1FA, dark: 0x2C2F38, lightAlpha: 0.95, darkAlpha: 0.95))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HostStyle.Chrome.line(0.08), lineWidth: 0.5)))
        .animation(HostMotion.settle.animation, value: showsStatusItem)
        .accessibilityElement()
        .accessibilityLabel(localized("The menu bar with the Status Item"))
    }

    private static let clock = "Mon 9:41" // Not localized: a sample clock

    /// The Status Item's own template image, as StatusItemController loads it.
    private static let statusItemImage: NSImage? = {
        let url = Bundle.main.url(forResource: "StatusItemTemplate", withExtension: "pdf") // Not localized: a resource name
            ?? Bundle.module.url(forResource: "StatusItemTemplate", withExtension: "pdf") // Not localized: a resource name
        return url.flatMap(NSImage.init(contentsOf:))
    }()
}

/// Spinnet's master switch, first on General.
private struct EnableSpinnetCard: View {
    @ObservedObject var trigger: MenuTriggerModel

    var body: some View {
        HStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 56, height: 56)
                .background {
                    // A soft blue glow behind the App icon.
                    Circle()
                        .fill(RadialGradient(colors: [Color(red: 90 / 255, green: 150 / 255, blue: 244 / 255).opacity(0.5), .clear],
                                             center: .center, startRadius: 0, endRadius: 28))
                        .frame(width: 80, height: 80)
                        .blur(radius: 6)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(localized("Enable Spinnet"))
                    .font(.system(size: 18, weight: .semibold))
                    .tracking(-0.18)
                    .foregroundStyle(HostStyle.Chrome.label)
                Text(localized("The Menu opens with your trigger. When off, the trigger reaches other Apps and the Menu does not open; Clipboard History follows its own setting."))
                    .font(.system(size: 12.5))
                    .lineSpacing(1.5)
                    .foregroundStyle(HostStyle.Chrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(localized("Enable Spinnet"), isOn: $trigger.isEnabled)
                .toggleStyle(.switch)
                .controlSize(.large)
                .labelsHidden()
                .accessibilityLabel(localized("Enable Spinnet"))
        }
        .padding(.horizontal, 22)
        .frame(minHeight: 96)
        .settingsCard(cornerRadius: 20)
    }
}
