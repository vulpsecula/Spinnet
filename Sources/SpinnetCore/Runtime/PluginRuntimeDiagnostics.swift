import Foundation
import os

/// Runtime diagnostics stay in the protected system log. User-facing Action
/// feedback receives only the stable failure category and never these details.
enum PluginRuntimeDiagnostics {
    private static let logger = Logger(
        subsystem: "com.vulpsecula.Spinnet",
        category: "PluginRuntime"
    )

    static func helperResourceExceeded(
        pluginID: PluginID,
        processID: Int32,
        footprint: UInt64,
        limit: UInt64
    ) {
        logger.error(
            "Plugin helper resource limit exceeded plugin=\(pluginID.rawValue, privacy: .private) pid=\(processID, privacy: .private) footprint=\(footprint, privacy: .private) limit=\(limit, privacy: .private)"
        )
    }

    /// Plugin and Command IDs and categories carry no user data, so they are
    /// readable in the log; the message can quote it, so it stays private.
    static func helperFailure(
        pluginID: PluginID,
        commandID: CommandID,
        category: String,
        error: Error
    ) {
        logger.error(
            "Plugin helper Action failed plugin=\(pluginID.rawValue, privacy: .public) command=\(commandID.rawValue, privacy: .public) category=\(category, privacy: .public) diagnostic=\(error.localizedDescription, privacy: .private)"
        )
    }

    static func actionFailure(_ failure: ActionFailure, commandID: CommandID) {
        logger.error(
            "Action failed plugin=\(failure.pluginID.rawValue, privacy: .public) command=\(commandID.rawValue, privacy: .public) category=\(failure.category.rawValue, privacy: .public) diagnostic=\(failure.message, privacy: .private)"
        )
    }
}
