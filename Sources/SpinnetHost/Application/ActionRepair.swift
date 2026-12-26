import AppKit
import SpinnetCore

enum ActionRepair: Equatable {
    case pluginSettings
    case privacyAndPermissions
    case automationSettings
    case openApp(String)

    init?(_ failure: ActionFailure) {
        switch failure.unavailable {
        case .externalAppNotRunning(let app):
            self = .openApp(app)
        case .externalAppConnectionRequired, .capabilityDenied, .pluginSettingsIncomplete, .saveFolderUnavailable:
            self = .pluginSettings
        case .systemPermissionDenied, .screenRecordingDenied:
            self = .privacyAndPermissions
        case .pluginMissing, .pluginDisabled, .pluginRefused, .commandMissing, .commandChanged, .resourceMissing,
             .externalAppMissing, .externalAppOperationUnsupported, .hostServiceUnavailable:
            return nil
        case nil:
            switch failure.category {
            case .automationPermissionDenied: self = .automationSettings
            case .capabilityDenied: self = .pluginSettings
            case .systemPermissionDenied: self = .privacyAndPermissions
            default: return nil
            }
        }
    }

    var title: String {
        switch self {
        case .pluginSettings, .privacyAndPermissions: return localized("Open Settings")
        case .automationSettings: return localized("Open System Settings")
        case .openApp(let app): return localized("Open \(app)")
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .pluginSettings: return PluginViewRepairRoute.pluginSettings.localizedTitle
        case .privacyAndPermissions: return PluginViewRepairRoute.privacyAndPermissions.localizedTitle
        case .automationSettings: return localized("Open Automation Settings")
        case .openApp: return title
        }
    }
}
