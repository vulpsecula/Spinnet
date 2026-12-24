import AppKit
import Carbon
import SpinnetCore

/// Native I/O for the Host's connection check. Passive inspection never
/// sends an application event, runs a script, launches an App, or prompts.
struct ExternalAppConnectionAdapter {
    struct Native {
        var installed: (String) -> Bool = { NativeAppScripts.installed($0) != nil }
        var running: (String) -> Bool = NativeAppScripts.running
        var permission: (String, Bool) -> OSStatus = NativeAppScripts.permission
    }
    var native = Native()

    func status(_ check: ExternalAppConnectionCheck, previouslyAuthorized: Bool = false) -> ExternalAppConnectionStatus {
        inspect(check, prompt: false, previouslyAuthorized: previouslyAuthorized)
    }

    func connect(_ check: ExternalAppConnectionCheck, authorized: () -> Bool) -> ExternalAppConnectionStatus {
        guard authorized() else { return .ownerInvalid }
        let inspected = inspect(check, prompt: true)
        guard inspected == .ready else { return inspected }
        // Consent can suspend the worker while registration or access changes.
        guard authorized() else { return .ownerInvalid }
        return inspect(check, prompt: false, previouslyAuthorized: true)
    }

    private func inspect(_ check: ExternalAppConnectionCheck, prompt: Bool, previouslyAuthorized: Bool = false) -> ExternalAppConnectionStatus {
        guard native.installed(check.declaration.bundleID) else { return .notInstalled }
        // AEDeterminePermissionToAutomateTarget requires a running target.
        // A remembered grant is scoped to the current owner and grant lifetime.
        guard native.running(check.declaration.bundleID) else {
            return previouslyAuthorized ? .notRunning : .notRunningUnchecked
        }
        switch native.permission(check.declaration.bundleID, prompt) {
        case noErr: return native.running(check.declaration.bundleID) ? .ready : .notRunning
        case OSStatus(-1744): return .permissionNeeded
        case OSStatus(-1743): return .permissionDenied
        // A stopped target with unknown consent cannot establish a connection.
        case OSStatus(-600): return .failed(localized("Start \(check.app.displayName) to check its connection."))
        default: return .failed(localized("Automation permission could not be checked. Try connecting again."))
        }
    }
}
