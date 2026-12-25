import Foundation
import SpinnetCore

/// The first thing macOS or the user's Apps must still allow before a newly
/// added Menu Item's Actions can run, said in a toast with the button that
/// allows it. What is unknown, as for an App that is not running, is not said.
struct MenuItemAccessReminder: Equatable {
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

    enum Next: Equatable {
        case connect(String), allow(PluginSystemPermission), control(String)
    }

    /// Nil when nothing is missing.
    var next: Next? {
        connections.first.map(Next.connect) ?? systemPermissions.first.map(Next.allow) ?? automation.first.map(Next.control)
    }
}

extension MenuItemAccessReminder.Next {
    func title(pluginName: String) -> String {
        switch self {
        case .connect(let app): return localized("\(app) is not connected")
        case .allow(let permission): return localized("\(pluginName) needs \(permission.localizedTitle)")
        case .control(let app): return localized("macOS does not let Spinnet control \(app)")
        }
    }

    var action: String {
        if case .connect = self { return localized("Connect") }
        return localized("Allow")
    }
}

extension MenuItemPresentation {
    /// Why one of its Actions waits for the user to allow something, first the
    /// Primary Action's.
    var missingAccess: (action: ActionID, reason: ActionUnavailableReason)? {
        for action in [primaryAction] + alternateActions {
            switch action.availability.reason {
            case .capabilityDenied?, .systemPermissionDenied?, .screenRecordingDenied?, .externalAppConnectionRequired?:
                return action.availability.reason.map { (action.actionID, $0) }
            default: continue
            }
        }
        return nil
    }
}

extension ActionUnavailableReason {
    /// What the Slot's menu offers to put it right.
    var allowTitle: String {
        switch self {
        case .systemPermissionDenied: return localized("Allow \(PluginSystemPermission.accessibility.localizedTitle)")
        case .screenRecordingDenied: return localized("Allow \(PluginSystemPermission.screenRecording.localizedTitle)")
        case .externalAppConnectionRequired(let app): return localized("Connect \(app)")
        default: return localized("Allow Access")
        }
    }
}
