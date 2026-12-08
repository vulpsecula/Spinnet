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
                SpinnetMasterSwitch(trigger: model.trigger)
                    .padding(.bottom, 26)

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
                        .hostFont(size: 12)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(SwiftUIHostStyle.Chrome.body)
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
                    .hostFont(size: 12)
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
            Text(Self.clock).hostFont(size: 12, weight: .medium, monospacedDigit: true) // Not localized: a sample clock
        }
        .foregroundStyle(SwiftUIHostStyle.Chrome.label)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(SwiftUIHostStyle.dynamic(light: 0xECF1FA, dark: 0x2C2F38, lightAlpha: 0.95, darkAlpha: 0.95))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(SwiftUIHostStyle.Chrome.line(0.08), lineWidth: 0.5)))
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

/// Spinnet's master switch, first on General: the App icon and Spinnet's
/// name over Inactive | Active, centred on the stage. Off, the icon greys
/// and the name quietens.
private struct SpinnetMasterSwitch: View {
    @ObservedObject var trigger: MenuTriggerModel
    @Environment(\.hostTextScale) private var scale

    var body: some View {
        let isOn = trigger.isEnabled
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64 * scale, height: 64 * scale)
                .saturation(isOn ? 1 : 0.15)
                .opacity(isOn ? 1 : 0.75)
                .accessibilityHidden(true)
            Text(verbatim: "Spinnet") // Not localized: the App's name
                .hostFont(size: 22, weight: .bold)
                .tracking(-0.44)
                .foregroundStyle(isOn ? SwiftUIHostStyle.Chrome.label : SwiftUIHostStyle.Chrome.secondary)
                .padding(.top, 10)
                .accessibilityHidden(true)
            SwiftUIGlassStateSwitch(isOn: $trigger.isEnabled, label: localized("Enable Spinnet"),
                             offTitle: localized("Inactive"), onTitle: localized("Active"))
                .padding(.top, 16)
        }
        .animation(.easeInOut(duration: 0.45), value: isOn)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
}

/// Off | On as a glass groove with a glossy thumb that slides to the
/// chosen side: on, the thumb takes the accent and glows, and a light
/// sweeps across it as it arrives.
struct SwiftUIGlassStateSwitch: View {
    @Binding var isOn: Bool
    let label: String
    let offTitle: String
    let onTitle: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hostTextScale) private var scale
    /// The sweep's progress across the thumb, run once each time it turns on.
    @State private var sweep: CGFloat = 1

    private static let inset: CGFloat = 3

    var body: some View {
        let width = 272 * scale, height = 38 * scale
        let thumbWidth = width / 2 - Self.inset
        let dark = colorScheme == .dark
        ZStack(alignment: .leading) {
            groove(dark: dark)
            thumb(width: thumbWidth, height: height - Self.inset * 2, dark: dark)
                .offset(x: isOn ? width / 2 : Self.inset)
            HStack(spacing: 0) {
                half(offTitle, selected: !isOn, accent: false) { set(false) }
                half(onTitle, selected: isOn, accent: true) { set(true) }
            }
        }
        .frame(width: width, height: height)
        .accessibilityRepresentation {
            Toggle(label, isOn: Binding(get: { isOn }, set: { set($0) }))
        }
    }

    private func set(_ on: Bool) {
        guard on != isOn else { return }
        withAnimation(HostMotion.settle.animation) { isOn = on }
        guard on, !HostStyle.reduceMotion else { return }
        sweep = 0
        withAnimation(.easeOut(duration: 0.7).delay(0.12)) { sweep = 1 }
    }

    /// The recessed glass track: darker at the top, a pressed-in shadow and
    /// a hairline, catching light along its lower edge.
    private func groove(dark: Bool) -> some View {
        Capsule()
            .fill(LinearGradient(colors: dark ? [Color.black.opacity(0.25), Color.white.opacity(0.04)]
                                              : [Color(hex: 0x162450, opacity: 0.06), Color.white.opacity(0.35)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                Capsule()
                    .stroke(Color(hex: 0x142850, opacity: dark ? 0.4 : 0.14), lineWidth: 2)
                    .blur(radius: 1)
                    .offset(y: 1)
                    .mask(Capsule())
            }
            .overlay(Capsule().strokeBorder(SwiftUIHostStyle.Chrome.line(0.10), lineWidth: 0.5))
            .background(Capsule().fill(Color.white.opacity(dark ? 0.06 : 0.9)).offset(y: 1))
    }

    private func thumb(width: CGFloat, height: CGFloat, dark: Bool) -> some View {
        let accent = Color.accentColor
        return Capsule()
            .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [accent.opacity(0.14), accent.opacity(0.26)],
                                                      startPoint: .top, endPoint: .bottom))
                       : AnyShapeStyle(dark ? Color(hex: 0x3A3D47) : Color.white))
            // A thin gloss along the top.
            .overlay(alignment: .top) {
                Capsule()
                    .fill(LinearGradient(colors: [Color.white.opacity(dark ? 0.12 : 0.9), Color.white.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: height * 0.34)
                    .padding(.horizontal, width * 0.1)
                    .padding(.top, 0.5)
                    .opacity(0.55)
            }
            .modifier(LightSweep(progress: sweep, width: width))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(isOn ? accent.opacity(0.35) : SwiftUIHostStyle.Chrome.line(0.10), lineWidth: 0.5))
            .shadow(color: isOn ? accent.opacity(0.24) : Color(hex: 0x142850, opacity: 0.16),
                    radius: isOn ? 7 : 1.5, y: isOn ? 4 : 1)
            .shadow(color: isOn ? accent.opacity(0.18) : .clear, radius: 11)
            .frame(width: width, height: height)
    }

    private func half(_ title: String, selected: Bool, accent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .hostFont(size: 14, weight: .semibold)
                .foregroundStyle(selected ? (accent ? Color.accentColor : SwiftUIHostStyle.Chrome.label) : SwiftUIHostStyle.Chrome.tertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A band of light crossing a view once as `progress` runs from 0 to 1,
/// brightest midway.
private struct LightSweep: ViewModifier, Animatable {
    var progress: CGFloat
    let width: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) {
            LinearGradient(colors: [.clear, Color.white.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: width * 0.4)
                .offset(x: -width * 0.6 + progress * width * 1.8)
                .opacity(progress >= 1 ? 0 : Double(sin(CGFloat.pi * min(max(progress, 0), 1))))
                .allowsHitTesting(false)
        }
    }
}

extension GeneralSettingsView {
    /// General on the AppKit Settings stage.
    @MainActor static func makeSettingsPage(model: SettingsWindowModel, openURL: @escaping (URL) -> Bool) -> NSView {
        makeSettingsPageHost(appearance: model.appearance, soft: true, page: .general) {
            GeneralSettingsView(model: model, launchAtLogin: model.launchAtLogin, pluginUpdates: model.pluginUpdates,
                                interfaceLanguage: model.interfaceLanguage)
        }
    }
}
