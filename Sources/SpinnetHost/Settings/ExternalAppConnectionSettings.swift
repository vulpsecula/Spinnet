import AppKit
import SpinnetCore

extension ExternalAppConnectionStatus {
    func settingsMessage(for name: String) -> String {
        switch self {
        case .ready: return localized("Connected")
        case .notRunning: return localized("Connected. Start \(name) to use its Actions.")
        case .notRunningUnchecked: return localized("Start \(name), then connect to check Automation permission.")
        case .notInstalled: return localized("Install \(name) to connect.")
        case .permissionNeeded: return localized("Connect to allow Spinnet to communicate with \(name).")
        case .permissionDenied: return localized("Allow Spinnet to control \(name) in macOS Automation settings, then connect again.")
        case .capabilityDenied: return localized("Grant External App access below before connecting.")
        case .ownerInvalid: return localized("This Plugin changed or is unavailable. Close and reopen Plugin Settings.")
        case .busy: return localized("Checking connection…")
        case .failed(let message): return localized("Connection check failed: \(message)")
        }
    }
}
