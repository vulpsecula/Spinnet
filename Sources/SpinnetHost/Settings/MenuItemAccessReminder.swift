import Foundation
import SpinnetCore

struct MenuItemAccessReminder: Equatable {
    static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")

    let pluginID: PluginID
    let pluginName: String
    var connections: [String] = []
    var systemPermissions: [PluginSystemPermission]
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
    var allowTitle: String {
        switch self {
        case .systemPermissionDenied: return localized("Allow \(PluginSystemPermission.accessibility.localizedTitle)")
        case .screenRecordingDenied: return localized("Allow \(PluginSystemPermission.screenRecording.localizedTitle)")
        case .externalAppConnectionRequired(let app): return localized("Connect \(app)")
        default: return localized("Allow Access")
        }
    }
}
