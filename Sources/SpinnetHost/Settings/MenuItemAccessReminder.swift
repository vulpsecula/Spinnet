import Foundation
import SpinnetCore

/// What macOS and the user's Apps must still allow before a newly added Menu
/// Item's Actions can run, shown as an alert. What is unknown, as for an App
/// that is not running, is not listed.
struct MenuItemAccessReminder: Equatable {
    enum Destination { case pluginSettings, privacyPage, automationSettings }

    static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")

    let pluginID: PluginID
    let pluginName: String
    /// Apps to connect in Plugin Settings.
    var connections: [String] = []
    var systemPermissions: [PluginSystemPermission]
    /// Apps macOS was told not to let Spinnet control.
    var automation: [String] = []

    init(manifest: PluginManifest, actions: [ActionConfiguration], privacy: PrivacyPermissionsModel) {
        pluginID = manifest.id
        pluginName = manifest.name
        let permissions = Set(actions.flatMap { manifest.requiredSystemPermissions(for: $0.declaredCommand) })
        systemPermissions = PluginSystemPermission.allCases.filter { permissions.contains($0) && !privacy.isGranted($0) }
    }

    var isEmpty: Bool { connections.isEmpty && systemPermissions.isEmpty && automation.isEmpty }

    var destination: Destination {
        if !connections.isEmpty { return .pluginSettings }
        return systemPermissions.isEmpty ? .automationSettings : .privacyPage
    }

    var alert: HostAlertContent {
        let missing = connections.map { localized("Connect \($0)") }
            + systemPermissions.map(\.localizedTitle) + automation.map { localized("Control \($0) (macOS Automation)") }
        let action: String
        switch destination {
        case .pluginSettings: action = localized("Open Plugin Settings")
        case .privacyPage: action = localized("Open Privacy & Permissions")
        case .automationSettings: action = localized("Open Automation Settings")
        }
        return HostAlertContent(
            title: localized("\(pluginName) Needs Permission"),
            message: localized("It is in the Menu, but some of its Actions cannot run until you allow:")
                + "\n\n" + missing.joined(separator: "\n"),
            buttons: [.init(title: localized("Not Now"), role: .cancel, id: "dismiss-access"),
                      .init(title: action, isDefault: true, id: "resolve-access")]
        )
    }
}
