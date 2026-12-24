import Foundation
import SpinnetCore

/// The access a newly added Menu Item's Actions need and do not have, shown
/// as an alert. Unknown access, such as that of an App that is not running, is
/// not listed. Optional access is asked for by the Action itself.
struct MenuItemAccessReminder: Equatable {
    enum Destination { case pluginPermissions, pluginSettings, privacyPage, automationSettings }

    static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")

    let pluginID: PluginID
    let pluginName: String
    var capabilities: [PluginCapability]
    /// Apps to connect in Plugin Settings.
    var connections: [String] = []
    var systemPermissions: [PluginSystemPermission]
    /// Apps macOS was told not to let Spinnet control.
    var automation: [String] = []

    init(manifest: PluginManifest, actions: [ActionConfiguration], privacy: PrivacyPermissionsModel) {
        pluginID = manifest.id
        pluginName = manifest.name
        let used = Set(actions.map(\.commandID))
        var required = Set(actions.flatMap { manifest.requiredCapabilities(for: $0.declaredCommand, input: $0.input) })
        // A connected App needs this access even when the Plugin calls it optional.
        if manifest.externalAppConnections.contains(where: { !used.isDisjoint(with: $0.commandIDs) }) {
            required.insert(.controlExternalApp)
        }
        // One unreviewed request keeps every Command of the Plugin off.
        capabilities = privacy.capabilityGrants(for: manifest).filter {
            required.contains($0.capability) ? $0.decision != .granted
                : $0.decision == .notDetermined && !manifest.optionalCapabilities.contains($0.capability)
        }.map(\.capability)
        let permissions = Set(actions.flatMap { manifest.requiredSystemPermissions(for: $0.declaredCommand, input: $0.input) })
        systemPermissions = PluginSystemPermission.allCases.filter { permissions.contains($0) && !privacy.isGranted($0) }
    }

    var isEmpty: Bool { capabilities.isEmpty && connections.isEmpty && systemPermissions.isEmpty && automation.isEmpty }

    var destination: Destination {
        if !capabilities.isEmpty { return .pluginPermissions }
        if !connections.isEmpty { return .pluginSettings }
        return systemPermissions.isEmpty ? .automationSettings : .privacyPage
    }

    var alert: HostAlertContent {
        let missing = capabilities.map(\.localizedTitle) + connections.map { localized("Connect \($0)") }
            + systemPermissions.map(\.localizedTitle) + automation.map { localized("Control \($0) (macOS Automation)") }
        let action: String
        switch destination {
        case .pluginPermissions: action = localized("Manage Permissions")
        case .pluginSettings: action = localized("Open Plugin Settings")
        case .privacyPage: action = localized("Open Privacy & Permissions")
        case .automationSettings: action = localized("Open Automation Settings")
        }
        return HostAlertContent(
            title: localized("\(pluginName) Needs Permission"),
            message: localized("It is in the Menu, but some of its Actions cannot run until you allow:")
                + "\n\n" + missing.map { "• " + $0 }.joined(separator: "\n"),
            buttons: [.init(title: localized("Not Now"), role: .cancel, id: "dismiss-access"),
                      .init(title: action, isDefault: true, id: "resolve-access")]
        )
    }
}
