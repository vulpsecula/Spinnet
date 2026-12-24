import Foundation

public enum AppScriptAvailabilityFailure: String, Equatable {
    case notRunning = "external_app_not_running"
    case permissionNeeded = "automation_permission_needed"
    public var message: String {
        switch self {
        case .notRunning: return "The External App is not running"
        case .permissionNeeded: return "Run the Action to allow Automation access"
        }
    }
}

public extension PluginHostServiceError {
    var appScriptErrorNumber: Int? {
        if case .appScriptFailed(let number, _) = self { return number }
        return nil
    }
}
