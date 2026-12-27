/// What a failure record puts before its reason. The Host removes these before
/// it words the reason, so every description builds its message from them.
public enum FailureMessagePrefix: String, CaseIterable {
    case pluginHostServiceFailed = "Plugin Host Service failed: "
    case hostCommandUnavailable = "Host Command is unavailable: "
    case hostCommandFailed = "Host Command failed: "
    case hostServiceUnavailable = "Host Service is unavailable: "
    case hostServiceFailed = "Host Service failed: "

    /// Prefixes nest: a script's failure wraps the Host Service's own.
    public static func removingAll(from message: String) -> String {
        var reason = message
        while let prefix = allCases.first(where: { reason.hasPrefix($0.rawValue) }) {
            reason.removeFirst(prefix.rawValue.count)
        }
        return reason
    }
}

/// An App's own error text can quote the user's data, so the Host words it by
/// this lead alone and never shows the rest.
public enum AppReportedFailure {
    public static let lead = "The App reported an error: "
}
