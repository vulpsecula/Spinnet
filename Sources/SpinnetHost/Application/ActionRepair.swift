import AppKit
import SpinnetCore

/// Where the user puts right what stopped an Action, when running it again
/// would only fail again. Its toast offers this in place of Retry.
enum ActionRepair: Equatable {
    case pluginSettings
    case privacyAndPermissions
    case automationSettings
    /// Starts the App the Command needs, by the name the reason gives it.
    case openApp(String)

    init?(_ failure: ActionFailure) {
        switch failure.unavailable {
        case .externalAppNotRunning(let app):
            self = .openApp(app)
        case .externalAppConnectionRequired, .capabilityDenied, .pluginSettingsIncomplete, .saveFolderUnavailable:
            self = .pluginSettings
        case .systemPermissionDenied, .screenRecordingDenied, .backgroundOperationsRequired:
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

    /// The button. The reason beside it names the page in Settings.
    var title: String {
        switch self {
        case .pluginSettings, .privacyAndPermissions: return localized("Open Settings")
        case .automationSettings: return localized("Open System Settings")
        case .openApp(let app): return localized("Open \(app)")
        }
    }

    /// The button by itself, for VoiceOver.
    var accessibilityLabel: String {
        switch self {
        case .pluginSettings: return PluginViewRepairRoute.pluginSettings.localizedTitle
        case .privacyAndPermissions: return PluginViewRepairRoute.privacyAndPermissions.localizedTitle
        case .automationSettings: return localized("Open Automation Settings")
        case .openApp: return title
        }
    }
}
